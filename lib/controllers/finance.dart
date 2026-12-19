import 'dart:math';

import 'package:collection/collection.dart';

import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';

const extrasCategory = 'Extras', savingCategory = 'Saving';
const everydayCategories = [
  'General',
  'Food',
  'Groceries',
  'Shopping',
  'Travel',
  'Health',
  'Entertainment',
  'Education',
  'Subscriptions',
  'Gifts',
  extrasCategory,
];
const allCategories = [...everydayCategories, 'Fixed', 'EMI', savingCategory];
const needsCategories = ['Fixed', 'EMI', 'Food', 'Groceries', 'Health', 'Education'];
const wantsCategories = ['General', 'Travel', extrasCategory, 'Shopping', 'Entertainment', 'Subscriptions', 'Gifts'];

const paid = 'Paid', pending = 'Pending', returned = 'Returned';
const cardPayment = 'card_payment';
const billStatuses = [pending, paid, 'Not Applicable'];
const savingStatuses = [pending, paid, 'N/A'];
const transferStatuses = savingStatuses, emiStatuses = savingStatuses;
const givenStatuses = [pending, returned, 'Partial'];
const tenures = ['Monthly', 'Cyclic'];

const accountKinds = ['bank', 'cash', 'card', 'investment'];
const liquidKinds = ['bank', 'cash'];
const noAccount = 'N/A';

const _lastAccountKey = 'finance_last_account', _lastCategoryKey = 'finance_last_category';
const _budgetAlertsKey = 'finance_budget_alerts';

String shiftMonth(String month, int by) {
  final date = DateTime.parse('$month-01');
  return monthKey(DateTime(date.year, date.month + by));
}

int? _parseInt(Object? value) => value is num ? value.toInt() : int.tryParse('$value'.trim());
int _int(Object? value) => _parseInt(value) ?? 0;
double _sum(Iterable<Json> records, [String field = 'amount']) =>
    records.fold(0, (total, r) => total + toDouble(r[field]));
bool _filled(Object? value) => value != null && value != '';

class FinanceController {
  FinanceController(this.db, {this.onLimitExceeded, this.clock = DateTime.now, this.createId = newId});

  final AppDatabase db;
  final void Function(Json entry)? onLimitExceeded;
  final DateTime Function() clock;
  final String Function() createId;

  String get currentMonth => monthKey(clock());

  final _writes = <Future<void>>[];

  Future<T> _do<T>(T Function() change) {
    try {
      final result = change();
      return Future.wait([..._writes]).then((_) => result);
    } finally {
      _writes.clear();
    }
  }

  Json _save(Repository repo, Json record) {
    final merged = {...?repo.get('${record['id']}'), ...record};
    _writes.add(repo.save(merged));
    return merged;
  }

  void _delete(Repository repo, String id) {
    final record = repo.get(id);
    if (record == null) return;
    if (repo.trashType != null) _writes.add(db.trash.add(repo.trashType!, record, repo.label?.call(record) ?? ''));
    _writes.add(db.erase(repo.name, [id]));
  }

  Json _setStatus(
    MonthlyStatusRepository repo,
    String ref,
    String month,
    String status, {
    Object? linked,
    Object? refunded,
    Json extra = const {},
  }) => _save(repo, {
    'id': '${ref}_$month',
    repo.refField: ref,
    'month': month,
    'status': status,
    if (repo.linksSpend) ...{'linked_spend_id': linked, 'refunded_spend_id': refunded},
    ...extra,
  });

  List<Json> wallets() => db.wallets.all();
  List<String> walletNames() => [for (final w in wallets()) '${w['id']}'];
  double balanceOf(String name) => toDouble(db.wallets.get(name)?['balance']);
  double totalBalance() => _sum(wallets(), 'balance');
  double liquidBalance() => _sum(wallets().where((w) => liquidKinds.contains(accountKind(w))), 'balance');
  Json? largestAccount() => maxBy(wallets(), (w) => toDouble(w['balance']));

  static String accountKind(Json wallet) {
    final kind = '${wallet['kind'] ?? ''}'.toLowerCase();
    if (accountKinds.contains(kind)) return kind;
    return '${wallet['id'] ?? ''}'.toLowerCase().contains('cash') ? 'cash' : 'bank';
  }

  String? kindOf(String name) {
    final wallet = db.wallets.get(name);
    return wallet == null ? null : accountKind(wallet);
  }

  void _adjust(Object? name, double by) {
    if (!_filled(name)) return;
    final wallet = db.wallets.get('$name');
    if (wallet != null) _save(db.wallets, wallet..['balance'] = toDouble(wallet['balance']) + by);
  }

  Future<Json?> saveWallet(
    String name,
    double balance, {
    String? original,
    String? kind,
    double? creditLimit,
    int? billDay,
    int? dueDay,
  }) => _do(() {
    name = name.trim();
    if (name.isEmpty) return null;
    final renamed = original != null && original.isNotEmpty && original != name;
    final existing = db.wallets.get(name), source = renamed ? db.wallets.get(original) : null;
    if (existing != null && renamed) return null;
    final record = existing ?? {...?source, 'id': name};
    record['balance'] = balance;
    if (kind != null) record['kind'] = accountKinds.contains(kind) ? kind : accountKind({'id': name});
    if (accountKind(record) == 'card') {
      if (creditLimit != null) record['credit_limit'] = max(0.0, creditLimit);
      for (final (field, day) in [('bill_day', billDay), ('due_day', dueDay)]) {
        if (day == null) continue;
        final valid = day >= 1 && day <= 31 ? day : null;
        if (valid != null || record[field] != null) record[field] = valid;
      }
    }
    final saved = _save(db.wallets, record);
    if (renamed) {
      if (source != null) _renameAccount(original, name);
      _delete(db.wallets, original);
      if (lastAccount == original) _remember(name);
    }
    return saved;
  });

