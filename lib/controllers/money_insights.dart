import 'dart:math';

import 'package:collection/collection.dart';

import '../core/format.dart';
import '../models/merge.dart';
import 'finance.dart';

const moneyRemindersKey = 'finance_money_reminders';
const summarySeenKey = 'finance_summary_seen';
const netWorthKey = 'finance_networth';
const calendarMoneyKey = 'calendar_show_money';
const accountsTab = 2, plansTab = 3, loansTab = 4;

const everyMonth = 'Every month', customDays = 'Custom days';
const subscriptionCycles = {everyMonth: 0, 'Every 3 months': 91, 'Every 6 months': 182, 'Every year': 365};

final _monthPattern = RegExp(r'^\d{4}-\d\d$');

bool isSubscription(Json bill) => bill['subscription'] == true;

int? cycleDays(Json bill) {
  if (bill['tenure'] != 'Cyclic') return null;
  final days = toDouble(bill['cycle']).toInt();
  return days >= 1 ? days : 1;
}

String cycleChoice(Json bill) {
  final days = cycleDays(bill);
  if (days == null) return everyMonth;
  return subscriptionCycles.entries.firstWhereOrNull((e) => e.value == days)?.key ?? customDays;
}

String cycleLabel(Json bill) => switch (cycleDays(bill)) {
  null => 'month',
  91 => '3 months',
  182 => '6 months',
  365 => 'year',
  1 => '1 day',
  final days => '$days days',
};

double yearlyCost(Json bill) {
  final amount = toDouble(bill['amount']), days = cycleDays(bill);
  return days == null ? amount * 12 : (amount * 365 / days).roundToDouble();
}

DateTime? nextRenewal(Json bill, DateTime now) {
  final days = cycleDays(bill);
  if (days == null) return FinanceController.nextDate(bill['renew_day'], now);
  final last = DateTime.tryParse('${bill['last_paid'] ?? ''}');
  if (last == null) return null;
  final today = dateOnly(now), from = dateOnly(last);
  if (!from.isBefore(today)) return addDays(from, days);
  final steps = (today.difference(from).inHours / 24 / days).ceil();
  var date = addDays(from, steps * days);
  while (date.isBefore(today)) {
    date = addDays(date, days);
  }
  return date;
}

typedef MoneyReminder = ({String key, DateTime day, String title, String body});
typedef SavingGoal = ({double goal, double saved, double? perMonth, String? by, bool reached});
typedef MoneyEvent = ({String title, String details, double? amount, int tab});

int monthsBetween(String from, String to) {
  final a = DateTime.parse('$from-01'), b = DateTime.parse('$to-01');
  return (b.year - a.year) * 12 + b.month - a.month;
}

DateTime _onDay(int year, int month, int day) => DateTime(year, month, min(day, DateTime(year, month + 1, 0).day));

String _cardName(String name) => name.toLowerCase().endsWith('card') ? name : '$name card';

extension MoneyInsights on FinanceController {
  bool get moneyReminders => db.setting(moneyRemindersKey) != false;
  Future<void> setMoneyReminders(bool on) => db.setSetting(moneyRemindersKey, on);

  double netWorth() {
    final loansLeft = loans()
        .whereNot(FinanceController.loanPaidOff)
        .fold(0.0, (s, l) => s + toDouble(l['amount_rem']));
    final lent = given().fold(0.0, (s, g) => s + FinanceController.outstanding(g));
    return ((totalBalance() - loansLeft + lent) * 100).roundToDouble() / 100;
  }

  Map<String, double> netWorthHistory() {
    final raw = db.setting(netWorthKey);
    if (raw is! Map) return {};
    return {
      for (final e in raw.entries)
        if (_monthPattern.hasMatch('${e.key}')) '${e.key}': toDouble(e.value),
    };
  }

  Future<bool> recordNetWorth() async {
    final raw = db.setting(netWorthKey), month = currentMonth, value = netWorth();
    final history = raw is Map ? Json.from(raw) : <String, dynamic>{};
    if (history.containsKey(month) && toDouble(history[month]) == value) return false;
    if (!history.containsKey(month) && wallets().isEmpty && loans().isEmpty && given().isEmpty) return false;
    await db.setSetting(netWorthKey, {...history, month: value});
    return true;
  }

