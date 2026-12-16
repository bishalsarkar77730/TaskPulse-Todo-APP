import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/models/database.dart';

import 'support.dart';

const december = '2026-12';

void main() {
  group('on the phone only:', () {
    late AppDatabase db;
    late FinanceController fin;
    setUp(() async {
      db = await signedInPhone();
      fin = FinanceController(db, clock: () => DateTime(2026, 12, 16));
      await fin.saveWallet('SBI', 10000);
      await fin.saveWallet('ICICI', 5000);
    });

    (double, double) balances() => (fin.balanceOf('SBI'), fin.balanceOf('ICICI'));
    String billStatus(Object? id) => FinanceController.statusIn(fin.billStatusesIn(december), id);

    test('deleting the expense of a bill sets it pending, and restoring pays it again', () async {
      final bill = await fin.saveBill(december, 'Rent', 4000, 'SBI');
      await fin.setBillStatus(bill['id'], december, paid);
      final spend = fin.spends(month: december).single;
      expect(fin.paymentOf(spend['id'])!.name, 'Rent');
      await fin.deleteSpend(spend['id']);
      expect(fin.billStatusesIn(december)[bill['id']], containsPair('status', pending));
      expect(fin.balanceOf('SBI'), 10000);
      await fin.setBillStatus(bill['id'], december, pending);
      expect(fin.balanceOf('SBI'), 10000);

      expect(await fin.restoreSpend(db.trash.all().single['id']), true);
      expect(fin.balanceOf('SBI'), 6000);
      expect(billStatus(bill['id']), paid);
      expect(fin.paymentOf(spend['id'])!.name, 'Rent');
      expect(db.trash.all(), isEmpty);
      await fin.setBillStatus(bill['id'], december, pending);
      expect(fin.balanceOf('SBI'), 10000);
      expect(fin.spends(month: december), isEmpty);
    });

    test('restoring an expense debits once, and extras never', () async {
      final lunch = (await fin.addSpend('2026-12-10', 'Lunch', 300, 'SBI', category: 'Food'))!;
      await fin.deleteSpend(lunch['id']);
      final String item = db.trash.all().single['id'];
      expect(await fin.restoreSpend(item), true);
      expect(await fin.restoreSpend(item), false);
      expect(fin.balanceOf('SBI'), 9700);
      final toy = (await fin.addExtra('Toy', 50, 'SBI'))!;
      await fin.deleteSpend(toy['id']);
      expect(await fin.restoreSpend(db.trash.all().single['id']), true);
      expect(fin.balanceOf('SBI'), 9700);
      expect(fin.spends(), hasLength(2));
    });

    test('unpaying returns what was really paid', () async {
      final bill = await fin.saveBill(december, 'Power', 1000, 'SBI');
      await fin.setBillStatus(bill['id'], december, paid);
      final spend = fin.spends(month: december).single;
      await fin.updateSpend(spend['id'], spend['where'], 1250, 'ICICI', 'Fixed');
      await fin.saveBill(december, 'Power', 2000, 'SBI', id: bill['id']);
      expect(balances(), (10000, 3750));
      await fin.setBillStatus(bill['id'], december, pending);
      expect(balances(), (10000, 5000));

      final loan = (await fin.saveLoan('Car', 50000, 10, 5000, 'SBI'))!;
      await fin.setEmiStatus(loan['id'], december, paid);
      expect(balances(), (5000, 5000));
      await fin.saveLoan('Car', 45000, 9, 7000, 'ICICI', id: loan['id']);
      await fin.setEmiStatus(loan['id'], december, pending);
      expect(balances(), (10000, 5000));
    });

    test('a bill whose expense is gone is not refunded twice', () async {
      final bill = await fin.saveBill(december, 'Rent', 4000, 'SBI');
      await fin.setBillStatus(bill['id'], december, paid);
      await fin.saveWallet('SBI', 10000);
      await db.spends.delete(fin.spends(month: december).single['id']);
      await fin.setBillStatus(bill['id'], december, pending);
      expect(billStatus(bill['id']), pending);
      expect(fin.balanceOf('SBI'), 10000);
    });

    test('renaming an account never overwrites another, and keeps its plans', () async {
      expect(await fin.saveWallet('ICICI', 1, original: 'SBI'), null);
      expect(balances(), (10000, 5000));
      final bill = await fin.saveBill(december, 'Rent', 4000, 'SBI');
      final loan = (await fin.saveLoan('Car', 50000, 10, 1000, 'SBI'))!;
      await fin.setBillStatus(bill['id'], december, paid);
      await fin.setEmiStatus(loan['id'], december, paid);
      expect(await fin.addTransfer(december, 'SBI', 'ICICI', 100), null);
      await fin.saveWallet('Salary', 4900, original: 'SBI');
      expect(fin.walletNames(), unorderedEquals(['Salary', 'ICICI']));
      expect(fin.spends(month: december).single['source'], 'Salary');
      expect(fin.transfers().single['from_acc'], 'Salary');
      await fin.setBillStatus(bill['id'], december, pending);
      await fin.setEmiStatus(loan['id'], december, pending);
      await fin.deleteTransfer(fin.transfers().single['id']);
      expect(fin.balanceOf('Salary'), 10000);
    });

    test('opening a month never hides what another device paid', () async {
      final bill = await fin.saveBill(december, 'Rent', 4000, 'SBI');
      final saving = (await fin.saveSaving(december, 'RD', 100, 'SBI'))!;
      await fin.ensureMonth('2027-01');
      expect(db.monthlyBills.all(), isEmpty);
      expect(db.monthlySavings.all(), isEmpty);
      await fin.saveSaving(december, 'RD', 200, 'SBI', id: saving['id']);
      expect(db.monthlySavings.all(), isEmpty);
      expect(fin.billStatusesIn(december)[bill['id']], null);
    });

    test('deleting a loan gives back what was paid and leaves nothing behind', () async {
      final loan = (await fin.saveLoan('Car', 50000, 10, 5000, 'SBI'))!;
      await fin.setEmiStatus(loan['id'], december, paid);
      expect(fin.loans().single, allOf(containsPair('amount_rem', 45000), containsPair('month_rem', 9)));
      await fin.deleteLoan(loan['id']);
      expect(fin.balanceOf('SBI'), 10000);
      expect([...fin.loans(), ...db.monthlyEmis.all(), ...db.trash.all()], isEmpty);
    });
  });
}
