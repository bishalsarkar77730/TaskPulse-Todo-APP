import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../controllers/finance.dart';
import '../controllers/saved_notes.dart';
import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';
import '../models/sync.dart' show deletedCollection;
import 'work_mode.dart';

const paymentApps = {
  'com.google.android.apps.nbu.paisa.user',
  'com.phonepe.app',
  'net.one97.paytm',
  'in.org.npci.upiapp',
  'com.dreamplug.androidapp',
  'com.mobikwik_new',
  'com.freecharge.android',
  'com.naviapp',
  'money.super.payments',
  'in.gokiwi.kiwitpap',
};

abstract interface class SpendingPlatform {
  bool get available;
  Future<Json?> state();
  Future<void> set({required bool on, required Set<String> apps});
  Future<bool> save(Json? form);
  Future<List<Json>> ops();
  Future<void> taken(List<Json> ops);
  Future<void> limit(String id, String text);
  Future<List<Json>> noteEdits();
  Future<void> notesTaken(List<Json> edits);
}

class PhoneSpending implements SpendingPlatform {
  static const _channel = MethodChannel('taskpulse/spending');

  @override
  bool get available => defaultTargetPlatform == TargetPlatform.android;

  Future<(bool, Object?)> _call(String method, [Object? argument]) async {
    if (!available) return (false, null);
    try {
      return (true, await _channel.invokeMethod<Object?>(method, argument));
    } on MissingPluginException {
      return (false, null);
    } on PlatformException catch (e) {
      debugPrint('Spending: $method ${e.code}');
      return (false, null);
    }
  }

  @override
  Future<Json?> state() async => switch ((await _call('state')).$2) {
    final Map m => Json.from(m),
    _ => null,
  };
  @override
  Future<void> set({required bool on, required Set<String> apps}) => _call('set', {
    'on': on,
    'apps': [...apps],
  });
  @override
  Future<bool> save(Json? form) async => (form == null ? await _call('clear') : await _call('save', form)).$1;
  @override
  Future<List<Json>> ops() async => [for (final o in (await _call('ops')).$2 as List? ?? const []) Json.from(o as Map)];
  @override
  Future<void> taken(List<Json> ops) => _call('taken', ops);
  @override
  Future<void> limit(String id, String text) => _call('limit', {'id': id, 'text': text});
  @override
  Future<List<Json>> noteEdits() async => [
    for (final e in (await _call('noteEdits')).$2 as List? ?? const []) Json.from(e as Map),
  ];
  @override
  Future<void> notesTaken(List<Json> edits) => _call('notesTaken', edits);
}

class NoteSpending extends ChangeNotifier {
  NoteSpending(this.db, {SpendingPlatform? platform}) : _platform = platform ?? PhoneSpending();

  final AppDatabase db;
  final SpendingPlatform _platform;

  bool get available => _platform.available;
  bool _on = false;
  bool get on => _on;
  Set<String> _apps = const {};
  Set<String> get apps => _apps;

  bool needsAttention(WorkMode work) =>
      _on && work.loaded && (_apps.isEmpty || !work.hasAccess || !work.hasUsageAccess || !work.hasOverlay);

  static const _syncFirst = Duration(seconds: 5);

  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  Future<void> _lane = Future.value();
  String? _saved;
  bool _disposed = false, _loaded = false;

  Future<void> start({required bool visible}) async {
    db.addListener(_changed);
    _lifecycle = AppLifecycleListener(onResume: applyNoted);
    _changed();
    if (visible) unawaited(applyNoted());
    final state = await _platform.state();
    if (_disposed || state == null) return;
    _on = state['on'] == true;
    _apps = {for (final app in state['apps'] as List? ?? const []) '$app'};
    _loaded = true;
    notifyListeners();
    unawaited(push());
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _lifecycle?.dispose();
    db.removeListener(_changed);
    super.dispose();
  }

  Future<void> _set(bool on, Set<String> apps) async {
    _on = on;
    _apps = apps;
    _loaded = true;
    notifyListeners();
    await _platform.set(on: on, apps: apps);
    await push();
  }

