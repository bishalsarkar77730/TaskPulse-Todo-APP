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

  Future<Json?> saveWallet(String name, double balance, {String? original, String? kind}) => _do(() {
    name = name.trim();
    if (name.isEmpty) return null;
    final renamed = original != null && original.isNotEmpty && original != name;
    final existing = db.wallets.get(name), source = renamed ? db.wallets.get(original) : null;
    if (existing != null && renamed) return null;
    final record = existing ?? {...?source, 'id': name};
    record['balance'] = balance;
    if (kind != null) record['kind'] = accountKinds.contains(kind) ? kind : accountKind({'id': name});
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
      'state': ratio > 1 ? 'over' : (ratio >= .8 ? 'warning' : 'ok'),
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
  }) => _do(() {
    final existing = id == null ? null : db.fixedSpends.get(id);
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
  }) => _do(() {
    title = title.trim();
    if (title.isEmpty) return null;
    final row = id == null ? null : savingStatusesIn(month)[id];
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
    final saved = _save(db.savings, {...saving, 'linked_spend_id': linked});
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

  List<Json> transfers() {
    final rows = db.transfers.all();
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

  Future<void> setEmiStatus(String id, String month, String status) => _do(() {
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
    _setStatus(db.monthlyEmis, id, month, status, extra: {...extra, ...paidWith});
  });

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
    _remember(source);
    return entry;
  });

  Future<void> setGivenStatus(String id, String month, String status) => _do(() {
    final entry = db.givenMoney.get(id);
    if (entry == null || entry['status'] == status) return;
    _save(db.givenMoney, {
      ...entry,
      'status': status,
      if (status == returned) 'returned': toDouble(entry['amount']),
      'settled_month': status == returned ? month : null,
    });
  });

  Future<void> deleteGiven(String id) => _do(() => _delete(db.givenMoney, id));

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
    final savings = _sum(this.savings()), emis = _sum(loans().whereNot(loanPaidOff), 'monthly_pay');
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
