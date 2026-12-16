/// Helpers shared by the tests.
library;

import 'dart:convert';
import 'dart:io';

import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/remote.dart';
import 'package:taskpulse/models/store.dart';

var _count = 0;

/// A phone with empty storage, in a folder of its own.
Future<AppDatabase> newPhone({OpenRemote? openRemote}) async {
  final folder = await Directory.systemTemp.createTemp('taskpulse-test-');
  final store = await LocalStore.openAt(folder.path, name: 'box${_count++}');
  return AppDatabase(store, openRemote: openRemote ?? (_) async => throw const SocketException('offline'));
}

/// Skips the slow password hashing: signs in a ready-made user.
Future<AppDatabase> signedInPhone({OpenRemote? openRemote, String userId = 'user-1'}) async {
  final db = await newPhone(openRemote: openRemote);
  await db.store.setSetting('accounts', {
    userId: {'user_id': userId, 'name': 'Asha', 'email': 'asha@example.com', 'updated_at': nowIso(), 'pwd_hash': 'x'}
  });
  await db.store.setSetting('signed_in_user', userId);
  db.auth.resume();
  return db;
}

/// A MongoDB stand-in, shared by every "device" that opens it.
class MemoryRemote implements Remote {
  final collections = <String, List<Json>>{};
  bool offline = false;

  Future<Remote> open(String uri) async {
    if (offline) throw const SocketException('offline');
    return this;
  }

  static Object? _field(Json doc, String path) =>
      path.split('.').fold<Object?>(doc, (value, part) => value is Map ? value[part] : null);

  static bool _matches(Json doc, Json where) => where.entries.every((w) {
        final value = _field(doc, w.key), want = w.value;
        return want is Map ? (want[r'$in'] as List).contains(value) : value == want;
      });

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
  Future<List<Json>> find(String collection, Json where) async =>
      [for (final d in _docs(collection).where((d) => _matches(d, where))) plain(d) as Json];

  @override
  Future<void> upsertAll(String collection, List<Upsert> items) async {
    for (final item in items) {
      final docs = _docs(collection);
      var doc = docs.where((d) => _matches(d, item.where)).firstOrNull;
      if (doc == null) {
        docs.add(doc = {});
        _set(doc, item.where); // a new document gets the searched fields, as in MongoDB
      }
      _set(doc, item.set);
    }
  }

  @override
  Future<void> update(String collection, Json where, Json set) async {
    final doc = _docs(collection).where((d) => _matches(d, where)).firstOrNull;
    if (doc != null) _set(doc, set);
  }

  @override
  Future<void> deleteMany(String collection, Json where) async =>
      _docs(collection).removeWhere((d) => _matches(d, where));

  @override
  Future<void> close() async {}

  void save(File file) => file.writeAsStringSync(jsonEncode(collections));
  void load(File file) {
    collections.clear();
    (jsonDecode(file.readAsStringSync()) as Json)
        .forEach((name, docs) => collections[name] = [for (final d in docs as List) d as Json]);
  }
}

final python = Platform.isWindows ? 'python' : 'python3';

/// Whether the desktop software's code can be run here.
final hasDesktop = Directory('../soft/taskpulse').existsSync() && _works();

bool _works() {
  try {
    return Process.runSync(python, ['-c', 'import tinydb, pymongo, cryptography']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

Future<Json> desktop(List<String> arguments, {String database = ''}) async {
  final result = await Process.run(python, ['test/desktop.py', ...arguments],
      stdoutEncoding: utf8, stderrEncoding: utf8, environment: {'PYTHONUTF8': '1', 'TASKPULSE_TEST_DATABASE': database});
  final output = '${result.stdout}';
  final at = output.indexOf('@@');
  if (at < 0) throw StateError('The desktop code failed:\n$output\n${result.stderr}');
  return jsonDecode(output.substring(at + 2)) as Json;
}
