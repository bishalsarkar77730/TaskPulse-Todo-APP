import 'dart:convert';
import 'dart:io';

import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/remote.dart';
import 'package:taskpulse/models/store.dart';

var _count = 0;

Future<AppDatabase> newPhone({OpenRemote? openRemote}) async {
  final folder = await Directory.systemTemp.createTemp('taskpulse-test-');
  final store = await LocalStore.openAt(folder.path, name: 'box${_count++}');
  return AppDatabase(store, openRemote: openRemote ?? (_) async => throw const SocketException('offline'));
}

Future<AppDatabase> signedInPhone({OpenRemote? openRemote, String userId = 'user-1'}) async {
  final db = await newPhone(openRemote: openRemote);
  await db.store.setSetting('accounts', {
    userId: {'user_id': userId, 'name': 'Asha', 'email': 'asha@example.com', 'updated_at': nowIso(), 'pwd_hash': 'x'},
  });
  await db.store.setSetting('signed_in_user', userId);
  db.auth.resume();
  return db;
}

class MemoryRemote implements Remote {
  final collections = <String, List<Json>>{};
  final reads = <({String collection, bool whole, int documents})>[];
  final indexes = <String>[];
  bool offline = false;

  Future<Remote> open(String uri) async {
    if (offline) throw const SocketException('offline');
    return this;
  }

  static Object? _field(Json doc, String path) =>
      path.split('.').fold<Object?>(doc, (value, part) => value is Map ? value[part] : null);

  static bool _matches(Json doc, Json where) => where.entries.every((w) {
    final value = _field(doc, w.key), want = w.value;
    return want is Map ? want.entries.every((w) => _holds(value, w.key as String, w.value)) : value == want;
  });

  static bool _holds(Object? value, String operator, Object? want) => switch (operator) {
    r'$in' => (want as List).contains(value),
    r'$gte' => value is String && value.compareTo(want as String) >= 0,
    r'$lt' => value is String && value.compareTo(want as String) < 0,
    _ => throw UnsupportedError(operator),
  };

  static void _without(Object? value, List<String> path) {
    if (value is! Map) return;
    path.length == 1 ? value.remove(path.first) : _without(value[path.first], path.sublist(1));
  }

  static Object? _only(Object? value, List<List<String>> paths) => switch (value) {
    _ when paths.any((p) => p.isEmpty) => value,
    List() => [
      for (final v in value)
        if (v is Map) _only(v, paths),
    ],
    Map() => <String, dynamic>{
      for (final key in {for (final p in paths) p.first})
        if (value.containsKey(key))
          key: _only(value[key], [
            for (final p in paths)
              if (p.first == key) p.sublist(1),
          ]),
    },
    _ => value,
  };

  static Json _project(Json doc, Map<String, Object>? fields) {
    if (fields == null) return doc;
    final paths = [
      for (final f in fields.entries)
        if (f.key != '_id' && f.value == 1) f.key.split('.'),
    ];
    if (paths.isNotEmpty) return _only(doc, paths) as Json;
    for (final f in fields.keys) {
      _without(doc, f.split('.'));
    }
    return doc;
  }

  List<Json> _docs(String name) {
    if (offline) throw const SocketException('offline');
    return collections.putIfAbsent(name, () => []);
  }

  static void _set(Json doc, Json set) => (plain(set) as Json).forEach((key, value) {
    final path = key.split('.');
    var target = doc;
    for (final part in path.take(path.length - 1)) {
      target = target.putIfAbsent(part, () => <String, dynamic>{}) as Json;
    }
    target[path.last] = value;
  });

  @override
  Future<List<Json>> find(String collection, Json where, {Map<String, Object>? fields}) async {
    final found = [
      for (final d in _docs(collection).where((d) => _matches(d, where))) _project(plain(d) as Json, fields),
    ];
    reads.add((collection: collection, whole: fields == null, documents: found.length));
    return found;
  }

  @override
  Future<int> count(String collection, Json where) async {
    reads.add((collection: collection, whole: false, documents: 0));
    return _docs(collection).where((d) => _matches(d, where)).length;
  }

  @override
  Future<void> combine(String collection, Json where, Json Function(List<Json> copies) merge) async {
    final found = _docs(collection).where((d) => _matches(d, where)).toList();
    if (found.length < 2) return;
    _set(found.first, merge([for (final d in found) plain(d) as Json]));
    _docs(collection).removeWhere(found.skip(1).contains);
  }

  @override
  Future<void> addIndex(String collection, String name, List<String> fields) async {
    _docs(collection);
    indexes.add('$collection $name ${fields.join(',')}');
  }

  @override
  Future<void> upsertAll(String collection, List<Upsert> items) async {
    for (final item in items) {
      final docs = _docs(collection);
      var doc = docs.where((d) => _matches(d, item.where)).firstOrNull;
      if (doc == null) {
        docs.add(doc = {});
        _set(doc, item.where);
      }
      _set(doc, item.set);
    }
  }

  @override
  Future<bool> update(String collection, Json where, Json set) async {
    final doc = _docs(collection).where((d) => _matches(d, where)).firstOrNull;
    if (doc != null) _set(doc, set);
    return doc != null;
  }

  @override
  Future<void> deleteMany(String collection, Json where) async =>
      _docs(collection).removeWhere((d) => _matches(d, where));

  @override
  Future<void> close() async {}

  void save(File file) => file.writeAsStringSync(jsonEncode(collections));
  void load(File file) {
    collections.clear();
    (jsonDecode(file.readAsStringSync()) as Json).forEach(
      (name, docs) => collections[name] = [for (final d in docs as List) d as Json],
    );
  }
}

final python = Platform.isWindows ? 'python' : 'python3';
final hasDesktop = Directory('../soft/taskpulse').existsSync() && _works();

bool _works() {
  try {
    return Process.runSync(python, ['-c', 'import tinydb, pymongo, cryptography']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

Future<Json> desktop(List<String> arguments, {String database = ''}) async {
  final result = await Process.run(
    python,
    ['test/desktop.py', ...arguments],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
    environment: {'PYTHONUTF8': '1', 'TASKPULSE_TEST_DATABASE': database},
  );
  final output = '${result.stdout}';
  final at = output.indexOf('@@');
  if (at < 0) throw StateError('The desktop code failed:\n$output\n${result.stderr}');
  return jsonDecode(output.substring(at + 2)) as Json;
}