  Future<void> setApps(Set<String> apps) => _set(_on, apps);
  Future<void> turnOff() => _set(false, _apps);

  Future<void> turnOn(Iterable<String> installed) =>
      _set(true, _apps.isEmpty ? paymentApps.intersection(installed.toSet()) : _apps);

  void _changed() {
    if (_disposed) return;
    _timer?.cancel();
    if (db.userId == null || !_on) {
      push();
    } else {
      _timer = Timer(const Duration(milliseconds: 500), push);
    }
  }

  Json? get _form {
    if (db.userId == null || !_on) return null;
    final fin = FinanceController(db), category = fin.lastCategory;
    return {
      'user': db.uid,
      'symbol': (currencies[db.setting('currency')] ?? currencies[defaultCurrency]!).$1,
      'accounts': fin.accountChoices(),
      'account': fin.defaultAccount(),
      'cards': [for (final card in fin.cards()) '${card['id']}'],
      'categories': everydayCategories,
      'category': everydayCategories.contains(category) ? category : everydayCategories.first,
      'items': _items(fin),
      'notes': SavedNotes(db).all,
    };
  }

  static List<Json> _items(FinanceController fin) {
    final now = fin.currentMonth, months = [now, shiftMonth(now, -1)];
    List<Json> list(
      String kind,
      Iterable<Json> items,
      String name,
      String amount,
      Map<String, Json> Function(String) rows,
    ) {
      final statuses = {for (final month in months) month: rows(month)};
      return [
        for (final item in items)
          {
            'kind': kind,
            'id': '${item['id']}',
            'name': '${item[name] ?? ''}',
            'amount': toDouble(item[amount]),
            'paid': [
              for (final month in months)
                if (FinanceController.statusIn(statuses[month]!, item['id']) == paid) month,
            ],
          },
      ];
    }

    final bills = fin.bills();
    return [
      ...list(
        'bill',
        [
          ...bills.where((b) => FinanceController.billCost(b, now) > 0),
          ...bills.where((b) => FinanceController.billCost(b, now) <= 0),
        ],
        'where',
        'amount',
        fin.billStatusesIn,
      ),
      ...list(
        'emi',
        fin.loans().where((l) => !FinanceController.loanPaidOff(l) && FinanceController.emiStarted(l, now)),
        'where',
        'monthly_pay',
        fin.emiStatusesIn,
      ),
      ...list('saving', fin.savings(), 'title', 'amount', fin.savingStatusesIn),
    ];
  }

  Future<T> _do<T>(Future<T> Function() job) {
    final done = _lane.then((_) => job());
    _lane = done.then((_) {}, onError: (Object e) => debugPrint('Spending: ${e.runtimeType}'));
    return done;
  }

  Future<void> push() {
    _timer?.cancel();
    return _do(() async {
      if (_disposed || !available || !_loaded) return;
      final form = _form, content = jsonEncode(form);
      if (content != _saved && await _platform.save(form)) _saved = content;
    });
  }

  Future<int> applyNoted({bool synced = false}) => _do(() async {
    if (_disposed || !available || db.userId == null) return 0;
    final ops = await _platform.ops(), edits = await _platform.noteEdits();
    if (ops.isEmpty && edits.isEmpty) return 0;
    if (!synced && db.sync.hasDatabase && db.sync.enabled) {
      await db.sync.check().timeout(_syncFirst, onTimeout: () {});
    }
    if (edits.isNotEmpty && db.userId != null) await _applyNoteEdits(edits);
    final accounts = db.setting('accounts') as Map? ?? const {};
    var changes = 0;
    for (final op in ops) {
      if (_disposed || db.userId == null) break;
      if (op['user'] != db.userId) {
        if (!accounts.containsKey(op['user'])) await _platform.taken([op]);
        continue;
      }
      try {
        if (await _add(op)) changes++;
      } catch (e) {
        debugPrint('A noted payment could not be added: ${e.runtimeType}');
        if (op['kind'] == 'emi') break;
        continue;
      }
      await _platform.taken([op]);
    }
    return changes;
  });

