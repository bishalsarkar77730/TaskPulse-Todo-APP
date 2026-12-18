import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/models/database.dart';

import 'support.dart';

const december = '2026-12';

void main() {
  group('credit cards:', () {
    late AppDatabase db;
    late FinanceController fin;
    var now = DateTime(2026, 12, 18, 10);
    var ids = 0;
    setUp(() async {
      now = DateTime(2026, 12, 18, 10);
      db = await signedInPhone();
      fin = FinanceController(db, clock: () => now, createId: () => 'id-${++ids}');
      await fin.saveWallet('SBI', 50000);
      await fin.saveWallet('Cash', 2000, kind: 'cash');
      await fin.saveWallet('HDFC', -12000, kind: 'card', creditLimit: 50000, billDay: 5, dueDay: 25);
    });

    test('a card keeps its limit and days, and save never drops them', () async {
      expect(
        db.wallets.get('HDFC'),
        allOf(containsPair('credit_limit', 50000.0), containsPair('bill_day', 5), containsPair('due_day', 25)),
      );
      await db.wallets.save({...db.wallets.get('HDFC')!, 'colour': 'blue'});
      await fin.saveWallet('HDFC', -9000, kind: 'card');
      await fin.addSpend('2026-12-10', 'Shoes', 1000, 'HDFC');
      await fin.saveWallet('HDFC Regalia', -10000, original: 'HDFC', kind: 'card');
      expect(
        db.wallets.get('HDFC Regalia'),
        allOf(
          containsPair('balance', -10000.0),
          containsPair('credit_limit', 50000.0),
          containsPair('bill_day', 5),
          containsPair('due_day', 25),
          containsPair('colour', 'blue'),
        ),
      );
      await fin.saveWallet('HDFC Regalia', -10000, kind: 'card', creditLimit: 0, billDay: 0, dueDay: 40);
      final card = db.wallets.get('HDFC Regalia')!;
      expect((card['credit_limit'], card['bill_day'], card['due_day']), (0.0, null, null));
    });

    test('limits and days are only kept on cards', () async {
      await fin.saveWallet('ICICI', 100, creditLimit: 5000, billDay: 3, dueDay: 20);
      expect(db.wallets.get('ICICI')!.keys, isNot(anyOf(contains('credit_limit'), contains('bill_day'))));
      expect(db.wallets.get('SBI')!.keys, isNot(contains('credit_limit')));
    });

    test('used, EMIs blocked, available and the usage state', () async {
      var usage = fin.cardUsage(db.wallets.get('HDFC')!);
      expect((usage.used, usage.limit, usage.blocked, usage.available, usage.state), (12000, 50000, 0, 38000, 'ok'));
      final phone = (await fin.saveLoan('Phone', 24000, 8, 3000, 'HDFC'))!;
      await fin.saveLoan('Old TV', 0, 0, 1000, 'HDFC');
      await fin.saveLoan('Car', 300000, 30, 10000, 'SBI');
      usage = fin.cardUsage(db.wallets.get('HDFC')!);
      expect((usage.blocked, usage.available, usage.emis.single['where']), (24000, 14000, 'Phone'));
      expect(usage.ratio, closeTo(.72, 1e-9));
      expect(fin.emiBlocked('HDFC'), 24000);

      await fin.setEmiStatus(phone['id'], december, paid);
      usage = fin.cardUsage(db.wallets.get('HDFC')!);
      expect((usage.used, usage.blocked, usage.available), (15000, 21000, 14000));

      await fin.addSpend('2026-12-12', 'Laptop', 5000, 'HDFC');
      expect(fin.cardUsage(db.wallets.get('HDFC')!).state, 'warning');
      await fin.addSpend('2026-12-12', 'Flight', 10000, 'HDFC');
      usage = fin.cardUsage(db.wallets.get('HDFC')!);
      expect((usage.state, usage.available), ('over', 0));
    });

    test('a card in credit uses nothing, and a card without a limit has no available amount', () async {
      await fin.saveWallet('Amex', 500, kind: 'card');
      final usage = fin.cardUsage(db.wallets.get('Amex')!);
      expect((usage.used, usage.limit, usage.available, usage.state), (0, 0, null, 'ok'));
      expect(fin.cards().map((c) => c['id']), unorderedEquals(['HDFC', 'Amex']));
    });

    test('totals count card debt, liquid money does not', () async {
      expect(fin.totalBalance(), 50000 + 2000 - 12000);
      expect(fin.liquidBalance(), 52000);
    });

    test('the next bill and due dates, clamped to short months', () {
      final card = db.wallets.get('HDFC')!;
      expect(fin.nextDue(card), (date: DateTime(2026, 12, 25), days: 7));
      expect(fin.nextBill(card), (date: DateTime(2027, 1, 5), days: 18));
      now = DateTime(2026, 12, 25, 23);
      expect(fin.nextDue(card)!.days, 0);
      expect(FinanceController.nextDate(31, DateTime(2027, 2, 10)), DateTime(2027, 2, 28));
      expect(FinanceController.nextDate(30, DateTime(2027, 1, 31)), DateTime(2027, 2, 28));
      expect(FinanceController.nextDate(31, DateTime(2028, 2, 29)), DateTime(2028, 2, 29));
      expect(FinanceController.nextDate(15, DateTime(2026, 12, 20)), DateTime(2027, 1, 15));
      expect(FinanceController.nextDate(null, now), null);
      expect(FinanceController.nextDate(0, now), null);
      expect(fin.nextBill(db.wallets.get('SBI')!), null);
    });

    test('paying the bill is a paid one-off transfer shown only in its month', () async {
      expect(fin.billPayer(), 'SBI');
      expect(await fin.payCardBill('HDFC', 'SBI', 0, december), isNotNull);
      expect(await fin.payCardBill('HDFC', 'HDFC', 100, december), isNotNull);
      expect(await fin.payCardBill('HDFC', 'SBI', 12000, december), null);
      expect((fin.balanceOf('SBI'), fin.balanceOf('HDFC')), (38000, 0));
      final transfer = fin.transfers().single;
      expect(transfer, {
        ...transfer,
        'from_acc': 'SBI',
        'to_acc': 'HDFC',
        'amount': 12000.0,
        'kind': 'card_payment',
        'once': true,
        'month': december,
        'date': '2026-12-18',
      });
      expect(FinanceController.statusIn(fin.transferStatusesIn(december), transfer['id']), paid);

      await fin.addTransfer(december, 'SBI', 'Cash', 1000);
      expect(fin.transfers(month: december), hasLength(2));
      expect(fin.transfers(month: '2027-01').single['kind'], 'withdraw');
      expect(fin.transfers(month: '2026-11').single['kind'], 'withdraw');
    });

    test('deleting a paid bill payment gives both accounts their money back', () async {
      await fin.payCardBill('HDFC', 'Cash', 1500, december);
      expect((fin.balanceOf('Cash'), fin.balanceOf('HDFC')), (500, -10500));
      await fin.deleteTransfer(fin.transfers().single['id']);
      expect((fin.balanceOf('Cash'), fin.balanceOf('HDFC')), (2000, -12000));
      expect([...fin.transfers(), ...db.monthlyTransfers.all()], isEmpty);
    });

    test('an expense says how far it would go over the card limit', () async {
      expect(fin.cardOverBy('HDFC', 38000), 0);
      expect(fin.cardOverBy('HDFC', 40000), 2000);
      expect(fin.cardOverBy('SBI', 900000), 0);
      await fin.saveLoan('Phone', 30000, 10, 3000, 'HDFC');
      expect(fin.cardOverBy('HDFC', 10000), 2000);
      final spend = (await fin.addSpend('2026-12-10', 'Shoes', 8000, 'HDFC'))!;
      expect(fin.cardOverBy('HDFC', 10000, replacing: spend), 2000);
      expect(fin.cardOverBy('HDFC', 8000, replacing: spend), 0);
      await fin.saveWallet('Amex', 0, kind: 'card');
      expect(fin.cardOverBy('Amex', 1e9), 0);
    });
  });
}