  ({double value, double? change, List<(String, double)> months}) netWorthTrend() {
    final history = netWorthHistory(), value = netWorth(), month = currentMonth;
    history[month] = value;
    final before = history[shiftMonth(month, -1)];
    final months = (history.keys.toList()..sort()).where((m) => m.compareTo(month) <= 0).toList();
    return (
      value: value,
      change: before == null ? null : value - before,
      months: [for (final m in months.skip(months.length > 12 ? months.length - 12 : 0)) (m, history[m]!)],
    );
  }

  List<Json> subscriptions() => bills().where(isSubscription).toList();

  ({DateTime date, int days})? renewal(Json bill) {
    final now = clock(), date = nextRenewal(bill, now);
    return date == null ? null : (date: date, days: FinanceController.daysUntil(date, now));
  }

  List<MoneyReminder> upcomingReminders() {
    final now = clock(), today = dateOnly(now);
    final found = <MoneyReminder>[];
    void add(String key, DateTime day, String title, String body) {
      if (!day.isBefore(today)) found.add((key: key, day: day, title: title, body: body));
    }

    for (final card in cards()) {
      final name = '${card['id']}', used = FinanceController.cardUsed(card);
      final due = FinanceController.nextDate(card['due_day'], now);
      if (due == null || used <= 0 && cardEmis(name).isEmpty) continue;
      final body = '$name: ${money(used)} owed.';
      add('card:$name:${dateKey(due)}:3', addDays(due, -3), 'Card bill due in 3 days', body);
      add('card:$name:${dateKey(due)}:0', due, 'Card bill due today', body);
    }
    for (final bill in subscriptions()) {
      final renews = nextRenewal(bill, now);
      if (renews == null) continue;
      final source = '${bill['source'] ?? ''}';
      final from = source.isEmpty || source == noAccount ? '' : ' from $source';
      add(
        'sub:${bill['id']}:${dateKey(renews)}',
        addDays(renews, -2),
        'Renews in 2 days',
        '${bill['where'] ?? 'Subscription'}: ${money(bill['amount'])}$from.',
      );
    }
    return found;
  }

  String? summaryDue() {
    final last = shiftMonth(currentMonth, -1), seen = '${db.setting(summarySeenKey) ?? ''}';
    if (seen.compareTo(last) >= 0) return null;
    return spends(month: last).isNotEmpty ? last : null;
  }

  Future<void> markSummarySeen(String month) async {
    if ('${db.setting(summarySeenKey) ?? ''}'.compareTo(month) < 0) await db.setSetting(summarySeenKey, month);
  }

  Json monthSummary(String month) {
    final o = overview(month), spent = o['spent'] as double, salary = o['salary'] as double;
    final limits = categoryLimits().values.fold(0.0, (s, l) => s + l);
    final categories = {...o['categories'] as Map<String, double>}..remove(savingCategory);
    final top = categories.entries.sorted((a, b) => b.value.compareTo(a.value)).take(5);
    final rows = billStatusesIn(month);
    final history = netWorthHistory(), worth = history[month], before = history[shiftMonth(month, -1)];
    return {
      'month': month,
      'spent': spent,
      'saved': o['saved'],
      'budget': salary > 0 ? salary : (limits > 0 ? limits : null),
      'top': [
        for (final e in top) {'category': e.key, 'amount': e.value, 'share': spent > 0 ? e.value / spent : 0.0},
      ],
      'paid': [
        for (final bill in bills())
          if (FinanceController.statusIn(rows, bill['id']) == paid)
            {
              'name': '${bill['where'] ?? ''}',
              'amount': _paidAmount(bill, rows['${bill['id']}']!),
              'subscription': isSubscription(bill),
            },
      ],
      'cards': [
        for (final card in cards())
          {'name': '${card['id']}', 'owed': FinanceController.cardUsed(card), 'available': cardUsage(card).available},
      ],
      'emis': [
        for (final loan in loans().whereNot(FinanceController.loanPaidOff))
          {
            'name': '${loan['where'] ?? ''}',
            'months_left': toDouble(loan['month_rem']).toInt(),
            'amount_left': toDouble(loan['amount_rem']),
            'monthly': toDouble(loan['monthly_pay']),
          },
      ],
      'net_worth': worth,
      'net_worth_change': worth == null || before == null ? null : worth - before,
    };
  }

