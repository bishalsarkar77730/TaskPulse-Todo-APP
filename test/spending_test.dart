import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/pages/money/note_spending_page.dart';
import 'package:taskpulse/services/app_services.dart';
import 'package:taskpulse/services/home_widgets.dart';
import 'package:taskpulse/services/notifications.dart';
import 'package:taskpulse/services/spending.dart';
import 'package:taskpulse/services/work_mode.dart';

import 'app_test.dart' show QuietNotifications;
import 'home_widgets_test.dart' show FakeWidgets, FakeWork;
import 'support.dart';

class FakeSpending implements SpendingPlatform {
  @override
  bool available = true;
  bool on = false;
  Set<String> apps = {};
  final forms = <Json?>[];
  var waiting = <Json>[];
  final limits = <String, String>{};
  bool forgetful = false;
  bool endsNow = false;

  @override
  Future<Json?> state() async => {
    'on': on,
    'apps': [...apps],
  };
  @override
  Future<void> set({required bool on, required Set<String> apps}) async {
    this.on = on;
    this.apps = apps;
  }

  @override
  Future<bool> save(Json? form) async {
    forms.add(form);
    return true;
  }

  @override
  Future<List<Json>> ops() async => [for (final o in waiting) jsonDecode(jsonEncode(o)) as Json];
  @override
  Future<void> taken(List<Json> ops) async {
    if (endsNow) {
      endsNow = false;
      throw StateError('the app ended');
    }
    if (!forgetful) waiting = [...waiting.where((w) => !ops.any((o) => sameJson(o, w)))];
  }

  @override
  Future<void> limit(String id, String text) async => limits[id] = text;

  var edits = <Json>[];
  @override
  Future<List<Json>> noteEdits() async => [...edits];
  @override
  Future<void> notesTaken(List<Json> taken) async =>
      edits = [...edits.where((e) => !taken.any((t) => t['id'] == e['id']))];
}

class AskedNotifications extends QuietNotifications {
  AskedNotifications(super.db);
  var asked = 0;
  @override
  Future<void> askOnce() async => asked++;
}

class PaymentPhone extends FakeWork {
  bool usage = false, overlay = false;
  final opened = <Object?>[];

  @override
  Future<Json> state() async => {...await super.state(), 'usage': usage, 'overlay': overlay, 'version': 36};
  @override
  Future<Object?> invoke(String method, [Json arguments = const {}]) async {
    if (method == 'open') opened.add(arguments['screen']);
    if (method != 'apps') return null;
    return [
      for (final (id, name) in [
        ('com.phonepe.app', 'PhonePe'),
        ('com.google.android.apps.nbu.paisa.user', 'Google Pay'),
        ('in.amazon.mShop.android.shopping', 'Amazon'),
        ('com.whatsapp', 'WhatsApp'),
      ])
        {'id': id, 'name': name},
    ];
  }
}

Json noted(
  String id, {
  double amount = 250,
  String category = 'Food',
  String account = 'SBI',
  String note = '',
  String user = 'user-1',
  DateTime? at,
}) => {
  'id': id,
  'user': user,
  'at': (at ?? DateTime.now()).millisecondsSinceEpoch,
  'amount': amount,
  'category': category,
  'account': account,
  'note': note,
  'kind': 'expense',
  'item': '',
};