  void _renameAccount(String from, String to) {
    for (final (repo, fields) in [
      (db.spends, const ['source']),
      (db.fixedSpends, const ['source']),
      (db.savings, const ['source']),
      (db.borrowing, const ['source']),
      (db.givenMoney, const ['source']),
      (db.transfers, const ['from_acc', 'to_acc']),
      (db.monthlyEmis, const ['paid_from']),
    ]) {
      final changed = <String, Json>{};
      for (final field in fields) {
        for (final record in repo.where({field: from})) {
          changed.putIfAbsent('${record['id']}', () => record)[field] = to;
        }
      }
      _writes.add(repo.saveAll(changed.values));
    }
    _writes.add(db.trash.renameAccount(from, to));
  }

  Future<void> deleteWallet(String name) => _do(() => _delete(db.wallets, name));

  List<Json> cards() => [
    for (final w in wallets())
      if (accountKind(w) == 'card') w,
  ];

  static double cardUsed(Json card) => max(0, -toDouble(card['balance']));
  static double creditLimit(Json card) => max(0, toDouble(card['credit_limit']));
  static String limitState(double ratio) => ratio > 1 ? 'over' : (ratio >= .8 ? 'warning' : 'ok');

  List<Json> cardEmis(String card) => [
    for (final loan in loans())
      if (loan['source'] == card && !loanPaidOff(loan)) loan,
  ];

  double emiBlocked(String card) => _sum(cardEmis(card), 'amount_rem');

  ({double used, double limit, double blocked, double? available, double ratio, String state, List<Json> emis})
  cardUsage(Json card) {
    final used = cardUsed(card), limit = creditLimit(card), emis = cardEmis('${card['id']}');
    final blocked = _sum(emis, 'amount_rem'), ratio = limit > 0 ? (used + blocked) / limit : 0.0;
    return (
      used: used,
      limit: limit,
      blocked: blocked,
      available: limit > 0 ? max(0.0, limit - used - blocked) : null,
      ratio: ratio,
      state: limitState(ratio),
      emis: emis,
    );
  }

  static DateTime? nextDate(Object? day, DateTime now) {
    final wanted = _parseInt(day ?? '');
    if (wanted == null || wanted < 1 || wanted > 31) return null;
    final today = dateOnly(now);
    DateTime inMonth(int shift) =>
        DateTime(today.year, today.month + shift, min(wanted, DateTime(today.year, today.month + shift + 1, 0).day));
    final date = inMonth(0);
    return date.isBefore(today) ? inMonth(1) : date;
  }

  static int daysUntil(DateTime date, DateTime now) => (dateOnly(date).difference(dateOnly(now)).inHours / 24).round();

  ({DateTime date, int days})? nextBill(Json card) => _next(card['bill_day']);
  ({DateTime date, int days})? nextDue(Json card) => _next(card['due_day']);

  ({DateTime date, int days})? _next(Object? day) {
    final now = clock(), date = nextDate(day, now);
    return date == null ? null : (date: date, days: daysUntil(date, now));
  }

  double cardOverBy(String name, double amount, {Json? replacing}) {
    final card = db.wallets.get(name);
    if (card == null || accountKind(card) != 'card') return 0;
    final limit = creditLimit(card);
    if (limit <= 0) return 0;
    final back = replacing != null && replacing['source'] == name && _debits(replacing)
        ? toDouble(replacing['amount'])
        : 0.0;
    final used = max(0.0, amount - back - toDouble(card['balance']));
    return max(0, used + emiBlocked(name) - limit);
  }

  String? billPayer() {
    final liquid = wallets().where((w) => liquidKinds.contains(accountKind(w)));
    final banks = liquid.where((w) => accountKind(w) == 'bank');
    return maxBy(banks.isNotEmpty ? banks : liquid, (w) => toDouble(w['balance']))?['id'] as String?;
  }

  List<String> payerChoices() => [
    for (final w in wallets())
      if (liquidKinds.contains(accountKind(w))) '${w['id']}',
  ];

  String? cashAccount() => wallets().firstWhereOrNull((w) => accountKind(w) == 'cash')?['id'] as String?;

  List<String> transferDestinations() {
    final names = walletNames();
    return [...names, if (cashAccount() == null && !names.contains('Cash')) 'Cash'];
  }

  String? get lastAccount => db.setting(_lastAccountKey) as String?;
  String? get lastCategory => db.setting(_lastCategoryKey) as String?;

  void _remember(String? name) {
    if (_filled(name) && name != noAccount && name != lastAccount && db.wallets.get(name!) != null) {
      _writes.add(db.setSetting(_lastAccountKey, name));
    }
  }

  String defaultAccount() {
    final names = walletNames();
    return names.contains(lastAccount) ? lastAccount! : names.firstOrNull ?? noAccount;
  }

  List<String> accountChoices() {
    final names = walletNames();
    return names.isEmpty ? [noAccount] : names;
  }

  List<Json> spends({String? month}) => month == null
      ? db.spends.all()
      : [
          for (final spend in db.spends.viewsIn(month)) {...spend},
        ];

  static bool _debits(Json spend) =>
      _filled(spend['source']) &&
      spend['source'] != noAccount &&
      spend['category'] != extrasCategory &&
      spend['no_debit'] != true;

  static String _month(Object? date) {
    final text = '${date ?? ''}';
    return text.substring(0, min(7, text.length));
  }

  Json _newSpend(String day, String where, double amount, String source, String category) => _save(db.spends, {
    'id': createId(),
    'date': day,
    'where': where,
    'amount': amount,
    'source': source,
    'category': category,
  });