  double _paidAmount(Json bill, Json row) {
    final spend = row['linked_spend_id'] == null ? null : db.spends.get('${row['linked_spend_id']}');
    return toDouble(spend?['amount'] ?? bill['amount']);
  }

  double savedSoFar(Json saving) =>
      toDouble(saving['saved_start']) +
      db.monthlySavings
          .forRecord('${saving['id']}')
          .where((row) => row['status'] == paid)
          .fold(0.0, (sum, row) => sum + toDouble(row['paid_amount'] ?? saving['amount']));

  SavingGoal? savingGoal(Json saving) {
    final goal = toDouble(saving['goal_amount']);
    if (goal <= 0) return null;
    final saved = savedSoFar(saving), by = '${saving['goal_date'] ?? ''}';
    final month = _monthPattern.hasMatch(by) ? by : null;
    final left = month == null ? -1 : monthsBetween(currentMonth, month) + 1;
    return (
      goal: goal,
      saved: saved,
      perMonth: left > 0 ? max(0.0, goal - saved) / left : null,
      by: month,
      reached: saved >= goal,
    );
  }

  bool get calendarShowsMoney => db.setting(calendarMoneyKey) != false;
  Future<void> setCalendarShowsMoney(bool on) => db.setSetting(calendarMoneyKey, on);

  Map<String, List<MoneyEvent>> moneyEvents(DateTime from, DateTime to) {
    final first = dateOnly(from), last = dateOnly(to), events = <String, List<MoneyEvent>>{};
    void add(DateTime day, MoneyEvent event) {
      if (day.isBefore(first) || day.isAfter(last)) return;
      (events[dateKey(day)] ??= []).add(event);
    }

    final months = [
      for (var m = DateTime(first.year, first.month); !m.isAfter(last); m = DateTime(m.year, m.month + 1)) m,
    ];
    void monthly(Object? day, MoneyEvent event) {
      final wanted = toDouble(day).toInt();
      if (wanted < 1 || wanted > 31) return;
      for (final m in months) {
        add(_onDay(m.year, m.month, wanted), event);
      }
    }

    void repeating(DateTime? start, int days, MoneyEvent event) {
      for (var day = start; day != null && !day.isAfter(last); day = addDays(day, days)) {
        add(day, event);
      }
    }

    for (final card in cards()) {
      final name = '${card['id']}', used = FinanceController.cardUsed(card);
      monthly(card['due_day'], (
        title: '${_cardName(name)} bill due',
        details: 'Card due date',
        amount: used,
        tab: accountsTab,
      ));
      monthly(card['bill_day'], (
        title: '${_cardName(name)} bill',
        details: 'Bill date',
        amount: null,
        tab: accountsTab,
      ));
    }
    final current = currentMonth;
    for (final loan in loans().whereNot(FinanceController.loanPaidOff)) {
      final left = toDouble(loan['month_rem']).toInt(), start = '${loan['start_month'] ?? ''}';
      final from = FinanceController.isCardEmi(loan) && _monthPattern.hasMatch(start) && start.compareTo(current) > 0
          ? start
          : current;
      for (final m in months) {
        final ahead = monthsBetween(from, monthKey(m));
        if (ahead < 0 || ahead >= left) continue;
        add(m, (
          title: '${loan['where'] ?? 'Loan'}',
          details: 'EMI this month',
          amount: toDouble(loan['monthly_pay']),
          tab: loansTab,
        ));
      }
    }
    final now = clock();
    for (final bill in bills()) {
      final sub = isSubscription(bill), days = cycleDays(bill), amount = toDouble(bill['amount']);
      final event = (
        title: '${bill['where'] ?? (sub ? 'Subscription' : 'Bill')}',
        details: sub ? 'Renews' : 'Bill due',
        amount: amount,
        tab: plansTab,
      );
      if (days != null) {
        repeating(nextRenewal(bill, now), days, event);
      } else if (sub) {
        monthly(bill['renew_day'], event);
      } else {
        monthly(DateTime.tryParse('${bill['last_paid'] ?? ''}')?.day, event);
      }
    }
    for (final saving in savings()) {
      final goal = savingGoal(saving);
      if (goal?.by == null) continue;
      add(DateTime.parse('${goal!.by}-01'), (
        title: '${saving['title'] ?? 'Saving'}',
        details: 'Savings goal month',
        amount: goal.goal,
        tab: plansTab,
      ));
    }
    return events;
  }