Json notedAs(String kind, String id, String item, double amount, String name, {DateTime? at}) => {
  ...noted(id, amount: amount, category: '', note: name, at: at),
  'kind': kind,
  'item': item,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('what was noted', () {
    late AppDatabase db;
    late FakeSpending phone;
    late NoteSpending spending;
    late FinanceController fin;
    double balance() => fin.balanceOf('SBI');

    setUp(() async {
      db = await signedInPhone();
      fin = FinanceController(db);
      await fin.saveWallet('SBI', 1000);
      phone = FakeSpending();
      spending = NoteSpending(db, platform: phone);
    });

    test('becomes an ordinary expense', () async {
      phone.waiting = [noted('a', note: ' Lunch '), noted('b', amount: 40, category: 'Travel')];
      expect(await spending.applyNoted(), 2);
      expect(
        db.spends.get('a'),
        allOf(containsPair('where', 'Lunch'), containsPair('date', today()), containsPair('source', 'SBI')),
      );
      expect(db.spends.get('b'), containsPair('where', 'Travel'));
      expect(balance(), 710);
      expect(phone.waiting, isEmpty);
      expect((fin.lastAccount, fin.lastCategory), ('SBI', 'Travel'));
    });

    test('a card payment chosen as EMI starts the EMI', () async {
      await fin.saveWallet('HDFC', -1000, kind: 'card', creditLimit: 90000, billDay: 5);
      phone.waiting = [
        {
          ...noted('e', amount: 24000, account: 'HDFC', note: 'Phone'),
          'emi_months': 12,
          'emi_rate': 13,
          'emi_fee': 199,
        },
        {...noted('f', amount: 300, account: 'HDFC', note: 'Pizza'), 'emi_months': 0},
      ];
      expect(await spending.applyNoted(), 2);
      expect(db.spends.get('e'), allOf(containsPair('no_debit', true), containsPair('emi_id', 'e_emi')));
      expect(db.borrowing.get('e_emi'), allOf(containsPair('monthly_pay', 2143.61), containsPair('tenure', 12)));
      expect(db.spends.get('f')?.containsKey('emi_id'), isFalse);
      expect(fin.balanceOf('HDFC'), -1499);
      expect(balance(), 1000);
    });

    test('counts once, even if the app ended before the phone forgot it', () async {
      phone
        ..forgetful = true
        ..waiting = [noted('a')];
      expect(await spending.applyNoted(), 1);
      expect(await NoteSpending(db, platform: phone).applyNoted(), 0);
      expect(balance(), 750);

      await fin.deleteSpend('a');
      expect(await NoteSpending(db, platform: phone).applyNoted(), 0);
      expect((db.spends.get('a'), balance()), (null, 1000));
    });

    test('from two places at once counts once', () async {
      phone.waiting = [noted('a')];
      expect(await Future.wait([spending.applyNoted(), spending.applyNoted(synced: true)]), [1, 0]);
    });

    test('waits for its user, unless that account is gone', () async {
      final accounts = Json.from(db.setting('accounts') as Map);
      await db.store.setSetting('accounts', {
        ...accounts,
        'user-2': {'user_id': 'user-2'},
      });
      phone.waiting = [noted('a', user: 'user-2'), noted('b', user: 'nobody')];
      expect(await spending.applyNoted(), 0);
      expect([for (final o in phone.waiting) o['id']], ['a']);
      expect(db.spends.all(), isEmpty);
    });

    test('says so when a category goes over its limit', () async {
      await fin.setCategoryLimits({'Food': 300});
      phone.waiting = [noted('a'), noted('b', amount: 100)];
      await spending.applyNoted();
      expect(phone.limits, {'b': 'Food is over its monthly limit: ₹350 of ₹300.'});
    });

    group('for something planned', () {
      final month = monthKey(DateTime.now());
      late String rent, fund, car;

      setUp(() async {
        await fin.saveWallet('SBI', 50000);
        rent = '${(await fin.saveBill(month, 'Rent', 12000, 'SBI'))['id']}';
        fund = '${(await fin.saveSaving(month, 'Fund', 5000, 'SBI'))!['id']}';
        car = '${(await fin.saveLoan('Car', 85000, 10, 8500, 'SBI'))!['id']}';
      });

      test('a bill is paid as on the Money page, with one expense', () async {
        phone
          ..forgetful = true
          ..waiting = [notedAs('bill', 'a', rent, 12000, 'Rent')];
        expect(await spending.applyNoted(), 1);
        expect(await NoteSpending(db, platform: phone).applyNoted(), 0);
        expect(FinanceController.statusIn(fin.billStatusesIn(month), rent), paid);
        expect(
          db.spends.all().single,
          allOf(
            containsPair('id', 'a'),
            containsPair('where', 'BILL: Rent'),
            containsPair('category', 'Fixed'),
            containsPair('date', today()),
          ),
        );
        expect(balance(), 38000);
        expect(fin.paymentOf('a')?.name, 'Rent');

        await fin.setBillStatus(rent, month, pending);
        expect(await NoteSpending(db, platform: phone).applyNoted(), 0);
        expect((db.spends.all().length, balance()), (0, 50000));
      });

      test('another amount is noted, the plan stays', () async {
        phone.waiting = [notedAs('bill', 'a', rent, 12500, 'Rent'), notedAs('saving', 'b', fund, 4000, 'Fund')];
        await spending.applyNoted();
        expect([for (final s in fin.spends()) s['amount']], unorderedEquals([12500, 4000]));
        expect(balance(), 33500);
        expect((fin.bills().single['amount'], fin.savings().single['amount']), (12000, 5000));
        expect(FinanceController.statusIn(fin.savingStatusesIn(month), fund), paid);
      });

      test('an EMI counts the loan down once', () async {
        phone
          ..forgetful = true
          ..waiting = [notedAs('emi', 'a', car, 8500, 'Car')];
        expect(await spending.applyNoted(), 1);
        expect(await NoteSpending(db, platform: phone).applyNoted(), 0);
        expect(fin.loans().single, allOf(containsPair('amount_rem', 76500), containsPair('month_rem', 9)));
        expect((balance(), db.spends.all().length), (41500, 0));
      });

      test('two EMIs count once each, even if the app ends in between', () async {
        final bike = '${(await fin.saveLoan('Bike', 20000, 10, 2000, 'SBI'))!['id']}';
        phone
          ..endsNow = true
          ..waiting = [notedAs('emi', 'a', car, 8500, 'Car'), notedAs('emi', 'b', bike, 2000, 'Bike')];
        await expectLater(spending.applyNoted(), throwsStateError);
        await NoteSpending(db, platform: phone).applyNoted();
        expect({for (final l in fin.loans()) l['where']: l['month_rem']}, {'Car': 9, 'Bike': 9});
        expect((balance(), db.spends.all().length, phone.waiting.length), (39500, 0, 0));
      });

      test('paid elsewhere or deleted meanwhile, it becomes an expense with that name', () async {
        await fin.setBillStatus(rent, month, paid);
        await fin.setEmiStatus(car, month, paid);
        await fin.deleteSaving(fund);
        expect(balance(), 29500);
        phone.waiting = [
          notedAs('bill', 'a', rent, 100, 'Rent'),
          notedAs('emi', 'b', car, 200, 'Car'),
          notedAs('saving', 'c', fund, 300, 'Fund'),
        ];
        expect(await spending.applyNoted(), 3);
        for (final (id, name) in [('a', 'Rent'), ('b', 'Car'), ('c', 'Fund')]) {
          expect(db.spends.get(id), allOf(containsPair('where', name), containsPair('category', 'General')));
        }
        expect(balance(), 28900);
        expect(fin.loans().single['month_rem'], 9);
      });

      test('counts for the month it was paid in', () async {
        final at = DateTime.now().subtract(const Duration(days: 32)), then = monthKey(at);
        phone.waiting = [notedAs('bill', 'a', rent, 12000, 'Rent', at: at)];
        await spending.applyNoted();
        expect(FinanceController.statusIn(fin.billStatusesIn(then), rent), paid);
        expect(FinanceController.statusIn(fin.billStatusesIn(month), rent), pending);
        expect(db.spends.get('a')!['date'], dateKey(at));
      });

      test('money lent is a record, as on the Money page', () async {
        phone
          ..forgetful = true
          ..waiting = [notedAs('lent', 'a', '', 700, 'Ravi')];
        expect(await spending.applyNoted(), 1);
        expect(await spending.applyNoted(), 0);
        expect(
          fin.given().single,
          allOf(containsPair('person', 'Ravi'), containsPair('amount', 700), containsPair('status', pending)),
        );
        expect((balance(), db.spends.all().length), (50000, 0));
      });

      test('the form knows what is open and what is paid', () async {
        phone
          ..on = true
          ..apps = {'com.phonepe.app'};
        await fin.saveBill(month, 'Insurance', 900, 'SBI', tenure: 'Cyclic', cycle: 365, lastPaid: today());
        await fin.saveBill(month, 'Water', 200, 'SBI');
        await fin.saveLoan('Old', 0, 0, 100, 'SBI');
        await fin.setBillStatus(rent, month, paid);
        addTearDown(spending.dispose);
        await spending.start(visible: false);
        await spending.push();
        List<Json> items() => [for (final i in phone.forms.last!['items'] as List) i as Json];
        expect(
          [for (final i in items()) (i['kind'], i['name'], i['amount'], (i['paid'] as List).length)],
          unorderedEquals([
            ('bill', 'Rent', 12000, 1),
            ('bill', 'Water', 200, 0),
            ('bill', 'Insurance', 900, 0),
            ('emi', 'Car', 8500, 0),
            ('saving', 'Fund', 5000, 0),
          ]),
        );
        expect(items()[2]['name'], 'Insurance');
        await fin.setEmiStatus(car, month, paid);
        await spending.push();
        expect(items().firstWhere((i) => i['kind'] == 'emi')['paid'], [month]);
      });

      test('a card EMI that has not started is not offered and cannot be paid early', () async {
        await fin.saveWallet('HDFC', 0, kind: 'card', billDay: 5);
        await db.borrowing.save({
          'id': 'tv_emi',
          'where': 'TV (EMI)',
          'amount_rem': 6000.0,
          'month_rem': 3,
          'monthly_pay': 2000.0,
          'source': 'HDFC',
          'card_emi': true,
          'tenure': 3,
          'start_month': shiftMonth(month, 1),
        });
        phone
          ..on = true
          ..apps = {'com.phonepe.app'};
        addTearDown(spending.dispose);
        await spending.start(visible: false);
        await spending.push();
        final names = [for (final i in phone.forms.last!['items'] as List) (i as Json)['name']];
        expect(names, containsAll(['Car', 'Rent']));
        expect(names, isNot(contains('TV (EMI)')));
        phone.waiting = [notedAs('emi', 'a', 'tv_emi', 2000, 'TV (EMI)')];
        expect(await spending.applyNoted(), 1);
        expect(fin.emiStatusesIn(month)['tv_emi'], isNull);
        expect(db.borrowing.get('tv_emi')!['month_rem'], 3);
        expect(db.spends.get('a'), containsPair('where', 'TV (EMI)'));
      });
    });

    test('syncs first in the background, so a balance from the computer counts', () async {
      final server = MemoryRemote(), db = await signedInPhone(openRemote: server.open), fin = FinanceController(db);
      await fin.saveWallet('SBI', 1000);
      db.sync.configure('mongodb://mine');
      await db.sync.syncNow();
      await server.upsertAll('wallets', [
        (
          where: {'id': 'SBI', 'user_id': db.uid},
          set: {'balance': 5000.0, 'updated_at': DateTime.now().add(const Duration(milliseconds: 5)).toIso8601String()},
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final services = AppServices(
        db,
        notifications: QuietNotifications(db),
        workMode: WorkMode(db, platform: FakeWork()),
        widgets: HomeWidgets(db, platform: FakeWidgets()),
        spending: NoteSpending(db, platform: phone),
      );
      addTearDown(() {
        services.dispose();
        db.sync.dispose();
      });
      await services.start(visible: false);
      phone.waiting = [noted('a')];
      expect(await services.runInBackground(refresh: true), isFalse);
      expect(fin.balanceOf('SBI'), 4750);
      expect(server.collections['spends']!.single['amount'], 250);
      expect(server.collections['wallets']!.single['balance'], 4750);
    });
  });

  test('off, the phone gets nothing for the form, but what was noted is kept', () async {
    final db = await signedInPhone(), phone = FakeSpending()..apps = {'com.phonepe.app'};
    final spending = NoteSpending(db, platform: phone);
    addTearDown(spending.dispose);
    await spending.start(visible: false);
    await spending.push();
    expect(phone.forms.last, isNull);
    await spending.turnOn(const []);
    expect((phone.on, phone.forms.last?['user']), (true, 'user-1'));
    phone.waiting = [noted('a')];
    await spending.turnOff();
    expect((phone.on, phone.forms.last), (false, null));
    expect(await spending.applyNoted(), 1);
    expect(db.spends.get('a'), isNotNull);
  });

  test('the form knows accounts and what was used last, but no balances', () async {
    final db = await signedInPhone(), fin = FinanceController(db), phone = FakeSpending()..on = true;
    final spending = NoteSpending(db, platform: phone);
    addTearDown(spending.dispose);
    await spending.start(visible: true);
    await spending.push();
    expect(phone.forms.last, containsPair('accounts', [noAccount]));
    await fin.saveWallet('SBI', 98765);
    await fin.saveWallet('Cash', 43210);
    await fin.addSpend(today(), 'Lunch', 10, 'Cash', category: 'Food');
    await spending.push();
    await spending.push();
    final form = phone.forms.last!;
    expect(
      form,
      allOf(
        containsPair('user', 'user-1'),
        containsPair('symbol', '₹'),
        containsPair('account', 'Cash'),
        containsPair('category', 'Food'),
      ),
    );
    expect(form['accounts'], unorderedEquals(['SBI', 'Cash']));
    expect(form['cards'], isEmpty);
    await fin.saveWallet('HDFC', 0, kind: 'card');
    await spending.push();
    expect(phone.forms.last!['cards'], ['HDFC']);
    expect('$form', isNot(anyOf(contains('98755'), contains('98765'), contains('43200'))));
    expect(phone.forms, hasLength(3));
    await db.auth.signOut();
    await spending.push();
    expect(phone.forms.last, isNull);
    expect(await spending.applyNoted(), 0);
  });

  group('the settings', () {
    Future<(FakeSpending, PaymentPhone, AskedNotifications, NoteSpending, WorkMode)> open(
      WidgetTester tester,
      Size size,
      double scale,
    ) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final db = (await tester.runAsync(signedInPhone))!;
      final phone = FakeSpending(), android = PaymentPhone()..access = false;
      final spending = NoteSpending(db, platform: phone), work = WorkMode(db, platform: android);
      final notifications = AskedNotifications(db);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: db),
            ChangeNotifierProvider.value(value: spending),
            ChangeNotifierProvider.value(value: work),
            Provider<NotificationService>.value(value: notifications),
          ],
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            home: const Scaffold(body: NoteSpendingRow()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(NoteSpendingRow));
      await tester.pumpAndSettle();
      return (phone, android, notifications, spending, work);
    }

    for (final (size, scale) in const [(Size(412, 1400), 1.0), (Size(320, 3600), 2.0)]) {
      testWidgets('$size x$scale: on with the payment apps, then asks for what Android needs', (tester) async {
        final (phone, android, notifications, spending, work) = await open(tester, size, scale);
        expect(find.text('Allow usage access'), findsNothing);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(phone.on, isTrue);
        expect(phone.apps, {'com.phonepe.app', 'com.google.android.apps.nbu.paisa.user'});
        expect(find.text('Google Pay, PhonePe'), findsOneWidget);
        expect(phone.forms.last, isNotNull);
        expect(notifications.asked, 1);
        expect(spending.needsAttention(work), isTrue);
        for (final title in ['Allow usage access', 'Allow display over other apps', 'Allow notification access']) {
          await tester.ensureVisible(find.text(title));
          await tester.tap(find.text(title));
          await tester.pumpAndSettle();
        }
        expect(android.opened, ['usage', 'overlay', 'access']);
        android
          ..usage = true
          ..overlay = true
          ..access = true;
        await work.refresh();
        await tester.pumpAndSettle();
        expect(find.textContaining('Allow '), findsNothing);
        expect(spending.needsAttention(work), isFalse);

        await spending.setApps({'com.phonepe.app'});
        await tester.ensureVisible(find.byType(Switch));
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect((phone.on, phone.forms.last), (false, null));
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(phone.apps, {'com.phonepe.app'});
        await tester.pumpWidget(const SizedBox());
        work.dispose();
      });
    }
  });
}
