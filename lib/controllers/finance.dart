/// Money: expenses, accounts, bills, savings, transfers, loans, money lent and
/// the monthly budget. A port of soft/taskpulse/controllers/finance.py: the two
/// must store exactly the same records and move balances in the same way
/// (test/finance_test.dart compares them).
///
/// * An expense debits its account, unless its category is `Extras`, its
///   account is `N/A` or it is marked `no_debit` (imported statements).
///   Editing refunds the old amount and debits the new; deleting refunds.
/// * Marking a bill or saving `Paid` for a month debits its account and adds a
///   linked `BILL: ...` expense; leaving `Paid` reverses both.
/// * Transfers move money only in the months marked `Paid`.
/// * An EMI marked `Paid` debits its payment and counts the loan down, once
///   per month; the month's row remembers what was applied, to undo exactly that.
/// * Deleting a bill, saving, transfer or EMI reverses every month it was paid.
/// * Money lent is a record only; it never touches balances.
library;

import 'dart:math';

import 'package:collection/collection.dart';

import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';

const extrasCategory = 'Extras', savingCategory = 'Saving';
const everydayCategories = [
  'General', 'Food', 'Groceries', 'Shopping', 'Travel', 'Health', 'Entertainment', 'Education', //
  'Subscriptions', 'Gifts', extrasCategory,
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

const _lastAccountKey = 'finance_last_account', _budgetAlertsKey = 'finance_budget_alerts';

String shiftMonth(String month, int by) {
  final date = DateTime.parse('$month-01');
  return monthKey(DateTime(date.year, date.month + by));
}

int? _parseInt(Object? value) => value is num ? value.toInt() : int.tryParse('$value'.trim());
int _int(Object? value) => _parseInt(value) ?? 0;
double _sum(Iterable<Json> records, [String field = 'amount']) =>
    records.fold(0, (total, r) => total + toDouble(r[field]));
bool _filled(Object? value) => value != null && value != '';

/// Methods that change something do all of it before returning, so nothing can
/// come in between; the future completes when it is saved on the phone.
class FinanceController {
  FinanceController(this.db, {this.onLimitExceeded, this.clock = DateTime.now, this.createId = newId});

  final AppDatabase db;

  /// Called when an expense takes a category past its monthly limit, with a
  /// [budgetStatus] entry plus `month`. Only while budget alerts are on.
  final void Function(Json entry)? onLimitExceeded;
  final DateTime Function() clock; // replaced in tests, like createId
  final String Function() createId;

  String get currentMonth => monthKey(clock());

  // ── saving ───────────────────────────────────────────────────────────

  final _writes = <Future<void>>[];

  Future<T> _do<T>(T Function() change) {
    try {
      final result = change();
      return Future.wait([..._writes]).then((_) => result);
    } finally {
      _writes.clear();
    }
  }

  /// Saves the given fields; others that are already stored stay, as on the desktop.
  Json _save(Repository repo, Json record) {
    final merged = {...?repo.get('${record['id']}'), ...record};
    _writes.add(repo.save(merged));
    return merged;
  }

  void _delete(Repository repo, String id) {
    final record = repo.get(id);
    if (record == null) return;
    // Not repo.delete(): it waits for the trash first.
    if (repo.trashType != null) _writes.add(db.trash.add(repo.trashType!, record, repo.label?.call(record) ?? ''));
    _writes.add(db.erase(repo.name, [id]));
  }

  Json _setStatus(MonthlyStatusRepository repo, String ref, String month, String status,
          {Object? linked, Json extra = const {}}) =>
      _save(repo, {
        'id': '${ref}_$month',
        repo.refField: ref,
        'month': month,
        'status': status,
        if (repo.linksSpend) 'linked_spend_id': linked,
        ...extra,
      });

  // ── accounts ─────────────────────────────────────────────────────────

  List<Json> wallets() => db.wallets.all();
  List<String> walletNames() => [for (final w in wallets()) '${w['id']}'];
  double balanceOf(String name) => toDouble(db.wallets.get(name)?['balance']);
  double totalBalance() => _sum(wallets(), 'balance');
  double liquidBalance() => _sum(wallets().where((w) => liquidKinds.contains(accountKind(w))), 'balance');
  Json? largestAccount() => maxBy(wallets(), (w) => toDouble(w['balance']));

  /// Records without a kind are older: cash if named so, else bank.
  static String accountKind(Json wallet) {
    final kind = '${wallet['kind'] ?? ''}'.toLowerCase();
    if (accountKinds.contains(kind)) return kind;
    return '${wallet['id'] ?? ''}'.toLowerCase().contains('cash') ? 'cash' : 'bank';
  }

  String? kindOf(String name) {
    final wallet = db.wallets.get(name);
    return wallet == null ? null : accountKind(wallet);
  }

  /// Reads the current balance, then changes it. Unknown accounts are ignored.
  void _adjust(Object? name, double by) {
    if (!_filled(name)) return;
    final wallet = db.wallets.get('$name');
    if (wallet != null) _save(db.wallets, wallet..['balance'] = toDouble(wallet['balance']) + by);
  }

  /// Accounts are keyed by name: renaming moves the record.
  Future<Json?> saveWallet(String name, double balance, {String? original, String? kind}) => _do(() {
        name = name.trim();
        if (name.isEmpty) return null;
        final renamed = original != null && original.isNotEmpty && original != name;
        final record = db.wallets.get(name) ?? {...?(renamed ? db.wallets.get(original) : null), 'id': name};
        record['balance'] = balance;
        if (kind != null) record['kind'] = accountKinds.contains(kind) ? kind : accountKind({'id': name});
        final saved = _save(db.wallets, record);
        if (renamed) {
          _delete(db.wallets, original);
          if (lastAccount == original) _remember(name);
        }
        return saved;
      });

  Future<void> deleteWallet(String name) => _do(() => _delete(db.wallets, name));

  String? cashAccount() => wallets().firstWhereOrNull((w) => accountKind(w) == 'cash')?['id'] as String?;

  /// Every account, plus a "Cash" one to create on the first withdrawal.
  List<String> transferDestinations() {
    final names = walletNames();
    return [...names, if (cashAccount() == null && !names.contains('Cash')) 'Cash'];
  }

  String? get lastAccount => db.setting(_lastAccountKey) as String?;

  void _remember(String? name) {
    if (_filled(name) && name != noAccount && name != lastAccount && db.wallets.get(name!) != null) {
      _writes.add(db.setSetting(_lastAccountKey, name));
    }
  }

  /// The account last used, else the first one, else none.
  String defaultAccount() {
    final names = walletNames();
    return names.contains(lastAccount) ? lastAccount! : names.firstOrNull ?? noAccount;
  }

  List<String> accountChoices() {
    final names = walletNames();
    return names.isEmpty ? [noAccount] : names;
  }

  // ── expenses ─────────────────────────────────────────────────────────

  List<Json> spends({String? month, String? day}) {
    if (day != null) return db.spends.where({'date': day});
    final rows = db.spends.all();
    return month == null ? rows : rows.where((s) => '${s['date'] ?? ''}'.startsWith(month)).toList();
  }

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
        _checkLimit(category, month, before);
        return spend;
      });

  /// Something unplanned: recorded, never debited.
  Future<Json?> addExtra(String where, double amount, String source, {String? day}) => _do(() {
        where = where.trim();
        if (where.isEmpty) return null;
        final spend = _newSpend(day ?? dateKey(clock()), where, amount, source, extrasCategory);
        _remember(source);
        return spend;
      });

  /// [day] can only be changed on the phone; the desktop form has no date.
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
        if (_debits(spend)) _adjust(spend['source'], toDouble(spend['amount']));
        _delete(db.spends, id);
      });

  /// Reverses [deleteSpend]: takes the expense out of Recently deleted and
  /// debits its account again. (Restoring it there doesn't debit, as on the desktop.)
  Future<bool> undoDeleteSpend(String id) => _do(() {
        final item = db.trash.all().firstWhereOrNull((t) => t['type'] == 'spend' && (t['payload'] as Map)['id'] == id);
        if (item == null || db.spends.get(id) != null) return false;
        final spend = _save(db.spends, Json.from(item['payload'] as Map));
        if (_debits(spend)) _adjust(spend['source'], -toDouble(spend['amount']));
        _writes.add(db.trash.remove('${item['id']}'));
        return true;
      });

  // ── budget and limits ────────────────────────────────────────────────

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

  /// Monthly limit per category; categories without one are absent.
  Map<String, double> categoryLimits() => {
        for (final e in (budget()['category_limits'] as Map? ?? const {}).entries)
          if (toDouble(e.value) > 0) '${e.key}': toDouble(e.value)
      };

  /// Zero or null removes a limit.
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
      'category': category, 'spent': spent, 'limit': limit, 'ratio': ratio, 'remaining': limit - spent, //
      'state': ratio > 1 ? 'over' : (ratio >= .8 ? 'warning' : 'ok'),
    };
  }

  /// One entry per limited category, most used first.
  List<Json> budgetStatus(String month) {
    final spent = <String, double>{};
    for (final s in spends(month: month)) {
      final category = '${s['category'] ?? 'General'}';
      spent[category] = (spent[category] ?? 0) + toDouble(s['amount']);
    }
    return _limitEntries(spent);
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

  // ── months ───────────────────────────────────────────────────────────

  /// Until salary day it is still last month's budget.
  String activeMonth() {
    final now = clock();
    return now.day >= salaryDate ? monthKey(now) : shiftMonth(monthKey(now), -1);
  }

  /// Creates the status rows of a month the first time it is opened. In the
  /// active month bills and savings start with the status stored on the record
  /// (version 1 kept it there); everything else starts as pending.
  Future<void> ensureMonth(String month) => _do(() {
        if (db.isMonthInitialized(month)) return;
        final active = month == activeMonth();
        void seed(Repository items, MonthlyStatusRepository statuses) {
          final rows = statuses.forMonth(month), carry = active && statuses.linksSpend;
          for (final item in items.all()) {
            if (rows.containsKey('${item['id']}')) continue;
            _setStatus(statuses, '${item['id']}', month, carry ? '${item['status'] ?? pending}' : pending,
                linked: carry ? item['linked_spend_id'] : null);
          }
        }

        seed(db.fixedSpends, db.monthlyBills);
        seed(db.savings, db.monthlySavings);
        seed(db.transfers, db.monthlyTransfers);
        seed(db.borrowing, db.monthlyEmis);
        _writes.add(db.markMonthInitialized(month));
      });

  static String statusIn(Map<String, Json> rows, Object? id) => '${rows['$id']?['status'] ?? pending}';

  /// Debits or refunds the account and adds or removes the linked expense.
  /// Returns the id of the linked expense from now on.
  Object? _settle(Json item, Object? linked, String status, String old, String month, String category) {
    final source = _filled(item['source']) ? '${item['source']}' : noAccount;
    final amount = toDouble(item['amount']);
    if (status == paid && old != paid) {
      _adjust(source, -amount);
      final day = month == currentMonth ? dateKey(clock()) : '$month-01';
      final name = item['where'] ?? item['title'] ?? 'Financial entry';
      return _newSpend(day, 'BILL: $name', amount, source, category)['id'];
    }
    if (status != paid && old == paid) {
      _adjust(source, amount);
      if (_filled(linked)) _delete(db.spends, '$linked');
      return null;
    }
    return linked;
  }

  void _setItemStatus(
      Repository items, MonthlyStatusRepository statuses, String id, String month, String status, String category) {
    final row = statuses.forMonth(month)[id], old = '${row?['status'] ?? pending}';
    final item = items.get(id);
    if (old == status || item == null) return;
    final linked = _settle(item, row?['linked_spend_id'], status, old, month, category);
    _setStatus(statuses, id, month, status, linked: linked);
  }

  void _deleteItem(Repository items, MonthlyStatusRepository statuses, String id) {
    for (final row in statuses.forRecord(id)) {
      if (row['status'] != paid || !_filled(row['linked_spend_id'])) continue;
      final spend = db.spends.get('${row['linked_spend_id']}');
      if (spend == null) continue;
      _adjust(spend['source'], toDouble(spend['amount']));
      _delete(db.spends, '${spend['id']}');
    }
    _writes.add(statuses.deleteForRecord(id));
    _delete(items, id);
  }

  // ── bills ────────────────────────────────────────────────────────────

  List<Json> bills() => db.fixedSpends.all();
  Map<String, Json> billStatusesIn(String month) => db.monthlyBills.forMonth(month);

  /// Monthly bills always count; cyclic ones only in the month they are next due.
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

  Future<Json> saveBill(String month, String where, double amount, String source,
          {String tenure = 'Monthly', int cycle = 1, String lastPaid = '', String? id}) =>
      _do(() {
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
        if (!billStatusesIn(month).containsKey(bill['id'])) {
          _setStatus(db.monthlyBills, '${bill['id']}', month, '${bill['status']}');
        }
        return bill;
      });

  Future<void> setBillStatus(String id, String month, String status) =>
      _do(() => _setItemStatus(db.fixedSpends, db.monthlyBills, id, month, status, 'Fixed'));
  Future<void> deleteBill(String id) => _do(() => _deleteItem(db.fixedSpends, db.monthlyBills, id));

  // ── savings ──────────────────────────────────────────────────────────

  List<Json> savings() => db.savings.all();
  Map<String, Json> savingStatusesIn(String month) => db.monthlySavings.forMonth(month);

  Future<Json?> saveSaving(String month, String title, double amount, String source,
          {String status = pending, String? id}) =>
      _do(() {
        title = title.trim();
        if (title.isEmpty) return null;
        final row = id == null ? null : savingStatusesIn(month)[id];
        final old = '${(id == null ? null : row ?? db.savings.get(id))?['status'] ?? pending}';
        final saving = <String, dynamic>{
          'id': id ?? createId(),
          'title': title,
          'amount': amount,
          'source': source,
          'status': pending, // the month's row has the real one
        };
        final linked = _settle(saving, row?['linked_spend_id'], status, old, month, savingCategory);
        final saved = _save(db.savings, {...saving, 'linked_spend_id': linked});
        _setStatus(db.monthlySavings, '${saved['id']}', month, status, linked: linked);
        _remember(source);
        return saved;
      });

  Future<void> setSavingStatus(String id, String month, String status) =>
      _do(() => _setItemStatus(db.savings, db.monthlySavings, id, month, status, savingCategory));
  Future<void> deleteSaving(String id) => _do(() => _deleteItem(db.savings, db.monthlySavings, id));

  /// The bill or saving whose payment added this expense. Deleting only the
  /// expense would refund it once more when the bill is set back to pending.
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

  // ── transfers ────────────────────────────────────────────────────────

  /// Newest first.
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

  /// A transfer repeats every month and moves money in those marked paid.
  /// Returns what is wrong, or null when it was added.
  Future<String?> addTransfer(String month, String from, String to, double amount,
          {String note = '', String status = paid}) =>
      _do(() {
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

  // ── loans ────────────────────────────────────────────────────────────

  List<Json> loans() => db.borrowing.all();
  Map<String, Json> emiStatusesIn(String month) => db.monthlyEmis.forMonth(month);

  /// No months left. Records without a month count never are.
  static bool loanPaidOff(Json loan) => (_parseInt(loan['month_rem'] ?? '') ?? 1) <= 0;

  /// Share paid since the first payment that was counted, or null without one.
  double? loanProgress(Json loan) {
    final most = db.monthlyEmis
        .forRecord('${loan['id']}')
        .where((r) => r['applied'] == true)
        .fold(0.0, (most, r) => max(most, toDouble(r['prev_amount_rem'])));
    return most <= 0 ? null : (1 - toDouble(loan['amount_rem']) / most).clamp(0, 1);
  }

  Future<Json?> saveLoan(String where, double amountLeft, int monthsLeft, double monthlyPay, String source,
          {String? id}) =>
      _do(() {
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
        var extra = const <String, dynamic>{}; // fields already on the row stay
        if (status == paid) {
          _adjust(loan['source'], -pay);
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
          _adjust(loan['source'], pay);
          if (row['applied'] == true) {
            _save(db.borrowing, {
              ...loan,
              'amount_rem': amount + toDouble(row['applied_amount']),
              'month_rem': months + _int(row['applied_months']),
            });
            extra = {'applied': false};
          }
        }
        _setStatus(db.monthlyEmis, id, month, status, extra: extra);
      });

  Future<void> deleteLoan(String id) => _do(() {
        final loan = db.borrowing.get(id);
        if (loan == null) return;
        for (final row in db.monthlyEmis.forRecord(id)) {
          if (row['status'] == paid) _adjust(loan['source'], toDouble(loan['monthly_pay']));
        }
        _writes.add(db.monthlyEmis.deleteForRecord(id));
        _delete(db.borrowing, id);
      });

  // ── money lent ───────────────────────────────────────────────────────

  /// In a month: what was still owed from its creation on, and what was
  /// returned in that very month.
  List<Json> given({String? month}) => [
        for (final g in db.givenMoney.all())
          if (month == null || _givenIn(g, month)) g
      ];

  static bool _givenIn(Json entry, String month) {
    final created = _month(entry['date']);
    if (entry['status'] != returned) return created.compareTo(month) <= 0;
    final settled = '${entry['settled_month'] ?? ''}';
    return settled.isNotEmpty ? settled == month : created.isEmpty || created == month;
  }

  static double outstanding(Json entry) =>
      entry['status'] == returned ? 0 : max(0, toDouble(entry['amount']) - toDouble(entry['returned']));

  Future<Json?> saveGiven(String month, String person, double amount, double back, String purpose, String source,
          {String status = pending, String? id}) =>
      _do(() {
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

  // ── derived numbers ──────────────────────────────────────────────────

  /// Per date: regular spending and extras.
  Map<String, (double, double)> dayTotals(String month) {
    final totals = <String, (double, double)>{};
    for (final s in spends(month: month)) {
      final day = '${s['date'] ?? ''}', amount = toDouble(s['amount']);
      final (regular, extras) = totals[day] ?? (0.0, 0.0);
      totals[day] = s['category'] == extrasCategory ? (regular, extras + amount) : (regular + amount, extras);
    }
    return totals;
  }

  /// Regular spending against the salary, with extras kept apart.
  Json monthProgress(String month) {
    final rows = spends(month: month), salary = this.salary;
    final regular = _sum(rows.where((s) => s['category'] != extrasCategory));
    return {
      'regular': regular,
      'extras': _sum(rows.where((s) => s['category'] == extrasCategory)),
      'salary': salary,
      'over': salary > 0 && regular > salary,
    };
  }

  /// Everything the overview shows, with the desktop's names.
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
        'pct': percent, 'target': target, 'actual': actual, //
        'ratio': target > 0 ? min(1.0, actual / target) : 0.0, 'over': actual > target,
      };
    }

    double spentOn(List<String> names) => names.fold(0, (sum, c) => sum + categories[c]!);
    return {
      'month': month, 'is_current': isCurrent, 'today': now.day, 'days_in_month': daysInMonth, //
      'salary': salary, 'spent': spent, 'total_usage': total, 'saved': saved, 'liquid': liquidBalance(),
      'largest_account': largest == null ? null : {'name': largest['id'], 'balance': toDouble(largest['balance'])},
      'limits': _limitEntries(categories),
      'extras': categories[extrasCategory], 'extras_count': extrasCount,
      'categories': {
        for (final e in categories.entries)
          if (e.value > 0) e.key: e.value
      },
      'daily': daily, 'weekly': weekly, 'accounts': accounts, 'top_category': top, 'max_spend': most,
      'daily_avg': dailyAverage, 'projected': dailyAverage * daysInMonth + fixed,
      'budget_used': salary > 0 ? spent / salary * 100 : 0.0,
      'savings_ratio': salary > 0 ? saved / salary * 100 : 0.0,
      'rule': {
        'needs': rule(50, spentOn(needsCategories)),
        'wants': rule(30, spentOn(wantsCategories)),
        'savings': rule(20, saved),
      },
    };
  }

  /// What is planned for [month] against the salary.
  Json plan(String month) {
    final fixed = bills().fold(0.0, (sum, b) => sum + billCost(b, month));
    final savings = _sum(this.savings()), emis = _sum(loans().whereNot(loanPaidOff), 'monthly_pay');
    final salary = this.salary, core = fixed + savings + emis;
    return {
      'salary': salary, 'fixed': fixed, 'savings': savings, 'emis': emis, 'core': core, 'remaining': salary - core, //
      'extras': _sum(spends(month: month).where((s) => s['category'] == extrasCategory)),
      'balance': totalBalance(),
    };
  }
}
