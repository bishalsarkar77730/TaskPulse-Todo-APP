import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/account_digits.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/sync.dart';
import 'package:taskpulse/pages/money/sms_debits.dart';
import 'package:taskpulse/services/sms_spending.dart';

import 'support.dart';

class FakeSms implements SmsPlatform {
  @override
  bool available = true;
  bool permitted = false, grants = true;
  int asked = 0;
  int? since;
  List<Json> inbox = [];

  @override
  Future<bool> allowed() async => permitted;
  @override
  Future<bool> ask() async {
    asked++;
    return permitted = grants;
  }

  @override
  Future<List<Json>> read(int since) async {
    this.since = since;
    return inbox;
  }
}

final _now = DateTime(2026, 12, 16, 10);

Future<void> settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Json _sms(String id, String body, {String address = 'VM-HDFCBK', DateTime? at}) => {
  'id': id,
  'address': address,
  'body': body,
  'date': (at ?? DateTime(2026, 12, 15, 20)).millisecondsSinceEpoch,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('account digits', () {
    test('match by the last digits, only when one account fits', () {
      final digits = {'HDFC card': '1234', 'SBI': '9234', 'Old': '9999'};
      expect(accountForDigits(digits, '1234', ['HDFC card', 'SBI']), 'HDFC card');
      expect(accountForDigits(digits, '234', ['HDFC card', 'SBI']), isNull);
      expect(accountForDigits(digits, '234', ['SBI']), 'SBI');
      expect(accountForDigits(digits, '9999', ['SBI']), isNull);
      expect(accountForDigits(digits, null, ['SBI']), isNull);
      expect(accountForDigits(digits, '4', ['HDFC card']), isNull);
    });

    test('read a map or its JSON and drop blanks', () {
      expect(readAccountDigits({'A': '1234', 'B': '', 'C': null}), {'A': '1234'});
      expect(readAccountDigits('{"A":"0042"}'), {'A': '0042'});
      expect(readAccountDigits('nope'), isEmpty);
      expect(validDigits(''), isTrue);
      expect(validDigits('0042'), isTrue);
      expect(validDigits('123'), isFalse);
      expect(validDigits('12a4'), isFalse);
    });

    test('follow renames and deletes and sync', () async {
      final db = await signedInPhone(), digits = AccountDigits(db);
      expect(syncedSettings, contains(accountDigitsKey));
      await digits.set(null, 'HDFC', '1234');
      await digits.set(null, 'SBI', '5678');
      await digits.set('HDFC', 'HDFC card', '1234');
      expect(db.setting(accountDigitsKey), {'SBI': '5678', 'HDFC card': '1234'});
      await digits.set('SBI', 'SBI', '');
      await digits.forget('HDFC card');
      expect(digits.all, isEmpty);
    });
  });

  group('reading bank SMS', () {
    late AppDatabase db;
    late FakeSms phone;
    late SmsSpending sms;
    late FinanceController fin;

    setUp(() async {
      db = await signedInPhone();
      fin = FinanceController(db, clock: () => _now);
      await fin.saveWallet('HDFC card', 0, kind: 'card');
      await fin.saveWallet('SBI', 5000);
      await AccountDigits(db).set(null, 'HDFC card', '1234');
      phone = FakeSms()
        ..inbox = [
          _sms('1', 'Spent Rs.1,250.00 On HDFC Bank Card 1234 At SWIGGY On 2026-12-15:20:31:45.Not You? Call 18002586161'),
          _sms('2', 'Rs.5,000.00 credited to HDFC Bank A/c XX1234 on 15-12-26 by a/c linked to VPA rahul@okaxis'),
          _sms('3', '482913 is the OTP for txn of INR 99 at AMAZON on card 1234.'),
          _sms(
            '4',
            'Sent Rs.300.00 from Kotak Bank AC X7777 to uber@axis on 14-12-26.UPI Ref 1.',
            at: DateTime(2026, 12, 14, 9),
          ),
          _sms('5', 'Rs 500 debited from A/c XX1234 to VPA friend@ok', address: '+919876543210'),
        ];
      sms = SmsSpending(db, platform: phone, clock: () => _now);
    });

    tearDown(() => sms.dispose());

    test('is off until turned on, and asks only then', () async {
      await sms.start();
      expect(sms.on, isFalse);
      expect(sms.debits, isEmpty);
      expect((phone.asked, phone.since), (0, null));
      expect(await sms.turnOn(), isTrue);
      expect(phone.asked, 1);
      expect(db.setting(readSmsKey), isTrue);
      expect(syncedSettings, isNot(contains(readSmsKey)));
      expect(phone.since, _now.subtract(smsWindow).millisecondsSinceEpoch);
      expect([for (final d in sms.debits) d.id], ['1', '4']);
    });

    test('stays off when SMS access is refused', () async {
      phone.grants = false;
      expect(await sms.turnOn(), isFalse);
      expect(sms.on, isFalse);
      expect(sms.debits, isEmpty);
    });

    test('drafts the expense with account and category', () async {
      await sms.turnOn();
      final [swiggy, uber] = sms.debits;
      expect(sms.draftFor(fin, swiggy), {
        'amount': 1250.0,
        'where': 'SWIGGY',
        'date': '2026-12-15',
        'source': 'HDFC card',
        'category': 'Food',
      });
      expect(sms.draftFor(fin, uber), containsPair('source', ''));
      expect(sms.draftFor(fin, uber), containsPair('category', 'Travel'));
    });

    test('learns the category from earlier expenses at the same place', () async {
      await fin.addSpend('2026-12-01', 'Swiggy', 200, 'SBI', category: 'Groceries');
      expect(guessCategory(fin, 'SWIGGY'), 'Groceries');
      expect(guessCategory(fin, 'Somewhere new'), 'General');
      expect(guessCategory(fin, null), 'General');
    });

    test('remembers handled messages on this phone only', () async {
      await sms.turnOn();
      await sms.handled('1');
      expect([for (final d in sms.debits) d.id], ['4']);
      expect(syncedSettings, isNot(contains(handledSmsKey)));
      final again = SmsSpending(db, platform: phone, clock: () => _now);
      await again.refresh();
      expect([for (final d in again.debits) d.id], ['4']);
      again.dispose();
    });

    test('forgets handled messages after a while', () async {
      await db.setSetting(handledSmsKey, {'old': _now.subtract(const Duration(days: 60)).millisecondsSinceEpoch});
      await sms.handled('1');
      expect((db.setting(handledSmsKey) as Map).keys, ['1']);
    });

    test('notices an expense that may be added already', () async {
      await sms.turnOn();
      expect(sms.maybeAdded(fin, sms.debits.first), isFalse);
      await fin.addSpend('2026-12-15', 'Swiggy', 1250, 'HDFC card', category: 'Food');
      expect(sms.maybeAdded(fin, sms.debits.first), isTrue);
    });

    test('turning off clears the list', () async {
      await sms.turnOn();
      await sms.turnOff();
      expect(sms.on, isFalse);
      expect(sms.debits, isEmpty);
    });
  });

  testWidgets('From SMS adds an expense in one tap and dismisses another', (tester) async {
    final db = (await tester.runAsync(signedInPhone))!;
    final fin = FinanceController(db, clock: () => _now);
    final phone = FakeSms()
      ..inbox = [
        _sms('1', 'Spent Rs.1,250.00 On HDFC Bank Card 1234 At SWIGGY On 2026-12-15:20:31:45.'),
        _sms('2', 'Sent Rs.300.00 from Kotak Bank AC X7777 to uber@axis on 14-12-26.'),
      ];
    final sms = SmsSpending(db, platform: phone, clock: () => _now);
    await tester.runAsync(() async {
      await fin.saveWallet('HDFC card', 0, kind: 'card');
      await AccountDigits(db).set(null, 'HDFC card', '1234');
      await sms.turnOn();
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: db),
          ChangeNotifierProvider.value(value: sms),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: ListView(children: [SmsDebitsSection(fin), const ReadSmsRow()]),
          ),
        ),
      ),
    );
    expect(find.text('From SMS'), findsOneWidget);
    expect(find.text('SWIGGY'), findsOneWidget);
    expect(find.textContaining('HDFC card'), findsOneWidget);
    expect(find.textContaining('A/c 7777'), findsOneWidget);
    expect(find.text('Read bank SMS'), findsOneWidget);

    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();
    expect(find.text('Add expense'), findsWidgets);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Add expense'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add expense'));
    await settle(tester, () => fin.spends().isNotEmpty && sms.debits.length == 1);
    final spend = fin.spends().single;
    expect(
      spend,
      allOf(
        containsPair('amount', 1250.0),
        containsPair('where', 'SWIGGY'),
        containsPair('date', '2026-12-15'),
        containsPair('source', 'HDFC card'),
        containsPair('category', 'Food'),
      ),
    );
    expect(find.text('SWIGGY'), findsNothing);

    await tester.tap(find.text('Dismiss'));
    await settle(tester, () => sms.debits.isEmpty);
    expect(find.text('From SMS'), findsNothing);
    sms.dispose();
  });
}
