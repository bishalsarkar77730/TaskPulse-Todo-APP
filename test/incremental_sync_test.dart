import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/remote.dart';
import 'package:taskpulse/models/repository.dart';
import 'package:taskpulse/models/sync.dart';

import 'old_version_sync.dart';
import 'support.dart';

const uri = 'mongodb://mine';

class Device {
  Device(this.db, this.server, this.offset, {required bool old}) : old = old ? OldSync(db) : null;
  final AppDatabase db;
  final MemoryRemote server;
  final Duration offset;
  final OldSync? old;

  Future<void> sync() async {
    if (old != null) return old!.check(server);
    db.sync.resume();
    await db.sync.check();
    await db.sync.pause();
  }

  Map<String, Object?> get data => {
    for (final repo in db.repositories) repo.name: db.store.all(repo.name, db.uid),
    deletedCollection: db.store.all(deletedCollection, db.uid),
  };
}

class CutRemote implements Remote {
  CutRemote(this.base, this.left);
  final MemoryRemote base;
  int left;
  Remote get _next => left-- > 0 ? base : throw const RemoteException('cut');

  @override
  Future<List<Json>> find(String collection, Json where, {Map<String, Object>? fields}) async =>
      _next.find(collection, where, fields: fields);
  @override
  Future<int> count(String collection, Json where) async => _next.count(collection, where);
  @override
  Future<void> upsertAll(String collection, List<Upsert> items) async => _next.upsertAll(collection, items);
  @override
  Future<bool> update(String collection, Json where, Json set) async => _next.update(collection, where, set);
  @override
  Future<void> combine(String collection, Json where, Json Function(List<Json> copies) merge) async =>
      _next.combine(collection, where, merge);
  @override
  Future<void> addIndex(String collection, String name, List<String> fields) async =>
      _next.addIndex(collection, name, fields);
  @override
  Future<void> deleteMany(String collection, Json where) async => _next.deleteMany(collection, where);
  @override
  Future<void> close() async {}
}

