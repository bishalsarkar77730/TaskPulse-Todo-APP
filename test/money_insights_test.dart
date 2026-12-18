import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/controllers/money_insights.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/services/money_reminders.dart';
import 'package:taskpulse/services/planner.dart';
import 'package:timezone/timezone.dart';

import 'support.dart';

const december = '2026-12';

void main() {
  late AppDatabase db;
  late FinanceController fin;
  var now = DateTime(2026, 12, 18, 10);
  var ids = 0;
  setUp(() async {
    now = DateTime(2026, 12, 18, 10);
    ids = 0;
    db = await signedInPhone();
    fin = FinanceController(db, clock: () => now, createId: () => 'id-${++ids}');
    await fin.saveWallet('SBI', 50000);
    await fin.saveWallet('HDFC', -12400, kind: 'card', creditLimit: 50000, dueDay: 21);
  });

  group('subscriptions:', () {
    test('saving a bill keeps the subscription fields and anything else on it', () async {
      final bill = await fin.saveBill(december, 'Netflix', 649, 'HDFC', subscription: true, renewDay: 25);
      await db.fixedSpends.save({...db.fixedSpends.get(bill['id'])!, 'colour': 'red'});
      await fin.saveBill(december, 'Netflix', 699, 'HDFC', id: bill['id']);
      expect(
        db.fixedSpends.get(bill['id']),
        allOf(
          containsPair('subscription', true),
          containsPair('renew_day', 25),
          containsPair('colour', 'red'),
          containsPair('amount', 699),
        ),
      );
      await fin.saveBill(december, 'Netflix', 699, 'HDFC', id: bill['id'], subscription: false, renewDay: 0);
      expect(
        db.fixedSpends.get(bill['id']),
        allOf(containsPair('subscription', false), containsPair('renew_day', null)),
      );
      final rent = await fin.saveBill(december, 'Rent', 9000, 'SBI');
      expect(rent.keys, isNot(anyOf(contains('subscription'), contains('renew_day'))));
    });

    test('yearly cost, cycle names and the next renewal', () async {
      final monthly = {'tenure': 'Monthly', 'amount': 649, 'renew_day': 31};
      final yearly = {'tenure': 'Cyclic', 'cycle': 365, 'amount': 1499, 'last_paid': '2026-03-02'};
      final quarterly = {'tenure': 'Cyclic', 'cycle': 91, 'amount': 299, 'last_paid': '2026-12-18'};
      final custom = {'tenure': 'Cyclic', 'cycle': 28, 'amount': 239, 'last_paid': '2026-10-01'};
      expect(
        [
          for (final b in [monthly, yearly, quarterly, custom]) yearlyCost(b),
        ],
        [7788, 1499, 1199, 3116],
      );
      expect(
        [
          for (final b in [monthly, yearly, quarterly, custom]) cycleLabel(b),
        ],
        ['month', 'year', '3 months', '28 days'],
      );
      expect(
        [
          for (final b in [monthly, yearly, quarterly, custom]) cycleChoice(b),
        ],
        [everyMonth, 'Every year', 'Every 3 months', customDays],
      );
      expect(nextRenewal(monthly, now), DateTime(2026, 12, 31));
      expect(nextRenewal(monthly, DateTime(2027, 2, 3)), DateTime(2027, 2, 28));
      expect(nextRenewal(yearly, now), DateTime(2027, 3, 2));
      expect(nextRenewal(quarterly, now), DateTime(2027, 3, 19));
      expect(nextRenewal(custom, now), DateTime(2026, 12, 24));
      expect(nextRenewal({...custom, 'last_paid': '2026-11-20'}, now), DateTime(2026, 12, 18));
      expect(nextRenewal({'tenure': 'Monthly'}, now), null);
      expect(nextRenewal({'tenure': 'Cyclic', 'cycle': 30}, now), null);
    });
  });

  group('net worth:', () {
    test('accounts minus loans left plus money lent, stored per month without losing others', () async {
      await fin.saveLoan('Car', 100000, 10, 10000, 'SBI');
      await fin.saveLoan('Old', 0, 0, 500, 'SBI');
      await fin.saveGiven(december, 'Ravi', 5000, 1000, 'Trip', 'SBI', status: 'Partial');
      expect(fin.netWorth(), 50000 - 12400 - 100000 + 4000);
      await db.setSetting(netWorthKey, {'2026-10': -70000.0, '2026-11': -60000});
      expect(await fin.recordNetWorth(), true);
      expect(await fin.recordNetWorth(), false);
      expect(db.setting(netWorthKey), {'2026-10': -70000.0, '2026-11': -60000, december: -58400.0});
      final trend = fin.netWorthTrend();
      expect((trend.value, trend.change, trend.months.length), (-58400, 1600, 3));
      await fin.addSpend('2026-12-18', 'Lunch', 400, 'SBI');
      expect(await fin.recordNetWorth(), true);
      expect(fin.netWorthHistory()[december], -58800);
    });

    test('the trend shows at most the last 12 months', () async {
      await db.setSetting(netWorthKey, {for (var m = 1; m <= 12; m++) '2026-${'$m'.padLeft(2, '0')}': m * 1000.0});
      final trend = fin.netWorthTrend();
      expect(trend.months.first.$1, '2026-01');
      expect(trend.months.last, (december, 37600.0));
      await db.setSetting(netWorthKey, {...db.setting(netWorthKey) as Map, '2025-12': 1.0, 'junk': 2});
      expect(fin.netWorthTrend().months, hasLength(12));
    });
  });

  group('month summary:', () {
    test('is due once a month when last month has spending, on either device', () async {
      expect(fin.summaryDue(), null);
      await fin.addSpend('2026-11-10', 'Shoes', 2000, 'SBI', category: 'Shopping');
      expect(fin.summaryDue(), '2026-11');
      await fin.markSummarySeen('2026-11');
      expect((fin.summaryDue(), db.setting(summarySeenKey)), (null, '2026-11'));
      await fin.markSummarySeen('2026-10');
      expect(db.setting(summarySeenKey), '2026-11');
    });

    test('collects spending, paid bills, cards, EMIs and net worth', () async {
      await fin.setBudget(salary: 60000);
      for (final (category, amount) in [
        ('Food', 3000.0),
        ('Travel', 2000.0),
        ('Shopping', 1000.0),
        ('Health', 500.0),
        ('Gifts', 300.0),
        ('Education', 200.0),
      ]) {
        await fin.addSpend('2026-11-10', category, amount, 'SBI', category: category);
      }
      final netflix = await fin.saveBill('2026-11', 'Netflix', 649, 'HDFC', subscription: true, renewDay: 5);
      await fin.saveBill('2026-11', 'Rent', 9000, 'SBI');
      await fin.setBillStatus(netflix['id'], '2026-11', paid);
      await fin.saveLoan('Phone', 24000, 8, 3000, 'HDFC');
      await db.setSetting(netWorthKey, {'2026-10': 1000.0, '2026-11': 4000.0});
      final s = fin.monthSummary('2026-11');
      expect((s['spent'], s['budget']), (7649.0, 60000.0));
      expect([for (final t in s['top'] as List) t['category']], ['Food', 'Travel', 'Shopping', 'Fixed', 'Health']);
      expect((s['top'] as List).first['share'], closeTo(3000 / 7649, 1e-9));
      expect(s['paid'], [
        {'name': 'Netflix', 'amount': 649.0, 'subscription': true},
      ]);
      expect(s['cards'], [
        {'name': 'HDFC', 'owed': 13049.0, 'available': 50000 - 13049 - 24000.0},
      ]);
      expect(s['emis'], [
        {'name': 'Phone', 'months_left': 8, 'amount_left': 24000.0, 'monthly': 3000.0},
      ]);
      expect((s['net_worth'], s['net_worth_change']), (4000.0, 3000.0));
      expect(fin.monthSummary('2026-09')['net_worth_change'], null);
    });
  });

  group('money reminders:', () {
    test('cards that owe get two reminders before the due day, subscriptions one', () async {
      await fin.saveWallet('Amex', 0, kind: 'card', dueDay: 20);
      await fin.saveWallet('Axis', 0, kind: 'card', dueDay: 28);
      await fin.saveLoan('TV', 9000, 3, 3000, 'Axis');
      await fin.saveBill(december, 'Netflix', 649, 'HDFC', subscription: true, renewDay: 25);
      await fin.saveBill(december, 'Gym', 1500, noAccount, subscription: true, renewDay: 19);
      final found = {for (final r in fin.upcomingReminders()) r.key: r};
      expect(found.keys, {
        'card:HDFC:2026-12-21:3',
        'card:HDFC:2026-12-21:0',
        'card:Axis:2026-12-28:3',
        'card:Axis:2026-12-28:0',
        'sub:id-2:2026-12-25',
      });
      expect(found['card:HDFC:2026-12-21:0'], (
        key: 'card:HDFC:2026-12-21:0',
        day: DateTime(2026, 12, 21),
        title: 'Card bill due today',
        body: 'HDFC: ₹12,400 owed.',
      ));
      expect(found['card:Axis:2026-12-28:3']!.title, 'Card bill due in 3 days');
      expect(found['sub:id-2:2026-12-25']!.day, DateTime(2026, 12, 23));
      expect(found['sub:id-2:2026-12-25']!.body, 'Netflix: ₹649 from HDFC.');
      await fin.setMoneyReminders(false);
      expect(fin.moneyReminders, false);
    });

    test('a reminder missed at 09:00 shows once on the next run that day', () async {
      TZDateTime at(int day, int hour) => TZDateTime(UTC, 2026, 12, day, hour);
      var plan = MoneyPlan(db, at(18, 8));
      expect(plan.due, isEmpty);
      expect(plan.later.map((p) => (p.title, p.at)), [
        ('Card bill due in 3 days', at(18, 9)),
        ('Card bill due today', at(21, 9)),
      ]);
      expect(plan.later.first.kind, PlannedKind.money);
      await plan.remember(at(18, 8));
      plan = MoneyPlan(db, at(18, 10));
      expect(plan.due, isEmpty, reason: 'it was already scheduled');

      await db.store.setSetting(moneyRemindersSentKey, null);
      plan = MoneyPlan(db, at(18, 10));
      expect(plan.due.single.title, 'Card bill due in 3 days');
      await plan.remember(at(18, 10));
      expect(MoneyPlan(db, at(18, 11)).due, isEmpty);
      expect(db.setting(moneyRemindersSentKey), ['card:HDFC:2026-12-21:0', 'card:HDFC:2026-12-21:3']);

      await fin.setMoneyReminders(false);
      plan = MoneyPlan(db, at(19, 10));
      expect([...plan.due, ...plan.later], isEmpty);
    });
  });

  group('savings goals:', () {
    test('saved so far, a monthly amount to reach it, and the fields stay on edit', () async {
      final bike = (await fin.saveSaving(
        december,
        'Bike',
        5000,
        'SBI',
        goalAmount: 80000,
        goalDate: '2027-06',
        savedStart: 10000,
      ))!;
      await fin.setSavingStatus(bike['id'], '2026-11', paid);
      await fin.setSavingStatus(bike['id'], december, paid);
      var goal = fin.savingGoal(db.savings.get(bike['id'])!)!;
      expect((goal.goal, goal.saved, goal.by, goal.reached), (80000, 20000, '2027-06', false));
      expect(goal.perMonth, closeTo(60000 / 7, 1e-9));

      await db.savings.save({...db.savings.get(bike['id'])!, 'colour': 'blue'});
      await fin.saveSaving(december, 'Bike', 6000, 'SBI', id: bike['id'], status: paid);
      expect(
        db.savings.get(bike['id']),
        allOf(containsPair('goal_amount', 80000), containsPair('goal_date', '2027-06'), containsPair('colour', 'blue')),
      );

      await fin.saveSaving(december, 'Bike', 6000, 'SBI', id: bike['id'], status: paid, goalAmount: 15000);
      goal = fin.savingGoal(db.savings.get(bike['id'])!)!;
      expect((goal.reached, goal.perMonth, goal.by), (true, null, null));
      await fin.saveSaving(december, 'Bike', 6000, 'SBI', id: bike['id'], status: paid, goalAmount: 0);
      expect(fin.savingGoal(db.savings.get(bike['id'])!), null);
      expect(db.savings.get(bike['id'])!['goal_amount'], null);
      final plain = (await fin.saveSaving(december, 'RD', 100, 'SBI'))!;
      expect(plain.keys, isNot(contains('goal_amount')));
    });
  });

  group('split bills:', () {
    test('your share is an expense and every friend owes theirs', () async {
      expect(await fin.splitBill('2026-12-18', ' ', 'SBI', 'Food', 600, {'Ravi': 600}), isNotNull);
      expect(await fin.splitBill('2026-12-18', 'Dinner', 'SBI', 'Food', 600, {' ': 600}), isNotNull);
      expect(await fin.splitBill('2026-12-18', 'Dinner', 'SBI', 'Food', 600, {'Ravi': 0}), isNotNull);
      expect(await fin.splitBill('2026-12-18', 'Dinner', 'SBI', 'Food', 600, {'Ravi': 600, 'Asha': 600}), null);
      expect(fin.balanceOf('SBI'), 50000 - 1800);
      final spend = fin.spends().single, given = fin.given();
      expect(
        spend,
        allOf(containsPair('where', 'Dinner'), containsPair('amount', 600), containsPair('category', 'Food')),
      );
      expect(given, hasLength(2));
      for (final g in given) {
        expect(
          g,
          allOf(
            containsPair('split_id', spend['split_id']),
            containsPair('split_title', 'Dinner'),
            containsPair('purpose', 'Dinner (split)'),
            containsPair('amount', 600),
            containsPair('status', pending),
            containsPair('source', 'SBI'),
            containsPair('date', '2026-12-18'),
          ),
        );
      }
      expect(fin.givenNames(), ['Asha', 'Ravi']);
      await fin.setGivenStatus(given.first['id'], december, returned);
      expect(FinanceController.outstanding(db.givenMoney.get(given.first['id'])!), 0);
    });
  });

  group('split repayments:', () {
    late String ravi, asha;
    setUp(() async {
      await fin.splitBill('2026-12-18', 'Dinner', 'SBI', 'Food', 600, {'Ravi': 600, 'Asha': 600});
      String idOf(String person) => '${fin.given().firstWhere((g) => g['person'] == person)['id']}';
      (ravi, asha) = (idOf('Ravi'), idOf('Asha'));
      expect(fin.balanceOf('SBI'), 48200);
    });

    Future<void> partly(String id, String person, double back) =>
        fin.saveGiven(december, person, 600, back, 'Dinner (split)', 'SBI', status: 'Partial', id: id);

    test('a full return comes back to the account', () async {
      await fin.setGivenStatus(ravi, december, returned);
      expect(fin.balanceOf('SBI'), 48800);
      await fin.setGivenStatus(ravi, december, returned);
      expect(fin.balanceOf('SBI'), 48800);
    });

    test('partial then full returns add up', () async {
      await partly(asha, 'Asha', 200);
      expect(fin.balanceOf('SBI'), 48400);
      await partly(asha, 'Asha', 600);
      expect(db.givenMoney.get(asha), containsPair('status', returned));
      expect(fin.balanceOf('SBI'), 48800);
    });

    test('back to pending takes the returned money out again', () async {
      await fin.setGivenStatus(ravi, december, returned);
      await fin.setGivenStatus(ravi, december, pending);
      expect(db.givenMoney.get(ravi), containsPair('returned', 0.0));
      expect(fin.balanceOf('SBI'), 48200);
    });

    test('deleting a partly returned share refunds only what is still out', () async {
      await partly(asha, 'Asha', 250);
      expect(fin.balanceOf('SBI'), 48450);
      await fin.deleteGiven(asha);
      expect(fin.balanceOf('SBI'), 48800);
      await fin.deleteGiven(ravi);
      expect(fin.balanceOf('SBI'), 49400);
    });

    test('ordinary money lent still moves nothing', () async {
      final entry = (await fin.saveGiven(december, 'Mohan', 1000, 0, 'Loan', 'SBI'))!;
      await fin.saveGiven(december, 'Mohan', 1000, 400, 'Loan', 'SBI', status: 'Partial', id: entry['id']);
      await fin.setGivenStatus(entry['id'], december, returned);
      await fin.setGivenStatus(entry['id'], december, pending);
      await fin.deleteGiven(entry['id']);
      expect(fin.balanceOf('SBI'), 48200);
    });
  });

  group('calendar:', () {
    test('money days for a month', () async {
      await fin.saveWallet('Axis', 0, kind: 'card', dueDay: 31, billDay: 3);
      await fin.saveLoan('Phone', 6000, 2, 3000, 'SBI');
      await fin.saveBill(december, 'Netflix', 649, 'HDFC', subscription: true, renewDay: 25);
      await fin.saveBill(december, 'Rent', 9000, 'SBI', lastPaid: '2026-11-05');
      await fin.saveBill(december, 'Gas', 900, 'SBI', tenure: 'Cyclic', cycle: 30, lastPaid: '2026-11-01');
      await fin.saveBill(december, 'Water', 300, 'SBI');
      await fin.saveSaving(december, 'Trip', 2000, 'SBI', goalAmount: 30000, goalDate: december);
      final events = fin.moneyEvents(DateTime(2026, 12), DateTime(2026, 12, 31));
      String titles(String day) => [for (final e in events[day]!) e.title].join(', ');
      expect(events.keys.toSet(), {'2026-12-01', '2026-12-03', '2026-12-05', '2026-12-21', '2026-12-25', '2026-12-31'});
      expect(titles('2026-12-01'), 'Phone, Trip');
      expect(events['2026-12-01']!.first, (title: 'Phone', details: 'EMI this month', amount: 3000.0, tab: loansTab));
      expect(titles('2026-12-03'), 'Axis card bill');
      expect(titles('2026-12-05'), 'Rent');
      expect(events['2026-12-21']!.single, (
        title: 'HDFC card bill due',
        details: 'Card due date',
        amount: 12400.0,
        tab: accountsTab,
      ));
      expect(titles('2026-12-25'), 'Netflix');
      expect(titles('2026-12-31'), 'Axis card bill due, Gas');
      expect(
        fin.moneyEvents(DateTime(2027, 1), DateTime(2027, 2, 28)).keys,
        containsAll(['2027-01-01', '2027-01-31', '2027-02-28']),
      );
      expect(
        [for (final e in fin.moneyEvents(DateTime(2027, 3), DateTime(2027, 3, 31))['2027-03-01']!) e.title],
        ['Gas'],
      );
      expect(fin.calendarShowsMoney, true);
      await fin.setCalendarShowsMoney(false);
      expect(fin.calendarShowsMoney, false);
    });
  });

  group('insights:', () {
    Future<void> spend(String day, String category, double amount) =>
        fin.addSpend(day, category, amount, 'SBI', category: category);

    test('the most important notes come first, at most four', () async {
      for (final m in ['2026-09', '2026-10', '2026-11']) {
        await spend('$m-05', 'Food', 2000);
        await spend('$m-05', 'Shopping', 2000);
      }
      await spend('2026-12-02', 'Food', 4000);
      await spend('2026-12-03', 'Shopping', 500);
      await spend('2026-12-04', 'Travel', 1800);
      await spend('2026-12-19', 'Health', 900);
      await fin.setCategoryLimits({'Travel': 3000, 'Food': 3000});
      await fin.saveWallet('Axis', -9000, kind: 'card', creditLimit: 10000);
      final sub = await fin.saveBill(december, 'Netflix', 649, 'HDFC', subscription: true, renewDay: 25);
      expect(fin.spendingInsights(), [
        'At this pace Travel passes its limit around 30 Dec.',
        'Axis card is 90% used.',
        'You\'ve spent ₹2,300 more than by this day last month.',
        '1 subscription hasn\'t been marked paid in 2 months.',
      ]);

      await fin.deleteWallet('Axis');
      await fin.setBillStatus(sub['id'], '2026-11', paid);
      expect(fin.spendingInsights(), [
        'At this pace Travel passes its limit around 30 Dec.',
        'You\'ve spent ₹1,651 more than by this day last month.',
        'Food is 100% higher than your usual month.',
        'Shopping is 75% lower than usual.',
      ]);
    });

    test('nothing to say without history', () async {
      await spend('2026-12-02', 'Food', 400);
      expect(fin.spendingInsights(), isEmpty);
    });
  });
}
