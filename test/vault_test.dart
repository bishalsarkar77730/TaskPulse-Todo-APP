import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/vault.dart';
import 'package:taskpulse/core/crypto.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';

import 'support.dart';

const _master = 'correct horse 1';

Future<Fernet> _quick(String master, List<int> salt) async => Fernet(pbkdf2Sync(master, salt, 2));

VaultController _vault(AppDatabase db, {Duration autoLock = const Duration(minutes: 5)}) {
  final vault = VaultController(db,
      deriveKey: _quick, autoLockAfter: autoLock, clearClipboardAfter: const Duration(milliseconds: 40));
  addTearDown(vault.dispose);
  return vault;
}

Matcher _fails(String words) => throwsA(isA<VaultException>().having((e) => e.message, 'message', contains(words)));

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  String? clipboard;
  setUp(() {
    clipboard = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String?;
      if (call.method == 'Clipboard.getData') return clipboard == null ? null : {'text': clipboard};
      return null;
    });
  });

  test('the same rule for master passwords as the desktop', () {
    expect(masterPasswordProblem(''), 'Enter a password.');
    expect(masterPasswordProblem('abc1'), contains('8 characters'));
    expect(masterPasswordProblem('12345678'), contains('Mix'));
    expect(masterPasswordProblem('abcdefgh'), contains('Mix'));
    expect(masterPasswordProblem('abcdefg1', 'abcdefg2'), contains('match'));
    expect(masterPasswordProblem('abcdefg1', 'abcdefg1'), isNull);
  });

  test('create, lock, wrong and right password', () async {
    final db = await signedInPhone();
    final vault = _vault(db);
    expect(vault.isInitialised, isFalse);
    await expectLater(vault.createMaster('short'), _fails('8 characters'));
    await vault.createMaster(_master);
    expect((vault.isInitialised, vault.isUnlocked), (true, true));
    await expectLater(vault.createMaster(_master), _fails('already'));

    vault.lock();
    expect(vault.isUnlocked, isFalse);
    expect(vault.entries(), isEmpty);
    expect(await vault.unlock('wrong horse 1'), isFalse);
    expect(await vault.unlock(''), isFalse);
    expect(vault.isUnlocked, isFalse);
    expect(await vault.unlock(_master), isTrue);
    expect(vault.isUnlocked, isTrue);
  });

  test('entries: add, change, search, delete and undo', () async {
    final db = await signedInPhone();
    final vault = _vault(db);
    await expectLater(vault.addEntry(service: 'a', username: 'b', password: 'c'), throwsA(isA<VaultLocked>()));
    await vault.createMaster(_master);
    await expectLater(vault.addEntry(service: ' ', username: 'b', password: 'c'), _fails('service'));
    await expectLater(vault.addEntry(service: 'a', username: '', password: 'c'), _fails('username'));
    await expectLater(vault.addEntry(service: 'a', username: 'b', password: ''), _fails('password'));
    await vault.addEntry(service: 'Zoo', username: 'z', password: 'zz');
    final id = await vault.addEntry(
        service: ' GitHub ', username: 'asha', password: 'pä ss₹', url: 'https://github.com', notes: 'work');

    final stored = db.passwords.get(id)!;
    expect(stored.keys.toSet(), {
      'id', 'service', 'url', 'username', 'password', 'notes', 'created_at', 'user_id', 'updated_at', //
    });
    expect(stored['service'], 'GitHub');
    expect(jsonEncode(stored), isNot(contains('pä ss')));
    expect([for (final e in vault.entries()) e['service']], ['GitHub', 'Zoo']);
    expect(vault.entries().first.containsKey('password'), isFalse);
    expect(vault.entries('github.com'), hasLength(1));
    expect(vault.reveal(id), 'pä ss₹');

    await db.passwords.save({...stored, 'future_field': 1});
    await vault.updateEntry(id, username: 'asha2');
    expect(vault.reveal(id), 'pä ss₹');
    expect(db.passwords.get(id)!['future_field'], 1);
    await vault.updateEntry(id, password: 'new one');
    expect(vault.reveal(id), 'new one');
    expect(vault.entry(id)!['username'], 'asha2');

    await vault.deleteEntry(id);
    expect(vault.entry(id), isNull);
    expect(jsonEncode(db.trash.all()), isNot(contains('new one')));
    await vault.restoreEntry(id);
    expect(vault.reveal(id), 'new one');

    vault.lock();
    expect(() => vault.reveal(id), throwsA(isA<VaultLocked>()));
  });

  test('locks by itself, but not while in use', () async {
    final vault = _vault(await signedInPhone(), autoLock: const Duration(milliseconds: 300));
    await vault.createMaster(_master);
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      vault.touch();
    }
    expect(vault.isUnlocked, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(vault.isUnlocked, isFalse);
  });

  test('locks when the account or the vault changes', () async {
    final db = await signedInPhone();
    final vault = _vault(db);
    await vault.createMaster(_master);
    db.userId = 'somebody-else';
    expect(vault.isUnlocked, isFalse);
    db.changed();
    db.userId = 'user-1';
    expect(vault.isUnlocked, isFalse, reason: 'the key is gone, not just hidden');

    await vault.unlock(_master);
    var told = 0;
    vault.addListener(() => told++);
    await db.vault.save({...db.vault.get('vault')!, 'salt': base64.encode(randomBytes(16))});
    expect(vault.isUnlocked, isFalse);
    expect(told, 1);
  });

  test('locking during an unlock wins', () async {
    final vault = _vault(await signedInPhone());
    await vault.createMaster(_master);
    vault.lock();
    final unlocking = vault.unlock(_master);
    vault.lock(); // the app went to the background
    await expectLater(unlocking, throwsA(isA<VaultLocked>()));
    expect(vault.isUnlocked, isFalse);
  });

  test('no second vault while the database can\'t be checked', () async {
    final remote = MemoryRemote()..offline = true;
    final db = await signedInPhone(openRemote: remote.open);
    db.sync.configure('mongodb://x');
    final vault = _vault(db);
    await expectLater(vault.createMaster(_master), _fails('reach your database'));
    remote.offline = false;
    await db.sync.syncNow();
    expect(vault.createProblem, isNull);
    db.sync.configure(null);
  });

  test('old unencrypted copies are erased', () async {
    final db = await signedInPhone();
    final vault = _vault(db);
    await vault.createMaster(_master);
    vault.lock();
    await db.passwords.save({'id': 'p', 'service': 's', '_plain': 'oops'});
    await vault.unlock(_master);
    expect(db.passwords.get('p')!['_plain'], isNull);
  });

  test('a copied password leaves the clipboard, unless something else took its place', () async {
    final vault = _vault(await signedInPhone());
    await vault.createMaster(_master);
    final id = await vault.addEntry(service: 's', username: 'me', password: 'secret');
    Future<void> later() => Future<void>.delayed(const Duration(milliseconds: 120));

    await vault.copyPassword(id);
    expect(clipboard, 'secret');
    vault.lock(); // must not stop it
    await later();
    expect(clipboard, '');

    await vault.unlock(_master);
    await vault.copyPassword(id);
    clipboard = 'mine';
    await later();
    expect(clipboard, 'mine');

    await vault.copyUsername(id);
    await later();
    expect(clipboard, 'me');

    // In the background the clipboard can't be read: cleared on return.
    await vault.copyPassword(id);
    clipboard = null;
    await later();
    clipboard = 'secret';
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await later();
    expect(clipboard, '');
  });

  test('generated passwords', () {
    for (var i = 0; i < 50; i++) {
      final password = VaultController.generatePassword(length: 12);
      expect(password, hasLength(12));
      for (final kind in ['[a-z]', '[A-Z]', '[0-9]', r'[!@#$%^&*]']) {
        expect(password, matches(kind));
      }
    }
    expect(VaultController.generatePassword(symbols: false), matches(r'^[a-zA-Z0-9]{18}$'));
    expect(VaultController.generatePassword(length: 3), hasLength(8));
  });

  group('with the desktop', skip: hasDesktop ? false : 'needs the desktop software', () {
    test('its vault opens here, and ours there', () async {
      final made = await desktop(['fixtures']);
      final db = await signedInPhone();
      await db.vault.save({'key': 'vault', 'salt': made['salt'], 'verification': made['verification']});
      await db.passwords.save({'id': 'p', 'service': 'Bank', 'username': 'me', 'password': made['secret']});
      final vault = VaultController(db); // the real, slow key
      addTearDown(vault.dispose);
      expect(await vault.unlock('correct horse 2'), isFalse);
      expect(await vault.unlock(made['master'] as String), isTrue);
      expect(vault.reveal('p'), 's3cret ₹!');

      await db.vault.delete('vault');
      expect(vault.isUnlocked, isFalse);
      await vault.createMaster('phöne vault 9');
      final id = await vault.addEntry(service: 'Mail', username: 'me', password: 'ünlock ₹');
      final input = jsonEncode({'vault': db.vault.get('vault'), 'entry': db.passwords.get(id)});
      final file = File('${Directory.systemTemp.createTempSync('taskpulse-vault-').path}/v.json')
        ..writeAsStringSync(input);
      final result = Process.runSync(
          python,
          [
            '-c',
            '''
import json, os, sys, tempfile
os.environ["APPDATA"] = tempfile.mkdtemp()
sys.path.insert(0, "../soft")
from taskpulse.controllers import _crypto as c
d = json.load(open(sys.argv[1], encoding="utf-8"))
key = c.derive_key("ph\\u00f6ne vault 9", c.decode_salt(d["vault"]["salt"]))
print("@@" + json.dumps({"ok": c.decrypt_text(d["vault"]["verification"], key) == c.VERIFICATION_TEXT,
                         "password": c.decrypt_text(d["entry"]["password"], key)}))
''',
            file.path,
          ],
          stdoutEncoding: utf8);
      final seen = jsonDecode('${result.stdout}'.split('@@').last) as Json;
      expect(seen, {'ok': true, 'password': 'ünlock ₹'});
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