  Future<Json?> addSpend(String day, String where, double amount, String source, {String category = 'General'}) =>
      _do(() {
        where = where.trim();
        if (where.isEmpty || amount <= 0) return null;
        if (category.isEmpty) category = 'General';
        final month = _month(day), before = categorySpent(category, month);
        final spend = _newSpend(day, where, amount, source, category);
        if (_debits(spend)) _adjust(source, -amount);
        _remember(source);
        if (category != lastCategory) _writes.add(db.setSetting(_lastCategoryKey, category));
        _checkLimit(category, month, before);
        return spend;
      });

  Future<Json?> addExtra(String where, double amount, String source) => _do(() {
    where = where.trim();
    if (where.isEmpty) return null;
    final spend = _newSpend(dateKey(clock()), where, amount, source, extrasCategory);
    _remember(source);
    return spend;
  });

  Future<Json?> updateSpend(String id, String where, double amount, String source, String category, {String? day}) =>
      _do(() {
        final old = db.spends.get(id);
        if (old == null) return null;
        final month = _month(day ?? old['date']), before = categorySpent(category, month);
        if (_debits(old)) _adjust(old['source'], toDouble(old['amount']));
        final spend = _save(db.spends, {
          ...old,
          'where': where,
          'amount': amount,
          'source': source,
          'category': category,
          'date': ?day,
        });
        if (_debits(spend)) _adjust(source, -amount);
        _checkLimit(category, month, before);
        return spend;
      });

  Future<void> deleteSpend(String id) => _do(() {
    final spend = db.spends.get(id);
    if (spend == null) return;
    for (final statuses in [db.monthlyBills, db.monthlySavings]) {
      for (final row in statuses.where({'linked_spend_id': id, 'status': paid})) {
        _setStatus(statuses, '${row[statuses.refField]}', '${row['month']}', pending, refunded: id);
      }
    }
    _takeBack(spend);
  });

  void _takeBack(Json spend) {
    if (_debits(spend)) _adjust(spend['source'], toDouble(spend['amount']));
    _delete(db.spends, '${spend['id']}');
  }

  Future<bool> undoDeleteSpend(String id) => _restoreSpend((item) => (item['payload'] as Map)['id'] == id);
  Future<bool> restoreSpend(String trashId) => _restoreSpend((item) => item['id'] == trashId);

  Future<bool> _restoreSpend(bool Function(Json item) matches) => _do(() {
    final item = db.trash.all().firstWhereOrNull((t) => t['type'] == 'spend' && matches(t));
    if (item == null) return false;
    final payload = Json.from(item['payload'] as Map), id = '${payload['id']}';
    if (db.spends.get(id) == null) {
      final spend = _save(db.spends, payload);
      if (_debits(spend)) _adjust(spend['source'], -toDouble(spend['amount']));
      for (final statuses in [db.monthlyBills, db.monthlySavings]) {
        for (final row in statuses.where({'refunded_spend_id': id})) {
          if (row['status'] == paid) continue;
          _setStatus(statuses, '${row[statuses.refField]}', '${row['month']}', paid, linked: id);
        }
      }
    }
    _writes.add(db.trash.remove('${item['id']}'));
    return true;
  });

  Json budget() => db.budget.load();
  double get salary => toDouble(budget()['monthly_salary']);
  int get salaryDate => max(1, _int(budget()['salary_date']));

  Future<void> setBudget({double? salary, int? salaryDate}) => _do(() {
    final budget = this.budget();
    if (salary != null) budget['monthly_salary'] = salary;
    if (salaryDate != null) budget['salary_date'] = salaryDate.clamp(1, 28);
    _writes.add(db.budget.store(budget));
  });

  bool get budgetAlerts => db.setting(_budgetAlertsKey) != false;
  Future<void> setBudgetAlerts(bool on) => db.setSetting(_budgetAlertsKey, on);

  Map<String, double> categoryLimits() => {
    for (final e in (budget()['category_limits'] as Map? ?? const {}).entries)
      if (toDouble(e.value) > 0) '${e.key}': toDouble(e.value),
  };

  Future<void> setCategoryLimits(Map<String, double?> limits) => _do(() {
    final budget = this.budget(), current = Json.from(budget['category_limits'] as Map? ?? const {});
    limits.forEach((category, amount) {
      if (category.isEmpty) return;
      if (amount == null || amount <= 0) {
        current.remove(category);
      } else {
        current[category] = amount;
      }
    });
    _writes.add(db.budget.store(budget..['category_limits'] = current));
  });

  double categorySpent(String category, String month) =>
      _sum(spends(month: month).where((s) => s['category'] == category));

  static Json _limitEntry(String category, double spent, double limit) {
    final ratio = spent / limit;
    return {
      'category': category,
      'spent': spent,
      'limit': limit,
      'ratio': ratio,
      'remaining': limit - spent,
      'state': limitState(ratio),
    };
  }

  List<Json> _limitEntries(Map<String, double> spent) =>
      [for (final e in categoryLimits().entries) _limitEntry(e.key, spent[e.key] ?? 0, e.value)]..sort((a, b) {
        final byUse = (b['ratio'] as double).compareTo(a['ratio'] as double);
        return byUse != 0 ? byUse : (a['category'] as String).compareTo(b['category'] as String);
      });

  void _checkLimit(String category, String month, double before) {
    final limit = categoryLimits()[category];
    if (limit == null || !budgetAlerts) return;
    final after = categorySpent(category, month);
    if (before <= limit && limit < after) {
      onLimitExceeded?.call({..._limitEntry(category, after, limit), 'month': month});
    }
  }

  String activeMonth() {
    final now = clock();
    return now.day >= salaryDate ? monthKey(now) : shiftMonth(monthKey(now), -1);
  }

