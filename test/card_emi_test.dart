import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/sync.dart';
import 'package:taskpulse/pages/money/emi_fields.dart';
import 'package:taskpulse/services/money_watch.dart';

import 'support.dart';

void main() {
  group('card EMIs:', () {
    late AppDatabase db;
    late FinanceController fin;
    var now = DateTime(2026, 12, 18, 10);
    var ids = 0;
    double balance(String name) => fin.balanceOf(name);
    String? statusOf(String id, String month) => fin.emiStatusesIn(month)[id]?['status'] as String?;

    setUp(() async {
      now = DateTime(2026, 12, 18, 10);
      db = await signedInPhone();
      fin = FinanceController(db, clock: () => now, createId: () => 'id-${++ids}');
      await fin.saveWallet('SBI', 50000);
      await fin.saveWallet('HDFC', -12000, kind: 'card', creditLimit: 100000, billDay: 5, dueDay: 25);
      await fin.saveWallet('Amex', 0, kind: 'card', creditLimit: 50000);
    });

    test('the EMI maths for ₹24,000 over 12 months', () {
      var plan = FinanceController.emiPlan(24000, 12, 0);
      expect((plan.monthly, plan.total, plan.interest), (2000.0, 24000.0, 0.0));
      plan = FinanceController.emiPlan(24000, 12, 13);
      expect((plan.monthly, plan.total), (2143.61, 25723.32));
      expect(plan.interest, closeTo(1723.32, 1e-9));
      expect(emiLine(24000, 12, 0), '₹2,000 × 12 months · total ₹24,000 (no interest)');
      expect(emiLine(24000, 12, 13), '₹2,143.61 × 12 months · total ₹25,723.32 (₹1,723.32 interest)');
    });

    test('the minimum due is 5% with a ₹200 floor, never more than owed', () {
      expect(FinanceController.minimumDue(0), 0);
      expect(FinanceController.minimumDue(-50), 0);
      expect(FinanceController.minimumDue(150), 150);
      expect(FinanceController.minimumDue(1000), 200);
      expect(FinanceController.minimumDue(12000), 600);
      expect(FinanceController.minimumDue(12001), 601);
    });

    test('the first instalment falls on the card\'s next bill on or after the purchase', () {
      expect(fin.emiStartMonth('HDFC', '2026-12-03'), '2026-12');
      expect(fin.emiStartMonth('HDFC', '2026-12-05'), '2026-12');
      expect(fin.emiStartMonth('HDFC', '2026-12-06'), '2027-01');
      expect(fin.emiStartMonth('Amex', '2026-12-01'), '2027-01');
      expect(fin.emiStartMonth('Amex', '2026-12-31'), '2027-01');
    });

    test('a purchase on EMI keeps the price off the card and only charges the fee', () async {
      expect(
        await fin.addCardEmi(
          '2026-12-10',
          'Phone',
          24000,
          'HDFC',
          category: 'Shopping',
          months: 12,
          rate: 13,
          fee: 199,
        ),
        isNull,
      );
      final spend = fin.spends().firstWhere((s) => s['where'] == 'Phone');
      final loan = db.borrowing.get('${spend['emi_id']}')!;
      expect(spend, allOf(containsPair('no_debit', true), containsPair('amount', 24000.0)));
      expect(
        loan,
        allOf([
          containsPair('where', 'Phone (EMI)'),
          containsPair('amount_rem', 25723.32),
          containsPair('month_rem', 12),
          containsPair('monthly_pay', 2143.61),
          containsPair('source', 'HDFC'),
          containsPair('card_emi', true),
          containsPair('principal', 24000.0),
          containsPair('rate', 13.0),
          containsPair('tenure', 12),
          containsPair('start_month', '2027-01'),
          containsPair('fee', 199.0),
          containsPair('spend_id', spend['id']),
        ]),
      );
      final fee = fin.spends().firstWhere((s) => s['where'] == 'Phone EMI processing fee');
      expect((fee['amount'], fee['source'], fee['category']), (199.0, 'HDFC', 'General'));
      expect(balance('HDFC'), -12199);
      expect(cardEmiDetails(loan), '₹2,143.61 a month · 0 of 12 paid · 13% a year');
      expect(fin.canConvertToEmi(spend), isFalse);
    });

    test('an EMI needs a card and sensible numbers', () async {
      expect(await fin.addCardEmi('2026-12-10', 'TV', 9000, 'SBI', months: 6), 'Choose a credit card.');
      expect(await fin.addCardEmi('2026-12-10', 'TV', 9000, 'HDFC', months: 61), 'Choose 1 to 60 months.');
      expect(await fin.addCardEmi('2026-12-10', 'TV', 9000, 'HDFC', months: 6, rate: 120), isNotNull);
      expect(await fin.addCardEmi('2026-12-10', 'TV', 9000, 'HDFC', months: 6, fee: -1), isNotNull);
      expect(fin.spends(), isEmpty);
      expect(balance('HDFC'), -12000);
    });

    test('converting a card expense refunds the card once and starts the EMI', () async {
      final spend = (await fin.addSpend('2026-12-03', 'Laptop', 60000, 'HDFC', category: 'Shopping'))!;
      expect(balance('HDFC'), -72000);
      expect(fin.canConvertToEmi(spend), isTrue);
      expect(await fin.convertToEmi('${spend['id']}', months: 6, fee: 500), isNull);
      expect(balance('HDFC'), -12500);
      final converted = db.spends.get('${spend['id']}')!, loan = db.borrowing.get('${converted['emi_id']}')!;
      expect(converted, allOf(containsPair('no_debit', true), containsPair('amount', 60000.0)));
      expect((loan['monthly_pay'], loan['amount_rem'], loan['start_month']), (10000.0, 60000.0, '2026-12'));
      expect(cardEmiDetails(loan), '₹10,000 a month · 0 of 6 paid · no-cost');
      expect(await fin.convertToEmi('${spend['id']}', months: 6), isNotNull);
      expect(balance('HDFC'), -12500);
      final bank = (await fin.addSpend('2026-12-03', 'Groceries', 900, 'SBI'))!;
      expect(fin.canConvertToEmi(bank), isFalse);
      expect(await fin.convertToEmi('${bank['id']}', months: 3), isNotNull);
    });

    test('instalments are charged on each bill day, catching up missed months', () async {
      await fin.addCardEmi('2026-09-10', 'Sofa', 6000, 'HDFC', months: 6);
      final loan = fin.loans().single, id = '${loan['id']}';
      expect(loan['start_month'], '2026-10');
      await fin.setEmiStatus(id, '2026-11', paid);
      expect(balance('HDFC'), -13000);

      expect(await fin.chargeCardEmis(), 2);
      expect((statusOf(id, '2026-10'), statusOf(id, '2026-12')), (paid, paid));
      expect(fin.emiStatusesIn('2026-10')[id], containsPair('auto', true));
      expect(fin.emiStatusesIn('2026-11')[id]?.containsKey('auto'), isFalse);
      expect(balance('HDFC'), -15000);
      expect(db.borrowing.get(id)!['month_rem'], 3);
      expect(cardEmiDetails(db.borrowing.get(id)!), '₹1,000 a month · 3 of 6 paid · no-cost');
      expect(await fin.chargeCardEmis(), 0);
      expect(fin.nextCardEmiMoment(), DateTime(2027, 1, 5));

      now = DateTime(2027, 1, 4, 23);
      expect(await fin.chargeCardEmis(), 0);
      now = DateTime(2027, 1, 5);
      expect(await fin.chargeCardEmis(), 1);

      now = DateTime(2027, 9, 1);
      expect(await fin.chargeCardEmis(), 2);
      expect(FinanceController.loanPaidOff(db.borrowing.get(id)!), isTrue);
      expect(balance('HDFC'), -18000);
      expect(await fin.chargeCardEmis(), 0);
      expect(fin.nextCardEmiMoment(), isNull);
    });

    test('a month marked not applicable is left alone, and a card without a bill day charges on the 1st', () async {
      await fin.addCardEmi('2026-10-20', 'Watch', 3000, 'Amex', months: 3);
      final id = '${fin.loans().single['id']}';
      expect(fin.loans().single['start_month'], '2026-11');
      await fin.setEmiStatus(id, '2026-11', emiStatuses.last);
      expect(await fin.chargeCardEmis(), 1);
      expect((statusOf(id, '2026-11'), statusOf(id, '2026-12')), (emiStatuses.last, paid));
      expect(fin.nextCardEmiMoment(), DateTime(2027, 1, 1));
    });

    test('deleting the EMI keeps the purchase', () async {
      await fin.addCardEmi('2026-12-01', 'Bike', 12000, 'HDFC', months: 12);
      await fin.chargeCardEmis();
      expect(balance('HDFC'), -13000);
      await fin.deleteLoan('${fin.loans().single['id']}');
      expect(fin.loans(), isEmpty);
      expect(fin.spends().single['where'], 'Bike');
      expect(balance('HDFC'), -12000);
    });
  });

  test('instalments are charged only once the first sync after launch has finished', () async {
    final server = MemoryRemote(), db = await signedInPhone(openRemote: server.open), fin = FinanceController(db);
    await fin.saveWallet('HDFC', 0, kind: 'card', billDay: 5);
    await fin.addCardEmi('2020-01-10', 'Fridge', 3000, 'HDFC', months: 3);
    db.sync.configure('mongodb://example.invalid/test');
    final watch = MoneyWatch(db, delay: const Duration(days: 1));
    addTearDown(watch.dispose);
    expect(db.sync.state, SyncState.connecting);
    await watch.record();
    expect(fin.balanceOf('HDFC'), 0);
    await db.sync.check();
    expect(db.sync.state, SyncState.synced);
    await watch.record();
    expect(fin.balanceOf('HDFC'), -3000);
    expect(FinanceController.loanPaidOff(fin.loans().single), isTrue);
  });
}
