import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/crypto.dart' show sha256, toHex;
import '../models/database.dart';
import '../models/merge.dart';
import '../models/remote.dart';

const noteFilesCollection = 'note_files';

class FileTooBig implements Exception {
  const FileTooBig();
  @override
  String toString() => 'That PDF is bigger than 30 MB. Split it into smaller PDFs and import them one at a time.';
}

enum FileState { ready, downloading, offline, missing }

String fileHash(Uint8List bytes) => toHex(sha256(bytes));

Future<String> fileHashInBackground(Uint8List bytes) =>
    bytes.length < 256 * 1024 ? Future.value(fileHash(bytes)) : Isolate.run(() => fileHash(bytes));

List<Json> fileChunks(Uint8List bytes, String hash, String name, {int size = NoteFiles.chunkSize}) {
  final total = bytes.isEmpty ? 1 : (bytes.length + size - 1) ~/ size;
  return [
    for (var n = 0; n < total; n++)
      {
        'id': '${hash}_$n',
        'file': hash,
        'n': n,
        'total': total,
        'size': bytes.length,
        'name': name,
        'data': base64.encode(
          Uint8List.sublistView(bytes, n * size, (n + 1) * size > bytes.length ? bytes.length : (n + 1) * size),
        ),
      },
  ];
}

Uint8List? joinChunks(List<Json> chunks, String hash) {
  if (chunks.isEmpty) return null;
  final total = (chunks.first['total'] as num?)?.toInt() ?? 0;
  final byNumber = {for (final c in chunks) (c['n'] as num?)?.toInt(): c};
  if (total <= 0 || byNumber.length < total) return null;
  final builder = BytesBuilder(copy: false);
  for (var n = 0; n < total; n++) {
    final data = byNumber[n]?['data'];
    if (data is! String) return null;
    try {
      builder.add(base64.decode(data));
    } on FormatException {
      return null;
    }
  }
  final bytes = builder.takeBytes();
  final size = (chunks.first['size'] as num?)?.toInt();
  if (size != null && size != bytes.length) return null;
  return fileHash(bytes) == hash ? bytes : null;
}

Future<int> uploadFile(Remote remote, Uint8List bytes, String hash, String name) async {
  final have = {
    for (final c in await remote.find(noteFilesCollection, {'file': hash}, fields: {'_id': 0, 'n': 1})) c['n'],
  };
  var sent = 0;
  for (final chunk in fileChunks(bytes, hash, name)) {
    if (have.contains(chunk['n'])) continue;
    await remote.upsertAll(noteFilesCollection, [
      (where: {'id': chunk['id']}, set: chunk),
    ]);
    sent++;
  }
  return sent;
}

Future<Uint8List?> downloadFile(Remote remote, String hash) async {
  final parts = await remote.find(
    noteFilesCollection,
    {'file': hash},
    fields: {'_id': 0, 'id': 1, 'n': 1, 'total': 1, 'size': 1},
  );
  if (parts.isEmpty) return null;
  final total = (parts.first['total'] as num?)?.toInt() ?? 0;
  final chunks = <Json>[];
  for (var n = 0; n < total; n++) {
    final found = await remote.find(noteFilesCollection, {'id': '${hash}_$n'});
    if (found.isEmpty) return null;
    chunks.add(found.first);
  }
  return joinChunks(chunks, hash);
}

Future<void> deleteRemoteFile(Remote remote, String hash) => remote.deleteMany(noteFilesCollection, {'file': hash});

class NoteFiles extends ChangeNotifier {
  NoteFiles(this.db);

  static final _all = Expando<NoteFiles>();
  static NoteFiles of(AppDatabase db) => _all[db] ??= NoteFiles(db);

  static const maxSize = 30 * 1024 * 1024, chunkSize = 600000;
  static Future<Directory> Function() documents = getApplicationDocumentsDirectory;

  final AppDatabase db;
  final _states = <String, FileState>{};
  final _jobs = <String, Future<bool>>{};
  Future<void> _lane = Future.value();

  String get _key => 'ink_files/${db.uid}';