  Future<void> ensureMonth(String month) => _do(() {
    if (db.isMonthInitialized(month)) return;
    if (month == activeMonth()) {
      for (final (items, statuses) in [(db.fixedSpends, db.monthlyBills), (db.savings, db.monthlySavings)]) {
        for (final item in items.all()) {
          final id = '${item['id']}', status = '${item['status'] ?? pending}';
          if (status == pending) continue;
          if (statuses.forRecord(id).any((row) => '${row['month']}'.compareTo(month) <= 0)) continue;
          _setStatus(statuses, id, month, status, linked: item['linked_spend_id']);
        }
      }
    }
    _writes.add(db.markMonthInitialized(month));
  });

  static String statusIn(Map<String, Json> rows, Object? id) => '${rows['$id']?['status'] ?? pending}';

  ({Object? linked, Object? refunded}) _settle(
    Json item,
    Json? row,
    String status,
    String month,
    String category, {
    Json? before,
  }) {
    final old = row?['status'] ?? pending, linked = row?['linked_spend_id'];
    if (status == paid && old != paid) {
      final source = _filled(item['source']) ? '${item['source']}' : noAccount, amount = toDouble(item['amount']);
      _adjust(source, -amount);
      final day = month == currentMonth ? dateKey(clock()) : '$month-01';
      final name = item['where'] ?? item['title'] ?? 'Financial entry';
      return (linked: _newSpend(day, 'BILL: $name', amount, source, category)['id'], refunded: null);
    }
    if (status != paid && old == paid) {
      _refundItem(before ?? item, row!);
      return (linked: null, refunded: linked);
    }
    return (linked: linked, refunded: row?['refunded_spend_id']);
  }

  void _refundItem(Json? item, Json row) {
    final linked = row['linked_spend_id'], spend = _filled(linked) ? db.spends.get('$linked') : null;
    if (spend != null) {
      _takeBack(spend);
    } else if (!_filled(linked)) {
      _adjust(item?['source'], toDouble(item?['amount']));
    }
  }

  void _setItemStatus(
    Repository items,
    MonthlyStatusRepository statuses,
    String id,
    String month,
    String status,
    String category,
  ) {
    final row = statuses.forMonth(month)[id], item = items.get(id);
    if ((row?['status'] ?? pending) == status || item == null) return;
    final (:linked, :refunded) = _settle(item, row, status, month, category);
    _setStatus(statuses, id, month, status, linked: linked, refunded: refunded);
  }

  void _deleteItem(Repository items, MonthlyStatusRepository statuses, String id) {
    final item = items.get(id);
    for (final row in statuses.forRecord(id)) {
      if (row['status'] == paid) _refundItem(item, row);
    }
    _writes.add(statuses.deleteForRecord(id));
    _delete(items, id);
  }

  List<Json> bills() => db.fixedSpends.all();
  Map<String, Json> billStatusesIn(String month) => db.monthlyBills.forMonth(month);

  static double monthlyCost(Object? amount, Object? tenure, Object? cycle, Object? lastPaid, String month) {
    if (tenure == 'Monthly') return toDouble(amount);
    final parts = RegExp(r'^(\d{4})-(\d\d?)-(\d\d?)$').firstMatch('${lastPaid ?? ''}');
    final every = _filled(cycle) && cycle != 0 ? _parseInt(cycle) : 1;
    if (parts == null || every == null) return 0;
    final [year, monthNo, day] = [for (var i = 1; i < 4; i++) int.parse(parts[i]!)];
    final last = DateTime(year, monthNo, day);
    if (last.month != monthNo || last.day != day) return 0;
    return monthKey(addDays(last, every)) == month ? toDouble(amount) : 0;
  }

  static double billCost(Json bill, String month) =>
      monthlyCost(bill['amount'], bill['tenure'] ?? 'Monthly', bill['cycle'] ?? 1, bill['last_paid'], month);

  Future<Json> saveBill(
    String month,
    String where,
    double amount,
    String source, {
    String tenure = 'Monthly',
    int cycle = 1,
    String lastPaid = '',
    String? id,
    bool? subscription,
    int? renewDay,
  }) => _do(() {
    final existing = id == null ? null : db.fixedSpends.get(id);
    final day = renewDay != null && renewDay >= 1 && renewDay <= 31 ? renewDay : null;
    cycle = tenure == 'Cyclic' && cycle != 0 ? cycle : 1;
    final bill = _save(db.fixedSpends, {
      'id': id ?? createId(),
      'where': where,
      'amount': amount,
      'source': source,
      'tenure': tenure,
      'cycle': cycle,
      'last_paid': lastPaid,
      'status': existing?['status'] ?? pending,
      'linked_spend_id': existing?['linked_spend_id'],
      'monthly_cost': monthlyCost(amount, tenure, cycle, lastPaid, month),
      if (subscription == true || existing?['subscription'] == true) 'subscription': subscription ?? true,
      if (renewDay != null && (day != null || existing?['renew_day'] != null)) 'renew_day': day,
    });
    _remember(source);
    return bill;
  });

  Future<void> setBillStatus(String id, String month, String status) =>
      _do(() => _setItemStatus(db.fixedSpends, db.monthlyBills, id, month, status, 'Fixed'));
  Future<void> deleteBill(String id) => _do(() => _deleteItem(db.fixedSpends, db.monthlyBills, id));

  List<Json> savings() => db.savings.all();
  Map<String, Json> savingStatusesIn(String month) => db.monthlySavings.forMonth(month);

