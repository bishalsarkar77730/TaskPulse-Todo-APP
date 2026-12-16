import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:taskpulse/models/store.dart';

void main() {
  late Directory folder;
  final key = List.generate(32, (i) => i * 7 % 256);
  final long = 'हिन्दी "text" ' * 2000;

  setUp(() async => folder = await Directory.systemTemp.createTemp('taskpulse-store'));
  tearDown(() async {
    await Hive.close();
    await folder.delete(recursive: true);
  });

  Future<LocalStore> open() => LocalStore.openAt(folder.path, key: key, name: 'it');
  Future<Box<String>> openPlainly() =>
      Hive.openBox<String>('it', path: folder.path, encryptionCipher: HiveAesCipher(key));

  Map<String, dynamic> contents(LocalStore store) => {
    for (final name in ['notes', 'todos', 'trash']) name: store.all(name, 'u'),
    'theme': store.setting('theme'),
  };

  Future<void> change(LocalStore store) async {
    await store.putAll('notes', 'u', {
      for (var i = 0; i < 150; i++) 'n$i': {'id': 'n$i', 'content': i.isEven ? long : 'short $i'},
    });
    await store.putAll('todos', 'u', {
      '2026-01-02': {'date': '2026-01-02'},
      'खाता': {'name': 'खाता'},
    });
    await store.put('trash', 'u', 't', {'id': 't', 'payload': long});
    await store.put('notes', 'u', 'n1', {'id': 'n1', 'content': 'written again'});
    await store.remove('notes', 'u', [for (var i = 20; i < 150; i++) 'n$i']);
    await store.setSetting('theme', {'dark': true});
  }

  test('what it writes can be read without it, by the plain Hive cipher', () async {
    final store = await open();
    await change(store);
    final expected = contents(store);
    final length = expected['notes'].length as int;
    expect(length, 20);
    await store.close();

    final box = await openPlainly();
    expect(box.length, length + 4);
    expect(box.get('notes/u/n1'), '["n1",{"id":"n1","content":"written again"}]');
    expect(box.get('settings/-/theme'), '{"dark":true}');
    expect(box.containsKey('notes/u/n20'), isFalse);
    await box.compact();
    await box.close();

    expect(contents(await open()), expected);
  });

  test('what the plain Hive cipher wrote can be read, changed and compacted', () async {
    final box = await openPlainly();
    await box.put('notes/u/a', '["a",{"id":"a","content":"first"}]');
    await box.put('notes/u/a', '["a",{"id":"a","content":"second"}]');
    await box.put('notes/u/b', '["b",{"id":"b"}]');
    await box.delete('notes/u/b');
    await box.put('settings/-/theme', '"dark"');
    await box.close();

    var store = await open();
    expect(store.all('notes', 'u'), {
      'a': {'id': 'a', 'content': 'second'},
    });
    expect(store.setting('theme'), 'dark');
    await change(store);
    await store.put('notes', 'other', 'x', {'id': 'x'});
    final expected = contents(store);
    await store.close();

    store = await open();
    await store.removeUser('other');
    expect(contents(store), expected);
    await store.close();
    final again = await openPlainly();
    expect(again.get('notes/u/a'), '["a",{"id":"a","content":"second"}]');
    await again.close();
    expect(contents(await open()), expected);
  });

  test('a write that was cut off costs only that write', () async {
    final store = await open();
    await store.put('notes', 'u', 'a', {'content': 'kept'});
    await store.put('notes', 'u', 'b', {'content': long});
    await store.close();
    final file = File('${folder.path}/it.hive');
    final bytes = await file.readAsBytes();
    await file.writeAsBytes(bytes.sublist(0, bytes.length - 100));
    expect((await open()).all('notes', 'u'), {
      'a': {'content': 'kept'},
    });
  });

  test('keys, counts and order match the records, whatever the key', () async {
    var store = await open();
    for (final id in ['b', 'खाता', 'a b', 'c', 'a']) {
      await store.put('wallets', 'u', id, {'id': id, 'updated_at': 'at $id'});
    }
    await store.put('wallets', 'u2', 'z', {'id': 'z'});
    for (var round = 0; round < 2; round++) {
      final all = store.all('wallets', 'u');
      expect(all.length, 5);
      expect(store.keys('wallets', 'u'), all.keys);
      expect(store.count('wallets', 'u'), 5);
      expect(store.stamps('wallets', 'u'), [for (final id in all.keys) (id, 'at $id')]);
      expect(all.keys.toList().sublist(2), ['a', 'b', 'c']);
      expect(store.each('wallets', 'u', mentioning: '"at c"').map((e) => e.key), ['c']);
      expect(store.each('wallets', 'u', mentioning: 'खाता').map((e) => e.key), ['खाता']);
      await store.close();
      store = await open();
    }
    expect(store.keys('wallets', 'nobody'), isEmpty);
    expect(store.count('wallets', 'nobody'), 0);
  });

  test('callers get copies, also of long notes', () async {
    await change(await open());
    await Hive.close();
    final store = await open();
    for (final (name, id, field) in [('notes', 'n0', 'content'), ('notes', 'n1', 'content')]) {
      final before = store.get(name, 'u', id)![field];
      store.get(name, 'u', id)![field] = 'changed';
      store.each(name, 'u').first.value[field] = 'changed';
      expect(store.get(name, 'u', id)![field], before);
    }
  });

  test('going through records survives changes made on the way', () async {
    final store = await open();
    await store.putAll('notes', 'u', {
      for (final id in ['a', 'b', 'c', 'd']) id: {'id': id},
    });
    final seen = <String>[];
    for (final e in store.each('notes', 'u')) {
      seen.add(e.key);
      if (e.key == 'a') {
        await store.remove('notes', 'u', ['b']);
        await store.put('notes', 'u', 'aa', {'id': 'aa'});
      }
    }
    expect(seen, ['a', 'c', 'd']);
    expect(store.keys('notes', 'u'), ['a', 'aa', 'c', 'd']);
  });

  test('a user can be moved and erased', () async {
    var store = await open();
    await change(store);
    await store.close();
    store = await open();
    await store.moveUser('u', 'v');
    expect(store.count('notes', 'u'), 0);
    expect(store.count('notes', 'v'), 20);
    expect(store.get('todos', 'v', 'खाता'), {'name': 'खाता', 'user_id': 'v'});
    await store.removeUser('v');
    expect(store.all('notes', 'v'), isEmpty);
    await store.close();
    store = await open();
    expect(store.all('notes', 'v'), isEmpty);
    expect(store.setting('theme'), {'dark': true});
  });

  test('a write that fails is taken back', () async {
    final store = await open();
    await store.put('notes', 'u', 'a', {'content': 'old'});
    await store.close();
    await expectLater(store.put('notes', 'u', 'a', {'content': 'new'}), throwsA(anything));
    await expectLater(store.put('notes', 'u', 'b', {'content': 'new'}), throwsA(anything));
    await expectLater(store.remove('notes', 'u', ['a']), throwsA(anything));
    expect(store.all('notes', 'u'), {
      'a': {'content': 'old'},
    });
  });
}
