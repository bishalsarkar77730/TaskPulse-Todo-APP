import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/export.dart';
import 'package:taskpulse/controllers/safety.dart';
import 'package:taskpulse/controllers/search.dart';
import 'package:taskpulse/core/crypto.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';

import 'support.dart';

Future<Json> desktopExport(String step, String path) async {
  final result = await Process.run(
    python,
    ['test/export_desktop.py', step, path],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
    environment: {'PYTHONUTF8': '1'},
  );
  final output = '${result.stdout}', at = output.indexOf('@@');
  if (at < 0) throw StateError('The desktop code failed:\n$output\n${result.stderr}');
  return jsonDecode(output.substring(at + 2)) as Json;
}

const master = 'correct horse 1';

Future<Fernet> addVault(AppDatabase db, {String password = master}) async {
  final salt = randomBytes(16), key = await Fernet.fromMaster(password, salt);
  await db.vault.save({
    'key': 'vault',
    'salt': base64.encode(salt),
    'verification': key.encrypt(vaultVerificationText),
  });
  return key;
}

Future<List<SearchHit>?> search(AppDatabase db, String query) =>
    gather(RecordSearch(db).scan(query), limit: RecordSearch.limit, wanted: () => true);

void main() {
  late AppDatabase db;
  setUp(() async => db = await signedInPhone());
  tearDown(() => db.sync.dispose());

  List<int> file(Json data) => utf8.encode(jsonEncode({'app': 'TaskPulse', ...data}));

  group('search', () {
    Future<void> fill() async {
      await db.tasks.saveDay('2026-12-20', [
        {'id': 'a', 'text': 'Call the bank', 'completed': false},
        {
          'id': 'b',
          'text': 'Errands',
          'completed': false,
          'subtasks': [
            {'text': 'Visit BANK'},
          ],
        },
        {'id': 'c', 'text': 'Gym', 'completed': false},
      ]);
      await db.notes.save({'id': 'n', 'title': '', 'content': '<p>The <b>bank</b>\n opens   at 9</p>'});
      await db.goals.save({
        'id': 'g',
        'title': 'Save',
        'description': '',
        'steps': [
          {'text': 'bank it'},
        ],
      });
      await db.habits.save({'id': 'h', 'name': 'Bank coins'});
      await db.reminders.save({'id': 'r', 'text': 'bank app', 'mode': 'interval', 'interval': 45});
      await db.spends.save({'id': 's', 'name': '', 'category': 'Bank fees', 'amount': 120, 'date': '2025-03-04'});
      await db.passwords.save({
        'id': 'p',
        'service': 'MyBank',
        'username': 'asha',
        'password': 'bankbank',
        'notes': 'x',
      });
      await db.passwords.save({'id': 'q', 'service': 'Mail', 'username': 'asha', 'password': 'bank', 'notes': 'bank'});
      await db.fixedSpends.save({'id': 'f', 'where': 'Bank loan', 'amount': 500});
      await db.savings.save({'id': 'sv', 'title': 'Gold', 'source': 'bank', 'amount': 10});
      await db.wallets.save({'id': 'Bank of X', 'balance': 1});
      await db.borrowing.save({'id': 'e', 'where': 'Bank EMI', 'monthly_pay': 99});
      await db.givenMoney.save({'id': 'm', 'person': 'Ravi', 'purpose': 'bank deposit', 'amount': 5});
    }

    test('finds the same things as the software', () async {
      await fill();
      final hits = (await search(db, '  BANK '))!;
      expect(hits.map((h) => h.kind), [SearchKind.task, SearchKind.task, ...SearchKind.values.skip(1)]);
      String detail(SearchKind kind) => hits.lastWhere((h) => h.kind == kind).detail;
      expect(hits.first.id, '2026-12-20');
      expect(hits[2].label, 'Untitled note');
      expect(detail(SearchKind.note), 'The bank opens at 9');
      expect(detail(SearchKind.reminder), 'Every 45 min');
      expect(detail(SearchKind.spend), '4 Mar 2025 · ₹120');
      expect(hits.singleWhere((h) => h.kind == SearchKind.password).label, 'MyBank', reason: 'only names are searched');
    });

    test('needs two letters and stops at the limit', () async {
      expect(await search(db, 'b'), isEmpty);
      await db.tasks.saveDay('2026-12-20', [
        for (var i = 0; i < 60; i++) {'id': '$i', 'text': 'Gym'},
      ]);
      expect(await search(db, 'gym'), hasLength(RecordSearch.limit));
    });
  });

  test('the safety reminder', () async {
    final safety = SafetyController(db);
    for (var i = 0; i < 9; i++) {
      await db.notes.save({'title': '$i'});
    }
    expect(safety.wanted && safety.hasEnough, isFalse);
    await db.wallets.save({'id': 'Cash', 'balance': 0});
    expect(safety.wanted && safety.hasEnough, isTrue);
    await safety.dismiss();
    expect(safety.wanted && safety.hasEnough, isFalse);
  });

  test('the safety reminder stays away once a database is connected', () async {
    final server = MemoryRemote(), phone = await signedInPhone(openRemote: server.open);
    addTearDown(phone.sync.dispose);
    for (var i = 0; i < 10; i++) {
      await phone.notes.save({'title': '$i'});
    }
    expect(SafetyController(phone).wanted, isTrue);
    await phone.auth.connectDatabase('mongodb://x');
    expect(SafetyController(phone).wanted, isFalse);
  });

  group('import', () {
    test('adds only what is missing', () async {
      await db.notes.save({'id': 'n', 'title': 'Mine'});
      final result = await ExportController(db).import(
        file({
          'notes': [
            {'id': 'n', 'title': 'Theirs', 'user_id': 'other'},
            {'id': 'm', 'title': 'New', 'user_id': 'other'},
            {'title': 'no id'},
            'rubbish',
          ],
          'tasks': [
            {
              'date': '2026-12-20',
              'tasks': [
                {'id': 'a', 'text': 'Gym'},
              ],
            },
            {'date': '2026-12-21', 'tasks': 'damaged'},
          ],
        }),
      );
      expect(result.added, {'note': 1, 'day of tasks': 1});
      expect(db.notes.get('n')?['title'], 'Mine');
      expect(db.notes.get('m'), containsPair('user_id', 'user-1'));
      expect(db.tasks.day('2026-12-20').single['text'], 'Gym');
    });

    test('skips saved passwords of another vault', () async {
      await addVault(db);
      final data = {
        'vault': [
          {'key': 'vault', 'salt': 'other', 'verification': 'x'},
        ],
        'passwords_encrypted': [
          {'id': 'p', 'service': 'Mail', 'password': 'x'},
        ],
        'habits': [
          {'id': 'h', 'name': 'Read'},
        ],
      };
      var result = await ExportController(db).import(file(data));
      expect(result.vaultSkipped, isTrue);
      expect(result.added, {'habit': 1});
      expect(db.passwords.all(), isEmpty);

      await db.vault.delete('vault');
      result = await ExportController(db).import(file(data));
      expect(result.vaultSkipped, isFalse);
      expect(result.added, {'saved password': 1});
      expect(db.vault.get('vault')?['salt'], 'other');
    });

    test('refuses other files', () {
      for (final bytes in [
        utf8.encode('hello'),
        <int>[0xff, 0xfe, 0],
        utf8.encode('{"notes": []}'),
        file({'x': 1}),
      ]) {
        expect(ExportController(db).import(bytes), throwsA(isA<ImportException>()));
      }
    });
  });

  group('with the software', () {
    if (!hasDesktop) return;

    test('its export opens here', () async {
      final folder = await Directory.systemTemp.createTemp('taskpulse-export-');
      final path = (await desktopExport('make', folder.path))['path'] as String;
      final bytes = await File(path).readAsBytes();
      final result = await ExportController(db).import(bytes);
      expect(result.vaultSkipped, isFalse);
      expect(result.added, {
        'day of tasks': 1,
        'note': 1,
        'reminder': 1,
        'expense': 1,
        'account': 1,
        'habit': 1,
        'goal': 1,
        'saved password': 1,
      });
      final theirs = jsonDecode(utf8.decode(bytes)) as Json, ours = jsonDecode(ExportController(db).export()) as Json;
      expect(ours.keys, theirs.keys);
      _expectSame(ours, theirs);
      final salt = base64.decode('${db.vault.get('vault')!['salt']}');
      final key = await Fernet.fromMaster(master, salt);
      expect(key.decrypt('${db.passwords.all().single['password']}'), 's3cret ₹');
      expect((await ExportController(db).import(bytes)).added, isEmpty);
    });

    test('our export opens there', () async {
      await db.tasks.saveDay('2026-12-20', [
        {'id': 'a', 'text': 'Gym', 'completed': true},
      ]);
      await db.notes.save({'id': 'n', 'title': 'बैंक', 'content': '<p>₹</p>'});
      await db.spends.save({'id': 's', 'name': 'Tea', 'amount': 12.5, 'date': '2026-12-20'});
      await db.wallets.save({'id': 'बैंक खाता', 'balance': 100});
      await db.habits.save({'id': 'h', 'name': 'Read', 'history': []});
      await db.goals.save({'id': 'g', 'title': 'Run'});
      await db.transfers.save({'id': 't', 'amount': 5});
      await db.budget.store({'monthly_salary': 50000, 'salary_date': 5});
      await db.monthlyEmis.save({'id': 'e_2026-12', 'emi_id': 'e', 'month': '2026-12', 'status': 'paid'});
      await db.markMonthInitialized('2026-12');
      final key = await addVault(db);
      await db.passwords.save({'id': 'p', 'service': 'Mail', 'username': 'me', 'password': key.encrypt('ph0ne ₹')});

      final folder = await Directory.systemTemp.createTemp('taskpulse-export-');
      final path = '${folder.path}/${ExportController.fileName()}', text = ExportController(db).export();
      await File(path).writeAsString(text);
      final seen = await desktopExport('read', path);
      expect((seen['counts'] as Map)['passwords'], 1);
      expect(seen['again'], 0);
      expect(seen['secrets'], {'Mail': 'ph0ne ₹'});
      _expectSame(seen['records'] as Json, jsonDecode(text) as Json);
    });
  });
}

void _expectSame(Json copy, Json original) {
  Object? clean(Object? value) => switch (value) {
    Map() => {
      for (final e in value.entries)
        if (!{'user_id', 'updated_at', 'last_updated', 'removed'}.contains(e.key)) e.key: clean(e.value),
    },
    List() => [for (final v in value) clean(v)],
    _ => value,
  };
  for (final name in original.keys.where((k) => original[k] is List)) {
    expect(clean(copy[name]), clean(original[name]), reason: name);
  }
}