  Future<Json?> saveSaving(
    String month,
    String title,
    double amount,
    String source, {
    String status = pending,
    String? id,
    double? goalAmount,
    String? goalDate,
    double? savedStart,
  }) => _do(() {
    title = title.trim();
    if (title.isEmpty) return null;
    final row = id == null ? null : savingStatusesIn(month)[id];
    final existing = id == null ? null : db.savings.get(id);
    final goal = goalAmount != null && goalAmount > 0;
    final goalMonth = goal && RegExp(r'^\d{4}-\d\d$').hasMatch(goalDate ?? '') ? goalDate : null;
    final saving = <String, dynamic>{
      'id': id ?? createId(),
      'title': title,
      'amount': amount,
      'source': source,
      'status': pending,
    };
    final (:linked, :refunded) = _settle(
      saving,
      row,
      status,
      month,
      savingCategory,
      before: id == null ? null : db.savings.get(id),
    );
    final saved = _save(db.savings, {
      ...saving,
      'linked_spend_id': linked,
      if (goalAmount != null && (goal || existing?['goal_amount'] != null)) ...{
        'goal_amount': goal ? goalAmount : null,
        'goal_date': goalMonth,
        'saved_start': goal ? max(0.0, savedStart ?? toDouble(existing?['saved_start'])) : null,
      },
    });
    if (status != (row?['status'] ?? pending)) {
      _setStatus(db.monthlySavings, '${saved['id']}', month, status, linked: linked, refunded: refunded);
    }
    _remember(source);
    return saved;
  });

  Future<void> setSavingStatus(String id, String month, String status) =>
      _do(() => _setItemStatus(db.savings, db.monthlySavings, id, month, status, savingCategory));
  Future<void> deleteSaving(String id) => _do(() => _deleteItem(db.savings, db.monthlySavings, id));

  ({String id, String name, String month, bool isBill})? paymentOf(String spendId) {
    for (final (items, statuses, name) in [
      (db.fixedSpends, db.monthlyBills, 'where'),
      (db.savings, db.monthlySavings, 'title'),
    ]) {
      for (final row in statuses.where({'linked_spend_id': spendId, 'status': paid})) {
        final id = '${row[statuses.refField]}', item = items.get(id);
        if (item == null) continue;
        return (id: id, name: '${item[name] ?? ''}', month: '${row['month']}', isBill: items == db.fixedSpends);
      }
    }
    return null;
  }

  static bool isOnce(Json transfer) => transfer['once'] == true;

  List<Json> transfers({String? month}) {
    final rows = [
      for (final t in db.transfers.all())
        if (month == null || !isOnce(t) || t['month'] == month) t,
    ];
    mergeSort(rows, compare: (a, b) => '${b['date'] ?? ''}'.compareTo('${a['date'] ?? ''}'));
    return rows;
  }

  Map<String, Json> transferStatusesIn(String month) => db.monthlyTransfers.forMonth(month);

  void _move(Json transfer, {bool back = false}) {
    final amount = toDouble(transfer['amount']) * (back ? -1 : 1);
    _adjust(transfer['from_acc'], -amount);
    _adjust(transfer['to_acc'], amount);
  }

  Future<String?> addTransfer(
    String month,
    String from,
    String to,
    double amount, {
    String note = '',
    String status = paid,
  }) => _do(() {
    if (amount <= 0) return 'Enter an amount above zero.';
    if (from == to) return 'Choose two different accounts.';
    if (to == 'Cash' && db.wallets.get(to) == null) {
      _save(db.wallets, {'id': to, 'balance': 0, 'kind': 'cash'});
    }
    final transfer = _save(db.transfers, {
      'id': createId(),
      'date': dateKey(clock()),
      'from_acc': from,
      'to_acc': to,
      'amount': amount,
      'note': note,
      'kind': kindOf(to) == 'cash' ? 'withdraw' : 'transfer',
    });
    if (status == paid) _move(transfer);
    _setStatus(db.monthlyTransfers, '${transfer['id']}', month, status);
    return null;
  });

  Future<String?> payCardBill(String card, String from, double amount, String month) => _do(() {
    if (amount <= 0) return 'Enter an amount above zero.';
    if (from == card) return 'Choose two different accounts.';
    final transfer = _save(db.transfers, {
      'id': createId(),
      'date': dateKey(clock()),
      'from_acc': from,
      'to_acc': card,
      'amount': amount,
      'note': '',
      'kind': cardPayment,
      'once': true,
      'month': month,
    });
    _move(transfer);
    _setStatus(db.monthlyTransfers, '${transfer['id']}', month, paid);
    return null;
  });

  Future<void> setTransferStatus(String id, String month, String status) => _do(() {
    final old = statusIn(transferStatusesIn(month), id), transfer = db.transfers.get(id);
    if (old == status || transfer == null) return;
    if (status == paid) {
      final to = transfer['to_acc'];
      if (_filled(to) && db.wallets.get('$to') == null) _save(db.wallets, {'id': to, 'balance': 0});
      _move(transfer);
    } else if (old == paid) {
      _move(transfer, back: true);
    }
    _setStatus(db.monthlyTransfers, id, month, status);
  });

  Future<void> deleteTransfer(String id) => _do(() {
    final transfer = db.transfers.get(id);
    if (transfer == null) return;
    for (final row in db.monthlyTransfers.forRecord(id)) {
      if (row['status'] == paid) _move(transfer, back: true);
    }
    _writes.add(db.monthlyTransfers.deleteForRecord(id));
    _delete(db.transfers, id);
  });

  List<Json> loans() => db.borrowing.all();
  Map<String, Json> emiStatusesIn(String month) => db.monthlyEmis.forMonth(month);
  static bool loanPaidOff(Json loan) => (_parseInt(loan['month_rem'] ?? '') ?? 1) <= 0;

  double? loanProgress(Json loan) {
    final most = db.monthlyEmis
        .forRecord('${loan['id']}')
        .where((r) => r['applied'] == true)
        .fold(0.0, (most, r) => max(most, toDouble(r['prev_amount_rem'])));
    return most <= 0 ? null : (1 - toDouble(loan['amount_rem']) / most).clamp(0, 1);
  }

