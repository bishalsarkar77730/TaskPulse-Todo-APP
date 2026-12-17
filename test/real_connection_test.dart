import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mongo_dart/mongo_dart.dart' show ConnectionException, MongoDartError;
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/remote.dart';
import 'package:taskpulse/models/repository.dart';
import 'package:taskpulse/models/sync.dart';

import 'support.dart';
import 'wire_server.dart';

void main() {
  late WireServer server;
  final phones = <AppDatabase>[];

  Future<AppDatabase> phone() async {
    final db = await signedInPhone(openRemote: MongoRemote.open);
    db.sync.configure(server.uri);
    phones.add(db);
    return db;
  }

  setUp(() async => server = await WireServer.start());
  tearDown(() async {
    for (final p in phones) {
      p.sync.dispose();
    }
    phones.clear();
    await server.stop();
  });

  test('every kind of change reaches the database and the other phone', () async {
    final a = await phone(), b = await phone();
    for (final repo in a.repositories) {
      for (var i = 0; i < 3; i++) {
        await a.store.putAll(repo.name, a.uid, {
          'k$i': switch (repo.name) {
            'todos' => {
              'date': 'k$i',
              'user_id': a.uid,
              'updated_at': '2026-12-16T10:00:00',
              'tasks': [
                {'id': 't$i', 'text': 'Task', 'completed': false, 'note': null, 'updated_at': '2026-12-16T10:00:00'},
              ],
            },
            'habits' => {
              'user_id': a.uid,
              'updated_at': '2026-12-16T10:00:00',
              'data': {
                'id': 'k$i',
                'name': 'Read',
                'checkins': {'2026-12-16': 1},
              },
            },
            _ when repo is NestedRepository => {
              'user_id': a.uid,
              'updated_at': '2026-12-16T10:00:00',
              'data': {'id': 'k$i', 'amount': 12.5, 'empty': null},
            },
            _ => {
              repo.keyField: 'k$i',
              'user_id': a.uid,
              'updated_at': '2026-12-16T10:00:00',
              'title': 'Own ₹',
              'empty': null,
            },
          },
        });
      }
    }
    expect(await a.sync.syncNow(), isNull);
    expect(a.sync.state, SyncState.synced);
    expect(await b.sync.syncNow(), isNull);
    for (final repo in a.repositories) {
      expect(server.data.collections[repo.name], hasLength(3), reason: repo.name);
      expect(b.store.count(repo.name, b.uid), 3, reason: repo.name);
    }
  });

  test('edits and deletions follow', () async {
    final a = await phone(), b = await phone();
    await a.notes.save({'id': 'n', 'title': 'first'});
    await a.notes.save({'id': 'gone', 'title': 'x'});
    expect(await a.sync.syncNow(), isNull);
    expect(await b.sync.syncNow(), isNull);
    await b.notes.save({'id': 'n', 'title': 'second'});
    await b.notes.delete('gone');
    expect(await b.sync.syncNow(), isNull);
    expect(await a.sync.syncNow(), isNull);
    expect(a.notes.get('n')?['title'], 'second');
    expect(a.notes.get('gone'), isNull);
    expect(server.data.collections['notes'], hasLength(1));
  });

  test('a lost connection is opened again by itself', () async {
    final a = await phone();
    expect(await a.sync.syncNow(), isNull);
    server.dropClients();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await a.notes.save({'id': 'n', 'title': 'after'});
    expect(await a.sync.syncNow(), isNull);
    expect(server.data.collections['notes'], hasLength(1));
  });

  test('a refused upload keeps the change and says the database is connected', () async {
    final a = await phone();
    server.refused.add('update');
    await a.notes.save({'id': 'n', 'title': 'kept'});
    final problem = await a.sync.syncNow();
    expect(problem, isNot(contains('reach')));
    expect(a.sync.state, SyncState.failed);
    expect(a.notes.get('n')?['title'], 'kept');
    server.refused.clear();
    expect(await a.sync.syncNow(), isNull);
    expect(server.data.collections['notes'], hasLength(1));
  });

  test('each problem has its own words', () {
    SyncProblem of(Object e, {bool connected = false}) => problemOf(e, connected: connected);
    for (final e in [
      const SocketException('x'),
      TimeoutException('x'),
      const HandshakeException('x'),
      const ConnectionException('x'),
      MongoDartError('No master connection'),
    ]) {
      expect(of(e, connected: true).offline, isTrue, reason: '$e');
    }
    expect(of(MongoDartError('bad auth', mongoCode: 8000)).message, contains('refused the sign-in'));
    expect(of(MongoDartError('anything'), connected: true).message, contains('is connected'));
    expect(of(MongoDartError('anything')).offline, isTrue);
  });

  test('the log never shows the password or the address', () {
    final text = withoutSecrets(
      const ConnectionException('Could not connect to mongodb://me:p@ss@one.two.mongodb.net:27017\n- x'),
    );
    for (final secret in ['me:', 'p@ss', 'ss@', 'mongodb.net']) {
      expect(text, isNot(contains(secret)));
    }
  });
}
