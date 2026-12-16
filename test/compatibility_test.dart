// The app must behave exactly like the desktop software. These tests run the
// software's own Python code and compare.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/core/crypto.dart';
import 'package:taskpulse/models/merge.dart';

import 'support.dart';

void main() {
  if (!hasDesktop) return; // the software's code isn't on this machine
  late Json made;
  setUpAll(() async => made = await desktop(['fixtures']));

  test('account passwords', () async {
    final password = made['password'] as String;
    expect(await verifyPassword(password, made['hash']), isTrue);
    expect(await verifyPassword('wrong', made['hash']), isFalse);
    final ours = await hashPassword(password, iterations: 1000);
    expect(await verifyPassword(password, ours), isTrue);
    expect(ours, isNot(await hashPassword(password, iterations: 1000)), reason: 'salted');
    const legacy = '5e884898da28047151d0e56f8dc6292773603d0d6aabbdd62a11ef721d1542d8'; // sha256("password")
    expect(await verifyPassword('password', legacy), isTrue);
    expect(await verifyPassword('x', null), isFalse);
    expect(await verifyPassword('x', r'pbkdf2_sha256$bad'), isFalse);
  });

  test('vault', () async {
    final key = await Fernet.fromMaster(made['master'] as String, base64.decode(made['salt'] as String));
    expect(key.decrypt(made['verification'] as String), vaultVerificationText);
    expect(key.decrypt(made['secret'] as String), 's3cret ₹!');
    expect(key.decrypt(key.encrypt('round trip ₹')), 'round trip ₹');
    final other = Fernet(List.filled(32, 1));
    expect(() => other.decrypt(made['secret'] as String), throwsA(isA<WrongKeyException>()));
    expect(() => key.decrypt('nonsense'), throwsA(isA<WrongKeyException>()));
  });

  test('merging a day', () {
    for (final c in made['merges'] as List) {
      final ours = c['ours'] as Json?, theirs = c['theirs'] as Json?;
      expect(mergeDay(ours, theirs), c['merged'], reason: jsonEncode(c));
    }
  });

  test('saving a day', () {
    for (final c in made['stamps'] as List) {
      final tasks = [for (final t in c['tasks'] as List) t as Json];
      expect(stampDay(c['previous'] as Json?, tasks, '2026-12-17T00:00:00'), c['result'], reason: jsonEncode(c));
    }
  });
}