  Future<Json?> saveLoan(
    String where,
    double amountLeft,
    int monthsLeft,
    double monthlyPay,
    String source, {
    String? id,
  }) => _do(() {
    where = where.trim();
    if (where.isEmpty) return null;
    final loan = _save(db.borrowing, {
      'id': id ?? createId(),
      'where': where,
      'amount_rem': amountLeft,
      'month_rem': monthsLeft,
      'monthly_pay': monthlyPay,
      'source': source,
    });
    _remember(source);
    return loan;
  });

  Future<void> setEmiStatus(String id, String month, String status) => _do(() => _setEmi(id, month, status));

  void _setEmi(String id, String month, String status, {bool auto = false}) {
    final row = emiStatusesIn(month)[id] ?? const {}, loan = db.borrowing.get(id);
    final old = row['status'] ?? pending;
    if (old == status || loan == null) return;
    final pay = toDouble(loan['monthly_pay']);
    final amount = toDouble(loan['amount_rem']), months = _int(loan['month_rem']);
    var extra = const <String, dynamic>{}, paidWith = const <String, dynamic>{'paid_amount': null, 'paid_from': null};
    if (status == paid) {
      _adjust(loan['source'], -pay);
      paidWith = {'paid_amount': pay, 'paid_from': loan['source']};
      if (row['applied'] != true) {
        final amountLeft = max(0.0, amount - pay), monthsLeft = max(0, months - 1);
        extra = {
          'applied': true,
          'applied_amount': amount - amountLeft,
          'applied_months': months - monthsLeft,
          'prev_amount_rem': amount,
          'prev_month_rem': months,
        };
        _save(db.borrowing, {...loan, 'amount_rem': amountLeft, 'month_rem': monthsLeft});
      }
    } else if (old == paid) {
      _refundEmi(loan, row);
      if (row['applied'] == true) {
        _save(db.borrowing, {
          ...loan,
          'amount_rem': amount + toDouble(row['applied_amount']),
          'month_rem': months + _int(row['applied_months']),
        });
        extra = {'applied': false};
      }
    }
    _setStatus(db.monthlyEmis, id, month, status, extra: {...extra, ...paidWith, if (auto) 'auto': true});
  }

  static double _cents(double value) => (value * 100).roundToDouble() / 100;

  static ({double monthly, double total, double interest}) emiPlan(double principal, int months, double rate) {
    final r = rate / 12 / 100, n = max(1, months);
    final emi = r == 0 ? principal / n : principal * r * pow(1 + r, n) / (pow(1 + r, n) - 1);
    final monthly = _cents(emi), total = _cents(monthly * n);
    return (monthly: monthly, total: total, interest: _cents(total - principal));
  }

  static double minimumDue(double owed) => owed <= 0 ? 0 : min(owed, max(200, (owed * .05).ceilToDouble()));

  static bool isCardEmi(Json loan) => loan['card_emi'] == true;

  static bool emiStarted(Json loan, String month) {
    final start = '${loan['start_month'] ?? ''}';
    return !isCardEmi(loan) || start.isEmpty || month.compareTo(start) >= 0;
  }

  String emiStartMonth(String card, String day) {
    final date = DateTime.parse(day), bill = nextDate(db.wallets.get(card)?['bill_day'], date);
    return bill == null ? monthKey(DateTime(date.year, date.month + 1)) : monthKey(bill);
  }

  String? _emiProblem(double amount, int months, double rate, double fee) => amount <= 0
      ? 'Enter an amount above zero.'
      : months < 1 || months > 60
      ? 'Choose 1 to 60 months.'
      : rate < 0 || rate > 100
      ? 'Enter an interest rate from 0 to 100.'
      : fee < 0
      ? 'The fee can\'t be below zero.'
      : null;

  Json _startEmi(Json spend, int months, double rate, double fee) {
    final id = '${spend['id']}', card = '${spend['source']}', amount = toDouble(spend['amount']);
    final plan = emiPlan(amount, months, rate), name = '${spend['where'] ?? ''}'.trim();
    final loan = _save(db.borrowing, {
      'id': '${id}_emi',
      'where': '$name (EMI)',
      'amount_rem': plan.total,
      'month_rem': months,
      'monthly_pay': plan.monthly,
      'source': card,
      'card_emi': true,
      'principal': amount,
      'rate': rate,
      'tenure': months,
      'start_month': emiStartMonth(card, '${spend['date']}'),
      'fee': fee,
      'spend_id': id,
    });
    _save(db.spends, {...spend, 'no_debit': true, 'emi_id': loan['id']});
    if (fee > 0) {
      final charge = _save(db.spends, {
        'id': '${id}_fee',
        'date': spend['date'],
        'where': '$name EMI processing fee',
        'amount': fee,
        'source': card,
        'category': 'General',
      });
      if (_debits(charge)) _adjust(card, -fee);
    }
    _remember(card);
    return loan;
  }

  Future<String?> addCardEmi(
    String day,
    String where,
    double amount,
    String card, {
    String category = 'General',
    required int months,
    double rate = 0,
    double fee = 0,
  }) => _do(() {
    where = where.trim();
    if (where.isEmpty) where = category;
    if (kindOf(card) != 'card') return 'Choose a credit card.';
    final problem = _emiProblem(amount, months, rate, fee);
    if (problem != null) return problem;
    final month = _month(day), before = categorySpent(category, month);
    final spend = _save(db.spends, {..._newSpend(day, where, amount, card, category), 'no_debit': true});
    _startEmi(spend, months, rate, fee);
    if (category != lastCategory) _writes.add(db.setSetting(_lastCategoryKey, category));
    _checkLimit(category, month, before);
    return null;
  });

  bool canConvertToEmi(Json spend) =>
      kindOf('${spend['source'] ?? ''}') == 'card' &&
      !_filled(spend['emi_id']) &&
      _debits(spend) &&
      paymentOf('${spend['id']}') == null;