void main() {
  var now = DateTime(2026, 12, 7, 9);
  var offset = Duration.zero;
  final opened = <AppDatabase>[];

  setUp(() {
    now = DateTime(2026, 12, 7, 9);
    offset = Duration.zero;
    wallClock = () => now.add(offset);
    SyncService.small = 0;
  });
  tearDown(() {
    for (final db in opened) {
      db.sync.dispose();
    }
    opened.clear();
    wallClock = DateTime.now;
    SyncService.small = 1500;
  });

  Future<Device> device(
    MemoryRemote server, {
    bool old = false,
    Duration offset = Duration.zero,
    OpenRemote? open,
  }) async {
    final db = await signedInPhone(openRemote: open ?? server.open);
    opened.add(db);
    if (!old) db.sync.configure(uri);
    return Device(db, server, offset, old: old);
  }

  Map<String, Object?> remote(MemoryRemote server, AppDatabase db) => {
    for (final repo in db.repositories)
      repo.name: {for (final d in server.collections[repo.name] ?? const <Json>[]) repo.keyOf(d)!: d},
    deletedCollection: {for (final d in server.collections[deletedCollection] ?? const <Json>[]) '${d['id']}': d},
  };

  Map<String, Object?> content(Map<String, Object?> data) => {
    ...data,
    'todos': {
      for (final e in (data['todos'] as Map).entries)
        e.key: {...e.value as Map}
          ..remove('updated_at')
          ..remove('last_updated'),
    },
  };

  Future<void> act(Random random, AppDatabase db) async {
    final kind = random.nextDouble(), n = '${random.nextInt(7)}';
    if (kind < .35) {
      await db.notes.save({...?db.notes.get(n), 'id': n, 'title': 't${random.nextInt(1000000)}'});
    } else if (kind < .45) {
      await db.notes.delete(n);
    } else if (kind < .5) {
      final gone = db.trash.all();
      if (gone.isNotEmpty) await db.trash.restore('${gone.first['id']}');
    } else if (kind < .8) {
      final date = '2026-12-1${random.nextInt(4)}';
      final tasks = [
        for (final t in db.tasks.day(date))
          if (random.nextDouble() > .12) random.nextDouble() < .3 ? {...t, 'completed': t['completed'] != true} : t,
        if (random.nextDouble() < .6)
          <String, dynamic>{'id': 'k${random.nextInt(1000000)}', 'text': 'x', 'completed': false},
      ];
      await db.tasks.saveDay(date, tasks);
      if (random.nextDouble() < .1) await db.tasks.markReplicated(date);
    } else {
      final habit = db.habits.get(n) ?? {'id': n, 'name': 'h', 'checkins': <String>[]};
      final day = '2026-12-1${random.nextInt(7)}';
      final days = {...(habit['checkins'] as List).cast<String>()};
      days.contains(day) ? days.remove(day) : days.add(day);
      await db.habits.save({
        ...habit,
        'checkins': days.toList()..sort(),
        'marked_at': {...?habit['marked_at'] as Map?, day: nowIso()},
      });
    }
  }

  Future<Map<String, Object?>> live(int seed, List<bool> olds) async {
    final random = Random(seed), server = MemoryRemote();
    now = DateTime(2026, 12, 7, 9);
    offset = Duration.zero;
    final devices = [
      for (final (i, old) in olds.indexed)
        await device(
          server,
          old: old,
          offset: Duration(minutes: 7 * i - 5),
        ),
    ];
    for (final d in devices) {
      await d.sync();
    }
    final away = {for (final d in devices) d: 0};
    for (var step = 0; step < 60; step++) {
      final d = devices[random.nextInt(devices.length)];
      now = now.add(Duration(minutes: random.nextDouble() < .1 ? 60 * random.nextInt(60) : random.nextInt(30) + 1));
      offset = d.offset;
      if (random.nextDouble() < .06) away[d] = 12;
      await act(random, d.db);
      if ((away[d] = away[d]! - 1) <= 0 && random.nextDouble() < .7) await d.sync();
    }
    for (var round = 0; round < 3; round++) {
      for (final d in devices) {
        now = now.add(const Duration(days: 2));
        offset = d.offset;
        await (d.old?.syncWith(server) ?? d.sync());
      }
    }
    Object? seen(Map<String, Object?> data) => olds.contains(true) ? content(data) : data;
    for (final d in devices) {
      expect(sameJson(seen(d.data), seen(remote(server, d.db))), isTrue, reason: 'seed $seed, $olds');
    }
    return content(remote(server, devices.first.db));
  }

  for (var seed = 0; seed < 8; seed++) {
    test('same result as downloading everything, $seed', () async {
      final reference = await live(seed, [true, true, true]);
      expect(sameJson(await live(seed, [false, false, false]), reference), isTrue);
      expect(sameJson(await live(seed, [false, true, false]), reference), isTrue);
    });
  }

  Future<(Device, Device)> pair(MemoryRemote server) async {
    final a = await device(server), b = await device(server);
    await a.sync();
    await b.sync();
    await a.db.write('notes', {
      for (var i = 0; i < 600; i++) '$i': {'id': '$i', 'title': 'x', 'user_id': a.db.uid, 'updated_at': nowIso()},
    });
    await a.db.write('spends', {
      for (var i = 0; i < 600; i++) '$i': {'id': '$i', 'amount': i, 'user_id': a.db.uid, 'updated_at': nowIso()},
    });
    await a.db.tasks.saveDay('2026-12-10', [
      {'id': 'a', 'text': 'Gym'},
    ]);
    now = now.add(const Duration(days: 5));
    for (final d in [a, b, a, b]) {
      await d.sync();
      now = now.add(const Duration(minutes: 1));
    }
    expect(sameJson(a.data, b.data), isTrue);
    server.reads.clear();
    return (a, b);
  }

  Iterable<(String, int)> whole(MemoryRemote server) => [
    for (final r in server.reads)
      if (r.whole && r.documents > 0 && r.collection != accountsCollection) (r.collection, r.documents),
  ];

  test('one change downloads one document', () async {
    final server = MemoryRemote();
    final (a, b) = await pair(server);
    await a.db.spends.save({'id': '7', 'amount': 99});
    await a.sync();
    server.reads.clear();
    await b.sync();
    expect(b.db.spends.get('7')?['amount'], 99);
    expect(whole(server), [('spends', 1)]);
    expect(server.reads.fold(0, (n, r) => n + (r.collection == accountsCollection ? 0 : r.documents)), lessThan(5));
  });

  test('looking for changes is one small question when there are none', () async {
    final server = MemoryRemote();
    final (a, _) = await pair(server);
    await a.db.notes.save({'id': '3', 'title': 'mine'});
    await a.sync();
    server.reads.clear();
    await a.sync();
    expect([for (final r in server.reads) r.collection], everyElement(accountsCollection));
  });

  test('a change made weeks ago arrives at once', () async {
    final server = MemoryRemote();
    final (a, b) = await pair(server);
    server.offline = true;
    await a.db.notes.save({'id': '5', 'title': 'written on a trip'});
    await a.db.notes.delete('6');
    now = now.add(const Duration(days: 20));
    server.offline = false;
    await b.sync();
    await a.sync();
    await b.sync();
    expect(b.db.notes.get('5')?['title'], 'written on a trip');
    expect(b.db.notes.get('6'), isNull);
  });

  test('a change that was never sent survives a restart', () async {
    final server = MemoryRemote();
    final (a, b) = await pair(server);
    server.offline = true;
    await a.db.notes.save({'id': '5', 'title': 'unsent'});
    now = now.add(const Duration(hours: 1));
    server.offline = false;
    final again = AppDatabase(a.db.store, openRemote: server.open);
    opened.add(again);
    again.userId = a.db.userId;
    again.sync.configure(uri);
    server.reads.clear();
    await again.sync.check();
    expect(whole(server), [('notes', 1)]);
    await b.sync();
    expect(b.db.notes.get('5')?['title'], 'unsent');
  });

  test('an older version that writes is noticed', () async {
    final server = MemoryRemote();
    final (a, _) = await pair(server);
    (server.collections['notes']!.firstWhere(
      (d) => d['id'] == '9',
    )).addAll({'title': 'old', 'updated_at': '2026-12-07T09:00:01'});
    server.collections[accountsCollection]!.single['last_change'] = newId();
    await a.sync();
    expect(a.db.notes.get('9')?['title'], 'old');
  });

  test('a document the database lost or got twice', () async {
    final server = MemoryRemote();
    final (a, b) = await pair(server);
    final notes = server.collections['notes']!;
    notes.removeWhere((d) => d['id'] == '1');
    notes.add({...notes.firstWhere((d) => d['id'] == '2'), 'title': 'later', 'updated_at': nowIso()});
    now = now.add(const Duration(days: 2));
    await a.sync();
    await b.sync();
    expect(notes, hasLength(600));
    expect(b.db.notes.get('2')?['title'], 'later');
    expect(sameJson(a.data, b.data), isTrue);
  });

  test('a sync cut off anywhere continues without harm', () async {
    final server = MemoryRemote();
    final (a, _) = await pair(server);
    final expected = a.data;
    late CutRemote line;
    final c = await device(server, open: (_) async => line);
    await c.db.notes.save({'id': 'mine', 'title': 'kept'});
    for (var left = 0; left < 90; left += 3) {
      line = CutRemote(server, left);
      c.db.sync.configure(uri);
      await c.sync();
    }
    line = CutRemote(server, 1 << 30);
    await c.sync();
    await a.sync();
    expect(a.db.notes.get('mine')?['title'], 'kept');
    expect(sameJson(a.data, c.data), isTrue);
    expect((a.data['spends'] as Map).length, (expected['spends'] as Map).length);
  });

  test('every record exists once after a cut at any point', () async {
    for (var left = 0; left < 75; left++) {
      final server = MemoryRemote();
      var line = CutRemote(server, 1 << 30);
      final a = await device(server, open: (_) async => line), b = await device(server);
      await a.sync();
      await b.sync();
      line.left = left;
      await a.db.spends.save({'id': 'one', 'amount': 1});
      await a.db.tasks.saveDay('2026-12-10', [
        {'id': 't', 'text': 'x'},
      ]);
      now = now.add(const Duration(minutes: 1));
      await a.sync();
      line = CutRemote(server, 1 << 30);
      await a.sync();
      await b.sync();
      expect([for (final d in server.collections['spends']!) d['id']], ['one'], reason: 'cut after $left');
      expect((b.db.spends.all().length, b.db.tasks.day('2026-12-10').length), (1, 1), reason: 'cut after $left');
    }
  });

  test('in the background only the recent part is compared', () async {
    final server = MemoryRemote();
    final (a, b) = await pair(server);
    now = now.add(const Duration(days: 3));
    await b.db.notes.save({'id': '8', 'title': 'new'});
    await b.sync();
    server.reads.clear();
    await a.db.sync.check();
    expect(a.db.notes.get('8')?['title'], 'new');
    expect(server.reads.fold(0, (n, r) => n + (r.collection == accountsCollection ? 0 : r.documents)), lessThan(8));
  });

  test('indexes are added once', () async {
    final server = MemoryRemote();
    final (a, _) = await pair(server);
    expect(server.indexes.toSet(), {
      'notes taskpulse_key user_id,id',
      'notes taskpulse_changed user_id,updated_at',
      'spends taskpulse_key user_id,id',
      'spends taskpulse_changed user_id,updated_at',
    });
    server.indexes.clear();
    now = now.add(const Duration(days: 2));
    await a.sync();
    expect(server.indexes, isEmpty);
  });
}
