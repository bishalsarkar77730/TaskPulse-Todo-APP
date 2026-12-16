// The app and the real desktop software taking turns on one database. It is a
// simulated one unless a throwaway server is given:
//   flutter test test/shared_database_test.dart --dart-define=MONGO=mongodb://127.0.0.1:27099
// Its contents are erased.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/core/crypto.dart';
import 'package:taskpulse/models/auth.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/remote.dart';
import 'package:taskpulse/models/sync.dart';

import 'support.dart';

const _real = String.fromEnvironment('MONGO');
const server = _real == '' ? 'mongodb://simulated' : _real;
const day = '2026-12-20';

void main() {
  if (!hasDesktop) return; // the software's code isn't on this machine
  late String pc;
  late AppDatabase phone;
  final shared = MemoryRemote();
  final OpenRemote open = _real == '' ? shared.open : MongoRemote.open;

  Future<Json> onPc(List<List<Object?>> steps) async {
    final file = File('$pc/shared.json');
    shared.save(file);
    final result = await desktop([pc, for (final s in steps) jsonEncode(s)],
        database: _real == '' ? 'memory:${file.path}' : _real);
    shared.load(file);
    return result;
  }

  Map<String, Object?> phoneDay() => {
        for (final t in phone.tasks.day(day)) '${t['id']}': [t['text'], t['completed']]
      };
  Json task(String id, String text, [bool done = false]) => {'id': id, 'text': text, 'completed': done};
  Future<void> syncPhone() async => expect(await phone.sync.syncNow(), isNull);

  setUp(() async {
    pc = (await Directory.systemTemp.createTemp('taskpulse-pc-')).path;
    phone = await newPhone(openRemote: open);
    final remote = await open(server);
    for (final name in [for (final r in phone.repositories) r.name, deletedCollection, accountsCollection]) {
      await remote.deleteMany(name, {});
    }
    await remote.close();
  });
  tearDown(() => phone.sync.dispose());

  test('one account on the PC and the phone', () async {
    await onPc([
      ['register', 'Asha', 'asha@example.com', 'password123'],
      ['note', 'n1', 'From the PC'],
      ['habit', 'h1', 'Read'],
      ['wallet', 'बैंक खाता', 42000.5],
      ['setting', 'currency', 'USD'],
      ['day', day, [task('a', 'Gym'), task('b', 'Report')]],
      ['vault', 'correct horse 1', 'Bank', 's3cret!'],
      ['connect', server],
    ]);

    await expectLater(phone.auth.signInFromDatabase(server, 'asha@example.com', 'wrong'), throwsA(isA<AuthException>()));
    await phone.auth.signInFromDatabase(server, 'Asha@Example.com', 'password123');
    await syncPhone();
    expect(phone.sync.state, SyncState.synced);
    expect(phone.notes.get('n1')?['title'], 'From the PC');
    expect(phone.habits.get('h1')?['name'], 'Read');
    expect(phone.wallets.get('बैंक खाता')?['balance'], 42000.5);
    expect(phone.setting('currency'), 'USD');
    expect(phoneDay(), {'a': ['Gym', false], 'b': ['Report', false]});
    final vault = phone.vault.get('vault')!;
    final key = await Fernet.fromMaster('correct horse 1', base64.decode('${vault['salt']}'));
    expect(key.decrypt('${phone.passwords.all().single['password']}'), 's3cret!');

    // Phone edits appear on the PC, including a password it encrypted.
    await phone.notes.save({'id': 'n2', 'title': 'From the phone', 'content': ''});
    await phone.passwords.save({'service': 'Mail', 'username': 'me', 'password': key.encrypt('ph0ne ₹')});
    await phone.tasks.saveDay(day, [task('a', 'Gym', true), task('b', 'Report'), task('c', 'Call')]);
    await syncPhone();
    var seen = await onPc([['sync'], ['vault', 'correct horse 1']]);
    expect(seen['other_device_wrote'], isTrue);
    expect(seen['notes'], {'n1': 'From the PC', 'n2': 'From the phone'});
    expect(seen['secrets'], {'Bank': 's3cret!', 'Mail': 'ph0ne ₹'});
    expect((seen['days'] as Map)[day], {'a': ['Gym', true], 'b': ['Report', false], 'c': ['Call', false]});

    // Both edit the same day without seeing each other's change.
    await phone.tasks.saveDay(day, [task('a', 'Gym', true), task('b', 'Report', true), task('c', 'Call')]);
    await syncPhone();
    seen = await onPc([
      ['day', day, [task('a', 'Gym', true), task('b', 'Report'), task('d', 'Shop')]], // removes c, adds d
      ['sync'],
    ]);
    const both = {'a': ['Gym', true], 'b': ['Report', true], 'd': ['Shop', false]};
    expect((seen['days'] as Map)[day], both);
    await syncPhone();
    expect(phoneDay(), both);

    // Deletions reach the other side and stay deleted.
    await phone.notes.delete('n1');
    await syncPhone();
    seen = await onPc([['sync'], ['delete', 'habits', 'h1'], ['sync']]);
    expect(seen['notes'], {'n2': 'From the phone'});
    await syncPhone();
    expect(phone.habits.all(), isEmpty);
    expect(phone.notes.get('n1'), isNull);
    await phone.trash.restore(phone.trash.all().single['id'] as String);
    await syncPhone();
    seen = await onPc([['sync']]);
    expect(seen['notes'], {'n1': 'From the PC', 'n2': 'From the phone'}, reason: 'a restored note comes back');

    // Work mode started on the PC reaches the phone, and back.
    final heard = <Json>[];
    phone.sync.onWorkMode = heard.add;
    await onPc([['sync'], ['work', 'Work', 60]]);
    await syncPhone();
    expect(heard.single, allOf(containsPair('on', true), containsPair('mode', 'Work'), containsPair('device', 'computer')));
    await phone.sync.shareWorkMode({...heard.single, 'on': false, 'changed_at': nowIso(), 'device': 'phone'});
    seen = await onPc([['sync']]);
    expect(seen['work'], allOf(containsPair('on', false), containsPair('device', 'phone')));
    expect(heard, hasLength(1), reason: 'the phone isn\'t told about its own change');

    // A password changed on the PC works on the phone.
    await onPc([['sync'], ['password', 'new-password'], ['sync']]);
    await syncPhone();
    await phone.auth.signOut();
    await expectLater(phone.auth.signIn('asha@example.com', 'password123'), throwsA(isA<AuthException>()));
    await phone.auth.signIn('asha@example.com', 'new-password');
  });

  test('an account started on the phone', () async {
    await phone.auth.register('Asha', 'asha@example.com', 'password123');
    await phone.notes.save({'id': 'p', 'title': 'Phone first', 'content': ''});
    await phone.auth.connectDatabase(server);
    var seen = await onPc([['from_database', server, 'asha@example.com', 'password123'], ['sync']]);
    expect(seen['ok'], isTrue, reason: '${seen['message']}');
    expect(seen['user_id'], phone.userId);
    expect(seen['notes'], {'p': 'Phone first'});

    await phone.auth.deleteAccount('password123', everywhere: true);
    expect(phone.userId, isNull);
    final remote = await open(server);
    expect(await remote.find('notes', {}), isEmpty);
    expect(await remote.find(accountsCollection, {}), isEmpty);
    await remote.close();
  });

  test('two accounts with the same email become one', () async {
    await onPc([
      ['register', 'Asha', 'asha@example.com', 'password123'],
      ['note', 'pc', 'PC'],
      ['day', day, [task('a', 'PC task')]],
      ['connect', server],
    ]);
    await phone.auth.register('Asha', 'asha@example.com', 'password456');
    await phone.notes.save({'id': 'phone', 'title': 'Phone', 'content': ''});
    await phone.tasks.saveDay(day, [task('b', 'Phone task')]);
    await phone.auth.connectDatabase(server);
    final seen = await onPc([['sync']]);
    expect(seen['user_id'], phone.userId);
    expect(seen['notes'], {'pc': 'PC', 'phone': 'Phone'});
    expect((seen['days'] as Map)[day], {'a': ['PC task', false], 'b': ['Phone task', false]});
    expect(phoneDay(), (seen['days'] as Map)[day]);
  });
}