  Future<Directory> folder() async {
    final dir = Directory('${(await documents()).path}${Platform.pathSeparator}files');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> fileFor(String hash) async => File('${(await folder()).path}${Platform.pathSeparator}$hash.pdf');

  Future<bool> has(String hash) async => (await fileFor(hash)).exists();

  FileState? state(String hash) => _states[hash];

  Json get _saved => Json.from(db.setting(_key) as Map? ?? const {});

  List<String> _list(String name) => [for (final h in _saved[name] as List? ?? const []) '$h'];

  Future<void> _setList(String name, List<String> hashes) async {
    final saved = _saved..[name] = hashes.toSet().toList();
    await db.store.setSetting(_key, saved);
  }

  Future<String> keep(Uint8List bytes, String name) async {
    if (bytes.length > maxSize) throw const FileTooBig();
    final hash = await fileHashInBackground(bytes);
    final file = await fileFor(hash);
    if (!await file.exists()) {
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
    }
    await _setList('unsent', [..._list('unsent'), hash]);
    final names = Json.from(_saved['names'] as Map? ?? const {})..[hash] = name;
    await db.store.setSetting(_key, _saved..['names'] = names);
    _states[hash] = FileState.ready;
    return hash;
  }

  Future<void> _serial(Future<void> Function() job) => _lane = _lane.then((_) => job()).catchError((Object _) {});

  Future<void> flush() => _serial(() async {
    if (db.userId == null) return;
    await _sendUnsent();
    await _cleanUp();
  });

  Future<void> _sendUnsent() async {
    final unsent = _list('unsent');
    if (unsent.isEmpty || !db.sync.hasDatabase || !db.sync.enabled) return;
    final names = Json.from(_saved['names'] as Map? ?? const {});
    final left = <String>[];
    for (final hash in unsent) {
      final file = await fileFor(hash);
      if (!await file.exists()) continue;
      final bytes = await file.readAsBytes();
      final sent = await db.sync.remoteJob(
        (remote) => uploadFile(remote, bytes, hash, '${names[hash] ?? '$hash.pdf'}'),
      );
      if (!sent) left.add(hash);
    }
    names.removeWhere((hash, _) => !left.contains(hash));
    await db.store.setSetting(
      _key,
      _saved
        ..['unsent'] = left
        ..['names'] = names,
    );
  }

  bool _used(String hash, {bool trash = true}) {
    for (final page in db.store.each('ink_pages', db.uid, mentioning: hash)) {
      if ((page.value['pdf'] as Map?)?['file'] == hash) return true;
    }
    if (!trash) return false;
    return db.trash.all().any((item) => item['type'] == 'note' && jsonEncode(item['payload']).contains(hash));
  }

  Future<void> release(Iterable<String> hashes) async {
    if (hashes.isEmpty) return;
    await _setList('released', [..._list('released'), ...hashes]);
    unawaited(flush());
  }

  Future<void> _cleanUp() async {
    final released = _list('released');
    if (released.isEmpty) return;
    final left = <String>[];
    for (final hash in released) {
      if (_used(hash, trash: false)) continue;
      if (_used(hash)) {
        left.add(hash);
        continue;
      }
      final file = await fileFor(hash);
      if (await file.exists()) await file.delete();
      _states.remove(hash);
      final unsent = _list('unsent');
      if (unsent.remove(hash)) await _setList('unsent', unsent);
      if (!db.sync.hasDatabase) continue;
      if (!await db.sync.remoteJob((remote) => deleteRemoteFile(remote, hash))) left.add(hash);
    }
    await _setList('released', left);
  }

  Future<bool> ensure(String hash) {
    if (_jobs[hash] case final job?) return job;
    final job = _ensure(hash).whenComplete(() {
      _jobs.remove(hash);
    });
    return _jobs[hash] = job;
  }

  Future<bool> _ensure(String hash) async {
    if (await has(hash)) {
      _set(hash, FileState.ready);
      return true;
    }
    if (!db.sync.hasDatabase || !db.sync.enabled) {
      _set(hash, FileState.offline);
      return false;
    }
    _set(hash, FileState.downloading);
    Uint8List? bytes;
    final reached = await db.sync.remoteJob((remote) async => bytes = await downloadFile(remote, hash));
    final got = bytes;
    if (got == null) {
      _set(hash, reached ? FileState.missing : FileState.offline);
      return false;
    }
    final file = await fileFor(hash), part = File('${file.path}.part');
    await part.writeAsBytes(got, flush: true);
    await part.rename(file.path);
    _set(hash, FileState.ready);
    return true;
  }

  void _set(String hash, FileState state) {
    if (_states[hash] == state) return;
    _states[hash] = state;
    notifyListeners();
  }
}