  Future<void> _applyNoteEdits(List<Json> edits) async {
    final accounts = db.setting('accounts') as Map? ?? const {};
    final mine = [
      for (final e in edits)
        if (e['user'] == db.userId) e,
    ];
    if (mine.isNotEmpty) await SavedNotes(db).apply(mine);
    await _platform.notesTaken([
      for (final e in edits)
        if (e['user'] == db.userId || !accounts.containsKey(e['user'])) e,
    ]);
  }

  bool _has(Repository records, String id) =>
      records.get(id) != null || db.store.get(deletedCollection, db.uid, '${records.name}/$id') != null;

  Future<bool> _add(Json op) async {
    final id = '${op['id']}', item = '${op['item'] ?? ''}', amount = toDouble(op['amount']);
    if (_has(db.spends, id) || _has(db.givenMoney, id)) return false;
    final at = DateTime.fromMillisecondsSinceEpoch((op['at'] as num).toInt()), month = monthKey(at);
    final overs = <Json>[];
    final fin = FinanceController(db, clock: () => at, createId: () => id, onLimitExceeded: overs.add);
    final settled = switch (op['kind']) {
      'bill' => await _settle(
        fin,
        fin.bills(),
        fin.billStatusesIn(month),
        item,
        amount,
        () => fin.setBillStatus(item, month, paid),
      ),
      'saving' => await _settle(
        fin,
        fin.savings(),
        fin.savingStatusesIn(month),
        item,
        amount,
        () => fin.setSavingStatus(item, month, paid),
      ),
      'emi' => await _payEmi(fin, item, month, id),
      'lent' => await fin.saveGiven(month, '${op['note']}', amount, 0, '', '${op['account']}', id: id) != null,
      _ => false,
    };
    if (settled == null) return false;
    if (!settled) await _expense(fin, op, dateKey(at));
    for (final over in overs) {
      await _platform.limit(
        id,
        '${over['category']} is over its monthly limit: ${_amount(over['spent'])} of ${_amount(over['limit'])}.',
      );
    }
    return true;
  }

  Future<void> _expense(FinanceController fin, Json op, String day) async {
    final category = '${op['category']}', note = '${op['note']}'.trim();
    final months = (op['emi_months'] as num?)?.toInt() ?? 0, account = '${op['account']}';
    if (months > 0 && fin.kindOf(account) == 'card') {
      final problem = await fin.addCardEmi(
        day,
        note.isEmpty ? category : note,
        toDouble(op['amount']),
        account,
        category: category,
        months: months,
        rate: toDouble(op['emi_rate']),
        fee: toDouble(op['emi_fee']),
      );
      if (problem == null) return;
    }
    await fin.addSpend(
      day,
      note.isEmpty ? category : note,
      toDouble(op['amount']),
      '${op['account']}',
      category: category,
    );
  }

  static Future<bool> _settle(
    FinanceController fin,
    List<Json> items,
    Map<String, Json> statuses,
    String id,
    double amount,
    Future<void> Function() pay,
  ) async {
    if (items.every((i) => i['id'] != id) || FinanceController.statusIn(statuses, id) == paid) return false;
    await pay();
    final spend = fin.db.spends.get(fin.createId());
    if (spend != null && toDouble(spend['amount']) != amount && amount > 0) {
      await fin.updateSpend(
        '${spend['id']}',
        '${spend['where']}',
        amount,
        '${spend['source']}',
        '${spend['category']}',
      );
    }
    return true;
  }

  static const _emiKey = 'noted_emi';

  Future<bool?> _payEmi(FinanceController fin, String loan, String month, String op) async {
    final isPaid = FinanceController.statusIn(fin.emiStatusesIn(month), loan) == paid;
    if (isPaid && db.setting(_emiKey) == op) return null;
    final open = fin.loans().any(
      (l) => l['id'] == loan && !FinanceController.loanPaidOff(l) && FinanceController.emiStarted(l, month),
    );
    if (isPaid || !open) return false;
    await db.setSetting(_emiKey, op);
    await fin.setEmiStatus(loan, month, paid);
    return true;
  }

  String _amount(Object? value) {
    setCurrency(db.setting('currency'));
    return money(value);
  }
}
