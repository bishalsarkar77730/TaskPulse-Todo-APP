import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/controllers/money_insights.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/pages/money/common.dart';
import 'package:taskpulse/pages/money/emi_fields.dart';
import 'package:taskpulse/pages/money/loans_tab.dart';

import 'support.dart';

void main() {
  group('a card EMI before its first instalment:', () {
    late AppDatabase db;
    late FinanceController fin;
    late String tv;
    var now = DateTime(2026, 12, 18, 10);
    var ids = 0;

    Future<void> setUpLoans() async {
      now = DateTime(2026, 12, 18, 10);
      db = await signedInPhone();
      fin = FinanceController(db, clock: () => now, createId: () => 'id-${++ids}');
      await fin.saveWallet('SBI', 50000);
      await fin.saveWallet('HDFC', 0, kind: 'card', creditLimit: 100000, billDay: 5, dueDay: 25);
      await fin.saveLoan('Bike', 10000, 5, 1500, 'SBI');
      await fin.addCardEmi('2026-12-10', 'TV', 6000, 'HDFC', months: 3);
      tv = '${fin.loans().firstWhere(FinanceController.isCardEmi)['id']}';
    }

    test('only card EMIs wait for their start month', () {
      final card = {'id': 'a_emi', 'card_emi': true, 'start_month': '2027-01', 'monthly_pay': 500};
      expect(FinanceController.emiStarted(card, '2026-12'), isFalse);
      expect(FinanceController.emiStarted(card, '2027-01'), isTrue);
      expect(FinanceController.emiStarted(card, '2027-02'), isTrue);
      expect(FinanceController.emiStarted({...card, 'start_month': ''}, '2026-12'), isTrue);
      expect(FinanceController.emiStarted({'id': 'bike', 'start_month': '2027-06'}, '2026-12'), isTrue);
      expect(startsLabel('2027-01'), 'Starts Jan 2027');
      expect(startsLabel('junk'), 'Starts junk');
    });

    test('the plan leaves it out until it starts, and keeps it through the last instalment', () async {
      await setUpLoans();
      await db.borrowing.save({
        'id': 'odd',
        'where': 'Odd',
        'amount_rem': 900.0,
        'month_rem': 3,
        'monthly_pay': 300.0,
        'source': 'SBI',
        'start_month': '2027-06',
      });
      expect(db.borrowing.get(tv)!['start_month'], '2027-01');
      expect(fin.plan('2026-11')['emis'], 1800);
      expect(fin.plan('2026-12')['emis'], 1800);
      expect(fin.plan('2027-01')['emis'], 3800);
      expect(fin.plan('2027-03')['emis'], 3800);

      now = DateTime(2027, 2, 5, 10);
      expect(await fin.chargeCardEmis(), 2);
      expect(db.borrowing.get(tv)!['month_rem'], 1);
      expect(fin.plan('2027-03')['emis'], 3800);

      now = DateTime(2027, 3, 5, 10);
      expect(await fin.chargeCardEmis(), 1);
      expect(FinanceController.loanPaidOff(db.borrowing.get(tv)!), isTrue);
      expect(fin.plan('2027-03')['emis'], 1800);
    });

    test('the calendar shows its instalments from the start month only', () async {
      await setUpLoans();
      final events = fin.moneyEvents(DateTime(2026, 12, 1), DateTime(2027, 6, 30));
      List<String> daysOf(String title) => [
        for (final MapEntry(key: day, value: list) in events.entries)
          if (list.any((e) => e.title == title)) day,
      ]..sort();
      expect(daysOf('TV (EMI)'), ['2027-01-01', '2027-02-01', '2027-03-01']);
      expect(daysOf('Bike'), ['2026-12-01', '2027-01-01', '2027-02-01', '2027-03-01', '2027-04-01']);
    });

    Future<void> pumpLoans(WidgetTester tester, String month) async {
      tester.view
        ..physicalSize = const Size(412, 915)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: LoansTab(fin, month, key: ValueKey(month))),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder rowOf(String title) => find.ancestor(of: find.text(title), matching: find.byType(MoneyRow));

    testWidgets('the list says when it starts and offers no status to change', (tester) async {
      await tester.runAsync(setUpLoans);
      await pumpLoans(tester, '2026-12');
      expect(find.text('Starts Jan 2027'), findsOneWidget);
      expect(find.descendant(of: rowOf('TV (EMI)'), matching: find.byType(StatusMenu)), findsNothing);
      expect(find.descendant(of: rowOf('Bike'), matching: find.byType(StatusMenu)), findsOneWidget);
      expect(find.text('₹1,500 a month'), findsOneWidget);

      await pumpLoans(tester, '2027-01');
      expect(find.textContaining('Starts'), findsNothing);
      expect(find.descendant(of: rowOf('TV (EMI)'), matching: find.byType(StatusMenu)), findsOneWidget);
      expect(find.text('₹3,500 a month'), findsOneWidget);
    });
  });
}