  List<String> spendingInsights() {
    final now = clock(), month = currentMonth, today = now.day;
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    Map<String, double> byCategory(Iterable<Json> spends) {
      final totals = <String, double>{};
      for (final s in spends) {
        final category = '${s['category'] ?? 'General'}';
        if (category == savingCategory) continue;
        totals[category] = (totals[category] ?? 0) + toDouble(s['amount']);
      }
      return totals;
    }

    int dayOf(Json spend) => int.tryParse('${spend['date']}'.split('-').elementAtOrNull(2) ?? '') ?? 1;
    double total(Map<String, double> totals) => totals.values.fold(0.0, (a, b) => a + b);
    final thisMonth = spends(month: month), spentNow = byCategory(thisMonth);
    final found = <(int, double, String)>[];

    final limits = categoryLimits();
    for (final e in limits.entries) {
      final spent = spentNow[e.key] ?? 0;
      if (spent <= 0 || spent > e.value) continue;
      final passes = (e.value / (spent / today)).ceil();
      if (passes <= today || passes > daysInMonth) continue;
      final when = DateTime(now.year, now.month, passes);
      found.add((0, e.value - spent, 'At this pace ${e.key} passes its limit around ${when.day} ${_monthName(when)}.'));
    }

    for (final card in cards()) {
      final usage = cardUsage(card);
      if (usage.limit <= 0 || usage.ratio <= .8) continue;
      found.add((1, usage.ratio, '${_cardName('${card['id']}')} is ${(usage.ratio * 100).round()}% used.'));
    }

    final lastMonth = shiftMonth(month, -1), lastDays = DateTime.parse('$lastMonth-01');
    final sameDay = min(today, DateTime(lastDays.year, lastDays.month + 1, 0).day);
    final before = total(byCategory(spends(month: lastMonth).where((s) => dayOf(s) <= sameDay)));
    final sofar = total(byCategory(thisMonth.where((s) => dayOf(s) <= today)));
    if (before > 0 && (sofar - before).round() > 0) {
      found.add((
        2,
        sofar - before,
        'You\'ve spent ${money((sofar - before).roundToDouble())} more than by this day last month.',
      ));
    }

    final rows = {for (var i = 0; i < 2; i++) shiftMonth(month, -i): billStatusesIn(shiftMonth(month, -i))};
    final unpaid = subscriptions().where((bill) {
      final days = cycleDays(bill);
      if (days != null) {
        final last = DateTime.tryParse('${bill['last_paid'] ?? ''}');
        return last != null && addDays(dateOnly(last), days * 2).isBefore(dateOnly(now));
      }
      return rows.values.every((r) => FinanceController.statusIn(r, bill['id']) != paid);
    }).length;
    if (unpaid > 0) {
      found.add((
        3,
        unpaid.toDouble(),
        unpaid == 1
            ? '1 subscription hasn\'t been marked paid in 2 months.'
            : '$unpaid subscriptions haven\'t been marked paid in 2 months.',
      ));
    }

    final history = <Map<String, double>>[];
    for (var back = 1; back <= 12 && history.length < 3; back++) {
      final totals = byCategory(spends(month: shiftMonth(month, -back)));
      if (totals.isNotEmpty) history.add(totals);
    }
    if (history.isNotEmpty) {
      final names = {...spentNow.keys, for (final h in history) ...h.keys};
      for (final category in names) {
        final usual = history.fold(0.0, (sum, h) => sum + (h[category] ?? 0)) / history.length;
        final spent = spentNow[category] ?? 0, change = spent - usual;
        if (usual <= 0 || change.abs() < 500 || change.abs() / usual < .25) continue;
        final percent = (change.abs() / usual * 100).round();
        found.add((
          4,
          change.abs(),
          change > 0
              ? '$category is $percent% higher than your usual month.'
              : '$category is $percent% lower than usual.',
        ));
      }
    }

    found.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : b.$2.compareTo(a.$2));
    return [for (final f in found.take(4)) f.$3];
  }

  static String _monthName(DateTime date) =>
      const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][date.month - 1];
}