  Future<String?> convertToEmi(String spendId, {required int months, double rate = 0, double fee = 0}) => _do(() {
    final spend = db.spends.get(spendId);
    if (spend == null || !canConvertToEmi(spend)) return 'Only a card expense that isn\'t on EMI yet can be converted.';
    final problem = _emiProblem(toDouble(spend['amount']), months, rate, fee);
    if (problem != null) return problem;
    _adjust(spend['source'], toDouble(spend['amount']));
    _startEmi(spend, months, rate, fee);
    return null;
  });

  DateTime _billMoment(String card, String month) {
    final date = DateTime.parse('$month-01'), day = _parseInt(db.wallets.get(card)?['bill_day'] ?? '');
    final last = DateTime(date.year, date.month + 1, 0).day;
    return DateTime(date.year, date.month, day == null || day < 1 ? 1 : min(day, last));
  }

  Iterable<(Json, String)> _dueInstalments(DateTime now) sync* {
    final current = monthKey(now);
    for (final loan in loans()) {
      if (!isCardEmi(loan) || loanPaidOff(loan)) continue;
      final start = '${loan['start_month'] ?? ''}';
      if (!RegExp(r'^\d{4}-\d\d$').hasMatch(start)) continue;
      for (var month = start; month.compareTo(current) <= 0; month = shiftMonth(month, 1)) {
        final status = '${emiStatusesIn(month)['${loan['id']}']?['status'] ?? pending}';
        if (status == paid || status == emiStatuses.last) continue;
        if (now.isBefore(_billMoment('${loan['source']}', month))) break;
        yield (loan, month);
      }
    }
  }

  Future<int> chargeCardEmis() => _do(() {
    var charged = 0;
    for (final (loan, month) in _dueInstalments(clock()).toList()) {
      final fresh = db.borrowing.get('${loan['id']}');
      if (fresh == null || loanPaidOff(fresh)) continue;
      _setEmi('${loan['id']}', month, paid, auto: true);
      charged++;
    }
    return charged;
  });

  DateTime? nextCardEmiMoment() {
    final now = clock();
    DateTime? next;
    for (final loan in loans()) {
      if (!isCardEmi(loan) || loanPaidOff(loan)) continue;
      final start = '${loan['start_month'] ?? ''}';
      if (!RegExp(r'^\d{4}-\d\d$').hasMatch(start)) continue;
      var month = monthKey(now).compareTo(start) < 0 ? start : monthKey(now);
      var at = _billMoment('${loan['source']}', month);
      if (!at.isAfter(now)) at = _billMoment('${loan['source']}', month = shiftMonth(month, 1));
      if (next == null || at.isBefore(next)) next = at;
    }
    return next;
  }

  void _refundEmi(Json loan, Json row) {
    final known = row['paid_amount'] != null;
    _adjust(known ? row['paid_from'] : loan['source'], toDouble(known ? row['paid_amount'] : loan['monthly_pay']));
  }

  Future<void> deleteLoan(String id) => _do(() {
    final loan = db.borrowing.get(id);
    if (loan == null) return;
    final paidRows = [
      for (final row in db.monthlyEmis.forRecord(id))
        if (row['status'] == paid) row,
    ];
    for (final row in paidRows) {
      _refundEmi(loan, row);
    }
    final applied = paidRows.where((row) => row['applied'] == true);
    if (applied.isNotEmpty) {
      _save(db.borrowing, {
        ...loan,
        'amount_rem': toDouble(loan['amount_rem']) + _sum(applied, 'applied_amount'),
        'month_rem': _int(loan['month_rem']) + applied.fold(0, (sum, row) => sum + _int(row['applied_months'])),
      });
    }
    _writes.add(db.monthlyEmis.deleteForRecord(id));
    _delete(db.borrowing, id);
  });

  List<Json> given({String? month}) => [
    for (final g in db.givenMoney.all())
      if (month == null || _givenIn(g, month)) g,
  ];

  static bool _givenIn(Json entry, String month) {
    final created = _month(entry['date']);
    if (entry['status'] != returned) return created.compareTo(month) <= 0;
    final settled = '${entry['settled_month'] ?? ''}';
    return settled.isNotEmpty ? settled == month : created.isEmpty || created == month;
  }

  static double outstanding(Json entry) =>
      entry['status'] == returned ? 0 : max(0, toDouble(entry['amount']) - toDouble(entry['returned']));

  Future<Json?> saveGiven(
    String month,
    String person,
    double amount,
    double back,
    String purpose,
    String source, {
    String status = pending,
    String? id,
  }) => _do(() {
    person = person.trim();
    if (person.isEmpty) return null;
    final existing = id == null ? null : db.givenMoney.get(id);
    if (back >= amount && amount > 0 && status != returned) (status, back) = (returned, amount);
    final settled = existing?['settled_month'], date = existing?['date'];
    final entry = _save(db.givenMoney, {
      'id': id ?? createId(),
      'person': person,
      'amount': amount,
      'returned': back,
      'purpose': purpose,
      'source': source,
      'status': status,
      'date': _filled(date) ? date : dateKey(clock()),
      'settled_month': status != returned ? null : (_filled(settled) ? settled : month),
    });
    _settleSplit(existing, entry);
    _remember(source);
    return entry;
  });

  static double _unreturned(Json? entry) =>
      entry == null || !_filled(entry['split_id']) ? 0 : toDouble(entry['amount']) - toDouble(entry['returned']);

  void _settleSplit(Json? before, Json? after) {
    if (_unreturned(before) != 0) _adjust(before!['source'], _unreturned(before));
    if (_unreturned(after) != 0) _adjust(after!['source'], -_unreturned(after));
  }

  Future<void> setGivenStatus(String id, String month, String status) => _do(() {
    final entry = db.givenMoney.get(id);
    if (entry == null || entry['status'] == status) return;
    final saved = _save(db.givenMoney, {
      ...entry,
      'status': status,
      if (status == returned) 'returned': toDouble(entry['amount']),
      if (status == pending && _filled(entry['split_id'])) 'returned': 0.0,
      'settled_month': status == returned ? month : null,
    });
    _settleSplit(entry, saved);
  });

