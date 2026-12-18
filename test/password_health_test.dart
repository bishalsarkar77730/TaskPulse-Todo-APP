import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/password_health.dart';
import 'package:taskpulse/controllers/vault.dart';
import 'package:taskpulse/core/crypto.dart';

import 'support.dart';

PasswordFacts _entry(
  String id,
  String password, {
  String service = 'Site',
  String username = 'someone',
  String url = '',
  String changedAt = '',
}) => (id: id, password: password, service: service, username: username, url: url, changedAt: changedAt);

void main() {
  final now = DateTime(2026, 12, 18, 10);

  test('weak: short, too few kinds of characters, common or built from the name', () {
    expect(isWeakPassword('Ab1!xyz'), isTrue);
    expect(isWeakPassword('abcdefghijkl'), isTrue);
    expect(isWeakPassword('abcdefgh1234'), isTrue);
    expect(isWeakPassword('Abcdefgh1234'), isFalse);
    expect(isWeakPassword('zq7!vmrt8kpw'), isFalse);
    expect(isWeakPassword('Tr0ub4dor&3x'), isFalse);
    expect(commonPasswords, contains('password@123'));
    expect(commonPasswords.length, greaterThan(190));
    expect(isWeakPassword('Password@123'), isTrue);
    expect(isWeakPassword('Asha#2026xyz', username: 'asha@example.com'), isTrue);
    expect(isWeakPassword('Asha#2026xyz', username: 'bo'), isFalse);
    expect(isWeakPassword('MyGithub#2026', service: 'Work stuff', url: 'https://github.com/login'), isTrue);
    expect(isWeakPassword('Netflix#2026x', service: 'Net Flix'), isTrue);
    expect(isWeakPassword('Www#Login2026x', url: 'www.login.example.com'), isFalse);
    expect(passwordKinds('aA1 '), 4);
    expect(passwordKinds('पासवर्ड123'), 2);
  });

  test('old: 365 days or more since the password changed; unknown is not old', () {
    expect(isOldPassword('', now), isFalse);
    expect(isOldPassword('not a date', now), isFalse);
    expect(isOldPassword(DateTime(2025, 12, 19, 10).toIso8601String(), now), isFalse);
    expect(isOldPassword(DateTime(2025, 12, 18, 10).toIso8601String(), now), isTrue);
    expect(isOldPassword(DateTime(2020, 1, 1).toIso8601String(), now), isTrue);
    expect(isOldPassword(DateTime(2027, 1, 1).toIso8601String(), now), isFalse);
  });

  test('reused, weak and old together, with counts and summary', () {
    final health = passwordHealth([
      _entry('a', 'Strong#Pass91x'),
      _entry('b', 'Strong#Pass91x', changedAt: DateTime(2024, 5, 1).toIso8601String()),
      _entry('c', 'qwerty'),
      _entry('d', 'Unique!Value77', changedAt: now.toIso8601String()),
      _entry('e', ''),
    ], now);
    expect(health['a'], {PasswordFlag.reused});
    expect(health['b'], {PasswordFlag.reused, PasswordFlag.old});
    expect(health['c'], {PasswordFlag.weak});
    expect(health['d'], isEmpty);
    expect(health['e'], {PasswordFlag.weak});
    final counts = healthCounts(health);
    expect(counts, {PasswordFlag.reused: 2, PasswordFlag.weak: 2, PasswordFlag.old: 1});
    expect(healthSummary(counts), '2 reused · 2 weak · 1 old');
  });

  test('the vault records when a password changes and checks only while unlocked', () async {
    final db = await signedInPhone();
    final vault = VaultController(db, deriveKey: (master, salt) async => Fernet(pbkdf2Sync(master, salt, 2)));
    addTearDown(vault.dispose);
    await vault.createMaster('correct horse 1');
    final a = await vault.addEntry(service: 'Mail', username: 'asha', password: 'Strong#Pass91x');
    final b = await vault.addEntry(service: 'Bank', username: 'asha', password: 'Strong#Pass91x');
    final c = await vault.addEntry(service: 'Shop', username: 'asha', password: 'letmein');
    final added = '${db.passwords.get(a)!['password_changed_at']}';
    expect(DateTime.tryParse(added), isNotNull);
    expect(vault.entry(a)!['password_changed_at'], added);

    await db.passwords.save({...db.passwords.get(a)!, 'password_changed_at': '2020-01-01T00:00:00.000'});
    await vault.updateEntry(a, password: 'Strong#Pass91x', notes: 'same password');
    expect(db.passwords.get(a)!['password_changed_at'], '2020-01-01T00:00:00.000');
    expect(vault.health()[a], {PasswordFlag.reused, PasswordFlag.old});
    expect(vault.health()[b], {PasswordFlag.reused});
    expect(vault.health()[c], {PasswordFlag.weak});

    await vault.updateEntry(a, password: 'Fresh!Secret42');
    expect(db.passwords.get(a)!['password_changed_at'], isNot('2020-01-01T00:00:00.000'));
    expect(vault.health()[a], isEmpty);
    expect(vault.health()[b], isEmpty);

    await db.passwords.save({...db.passwords.get(b)!, 'password_changed_at': null});
    await vault.updateEntry(b, username: 'asha2');
    expect(db.passwords.get(b)!['password_changed_at'], isNull);
    expect(vault.health()[b], isEmpty);

    vault.lock();
    expect(vault.health(), isEmpty);
  });

  test('without a change stamp the later of updated and created is used, like the PC', () {
    expect(passwordChangedAt({'password_changed_at': '2026-01-02T03:04:05', 'updated_at': '2026-12-01T00:00:00'}),
        '2026-01-02T03:04:05');
    expect(passwordChangedAt({'created_at': '2024-05-01T08:00:00', 'updated_at': '2025-02-01T08:00:00'}),
        '2025-02-01T08:00:00');
    expect(passwordChangedAt({'password_changed_at': null, 'created_at': '2024-05-01T08:00:00'}), '2024-05-01T08:00:00');
    expect(passwordChangedAt({}), '');
    expect(isOldPassword(passwordChangedAt({'created_at': '2024-05-01T08:00:00', 'updated_at': '2025-02-01T08:00:00'}), now),
        isTrue);
    expect(isOldPassword(passwordChangedAt({'created_at': '2024-05-01T08:00:00', 'updated_at': '2026-06-01T08:00:00'}), now),
        isFalse);
  });
}
