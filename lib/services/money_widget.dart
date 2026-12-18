import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../controllers/finance.dart';
import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';

abstract interface class MoneyWidgetPlatform {
  Future<bool> save(Json? money);
}

class PhoneMoneyWidget implements MoneyWidgetPlatform {
  static const _channel = MethodChannel('taskpulse/money_widget');

  @override
  Future<bool> save(Json? money) async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      await _channel.invokeMethod<void>('save', money);
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('Money widget: ${e.code}');
      return false;
    }
  }
}

Json? moneyWidgetData(AppDatabase db, DateTime now) {
  if (db.userId == null) return null;
  final fin = FinanceController(db, clock: () => now);
  final day = dateKey(now), month = monthKey(now);
  var today = 0.0, spent = 0.0;
  for (final spend in fin.spends(month: month)) {
    if (spend['category'] == savingCategory) continue;
    final amount = toDouble(spend['amount']);
    spent += amount;
    if ('${spend['date']}'.startsWith(day)) today += amount;
  }
  final limits = fin.categoryLimits().values.fold(0.0, (sum, limit) => sum + limit), salary = fin.salary;
  return {
    'date': day,
    'month': month,
    'today': today,
    'spent': spent,
    'budget': salary > 0 ? salary : (limits > 0 ? limits : null),
    'symbol': currencySymbol,
  };
}

({String today, String month, double? progress})? moneyWidgetLines(Json? data) {
  if (data == null) return null;
  final today = toDouble(data['today']), spent = toDouble(data['spent']);
  final budget = data['budget'] == null ? null : toDouble(data['budget']);
  return (
    today: 'Spent today ${money(today)}',
    month: budget == null
        ? '${money(spent)} spent this month'
        : spent > budget
        ? '${money(spent - budget)} over budget'
        : '${money(budget - spent)} left this month',
    progress: budget == null ? null : (spent / budget).clamp(0.0, 1.0),
  );
}

class MoneyWidget {
  MoneyWidget(this.db, {MoneyWidgetPlatform? platform, this.clock = DateTime.now})
    : platform = platform ?? PhoneMoneyWidget();

  final AppDatabase db;
  final MoneyWidgetPlatform platform;
  final DateTime Function() clock;

  Timer? _timer;
  Future<void> _lane = Future.value();
  String? _shown;
  bool _started = false, _disposed = false;

  void start() {
    if (_started) return;
    _started = true;
    db.addListener(_changed);
    _changed();
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (_started) db.removeListener(_changed);
  }

  void _changed() {
    if (_disposed) return;
    _timer?.cancel();
    if (db.userId == null) {
      push();
    } else {
      _timer = Timer(const Duration(milliseconds: 500), push);
    }
  }

  Future<void> push() {
    _timer?.cancel();
    final done = _lane.then((_) => _push());
    _lane = done.then((_) {}, onError: (Object e) => debugPrint('Money widget: ${e.runtimeType}'));
    return done;
  }

  Future<void> _push() async {
    if (_disposed) return;
    final data = moneyWidgetData(db, clock());
    final content = jsonEncode(data);
    if (content == _shown) return;
    if (await platform.save(data)) _shown = content;
  }
}