  Future<String?> splitBill(
    String day,
    String title,
    String source,
    String category,
    double mine,
    Map<String, double> friends,
  ) => _do(() {
    title = title.trim();
    if (title.isEmpty) return 'Give the bill a name.';
    final people = {
      for (final e in friends.entries)
        if (e.key.trim().isNotEmpty) e.key.trim(): e.value,
    };
    if (people.isEmpty) return 'Add at least one person to split with.';
    if (mine < 0 || people.values.any((share) => share <= 0)) return 'Every share must be above zero.';
    final splitId = createId(), month = _month(day), before = categorySpent(category, month);
    if (mine > 0) {
      final spend = _save(db.spends, {..._newSpend(day, title, mine, source, category), 'split_id': splitId});
      if (_debits(spend)) _adjust(source, -mine);
    }
    for (final e in people.entries) {
      _save(db.givenMoney, {
        'id': createId(),
        'person': e.key,
        'amount': e.value,
        'returned': 0.0,
        'purpose': '$title (split)',
        'source': source,
        'status': pending,
        'date': day,
        'settled_month': null,
        'split_id': splitId,
        'split_title': title,
      });
      if (source != noAccount) _adjust(source, -e.value);
    }
    _remember(source);
    if (mine > 0) _checkLimit(category, month, before);
    return null;
  });

  List<String> givenNames() {
    final names = <String, String>{};
    for (final g in db.givenMoney.all()) {
      final name = '${g['person'] ?? ''}'.trim();
      if (name.isNotEmpty) names.putIfAbsent(name.toLowerCase(), () => name);
    }
    return names.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Future<void> deleteGiven(String id) => _do(() {
    _settleSplit(db.givenMoney.get(id), null);
    _delete(db.givenMoney, id);
  });

  Json overview(String month) {
    final first = DateTime.parse('$month-01'), now = clock();
    final isCurrent = month == monthKey(now);
    final daysInMonth = DateTime(first.year, first.month + 1, 0).day;

    final categories = {for (final c in allCategories) c: 0.0};
    final daily = <int, double>{}, accounts = <String, double>{};
    final weekly = {for (var week = 1; week <= 5; week++) week: 0.0};
    var total = 0.0, most = 0.0, extrasCount = 0;
    for (final s in spends(month: month)) {
      final amount = toDouble(s['amount']), category = '${s['category'] ?? 'General'}';
      total += amount;
      most = max(most, amount);
      categories[category] = (categories[category] ?? 0) + amount;
      if (category != savingCategory) {
        final day = int.tryParse('${s['date']}'.split('-').elementAtOrNull(2) ?? '') ?? 1;
        daily[day] = (daily[day] ?? 0) + amount;
        final week = min((day - 1) ~/ 7 + 1, 5);
        weekly[week] = weekly[week]! + amount;
      }
      final account = (_filled(s['source']) ? '${s['source']}' : 'Unknown').toUpperCase();
      accounts[account] = (accounts[account] ?? 0) + amount;
      if (category == extrasCategory) extrasCount++;
    }

    final saved = categories[savingCategory]!, spent = total - saved, salary = this.salary;
    String? top;
    categories.forEach((category, amount) {
      if (category != savingCategory && amount > (categories[top] ?? 0)) top = category;
    });
    final fixed = categories['Fixed']! + categories['EMI']!;
    final dailyAverage = (spent - fixed) / (isCurrent ? now.day : daysInMonth);
    final largest = largestAccount();

    Json rule(int percent, double actual) {
      final target = salary * percent / 100;
      return {
        'pct': percent,
        'target': target,
        'actual': actual,
        'ratio': target > 0 ? min(1.0, actual / target) : 0.0,
        'over': actual > target,
      };
    }

    double spentOn(List<String> names) => names.fold(0, (sum, c) => sum + categories[c]!);
    return {
      'month': month,
      'is_current': isCurrent,
      'today': now.day,
      'days_in_month': daysInMonth,
      'salary': salary,
      'spent': spent,
      'total_usage': total,
      'saved': saved,
      'liquid': liquidBalance(),
      'largest_account': largest == null ? null : {'name': largest['id'], 'balance': toDouble(largest['balance'])},
      'limits': _limitEntries(categories),
      'extras': categories[extrasCategory],
      'extras_count': extrasCount,
      'categories': {
        for (final e in categories.entries)
          if (e.value > 0) e.key: e.value,
      },
      'daily': daily,
      'weekly': weekly,
      'accounts': accounts,
      'top_category': top,
      'max_spend': most,
      'daily_avg': dailyAverage,
      'projected': dailyAverage * daysInMonth + fixed,
      'budget_used': salary > 0 ? spent / salary * 100 : 0.0,
      'savings_ratio': salary > 0 ? saved / salary * 100 : 0.0,
      'rule': {
        'needs': rule(50, spentOn(needsCategories)),
        'wants': rule(30, spentOn(wantsCategories)),
        'savings': rule(20, saved),
      },
    };
  }

  Json plan(String month) {
    final fixed = bills().fold(0.0, (sum, b) => sum + billCost(b, month));
    final savings = _sum(this.savings()),
        emis = _sum(loans().where((l) => !loanPaidOff(l) && emiStarted(l, month)), 'monthly_pay');
    final salary = this.salary, core = fixed + savings + emis;
    return {
      'salary': salary,
      'fixed': fixed,
      'savings': savings,
      'emis': emis,
      'core': core,
      'remaining': salary - core,
      'extras': _sum(spends(month: month).where((s) => s['category'] == extrasCategory)),
      'balance': totalBalance(),
    };
  }
}
