import 'dart:async';

import 'package:flutter/foundation.dart';

import '../controllers/finance.dart';
import '../controllers/money_insights.dart';
import '../models/database.dart';
import '../models/sync.dart';

bool financeSettled(AppDatabase db) {
  final sync = db.sync;
  if (!sync.hasDatabase || !sync.enabled) return true;
  return sync.state != SyncState.none && sync.state != SyncState.connecting;
}

class MoneyWatch {
  MoneyWatch(this.db, {this.delay = const Duration(seconds: 2)});

  final AppDatabase db;
  final Duration delay;
  Timer? _timer, _billTimer;
  DateTime? _billAt;
  Future<void> _running = Future.value();
  bool _started = false, _disposed = false;

  void start() {
    if (_started) return;
    _started = true;
    db.addListener(_soon);
    db.sync.addListener(_soon);
    _soon();
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _billTimer?.cancel();
    if (!_started) return;
    db.removeListener(_soon);
    db.sync.removeListener(_soon);
  }

  void _soon() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(delay, record);
  }

  Future<void> record() {
    _timer?.cancel();
    return _running = _running.then((_) => _record()).catchError(_log);
  }

  Future<void> _record() async {
    final synced = !db.sync.hasDatabase || !db.sync.enabled || db.sync.state == SyncState.synced;
    if (_disposed || db.userId == null || !synced) return;
    final fin = FinanceController(db);
    await fin.chargeCardEmis();
    await fin.recordNetWorth();
    _scheduleBill(fin.nextCardEmiMoment());
  }

  void _scheduleBill(DateTime? at) {
    if (at == _billAt) return;
    _billTimer?.cancel();
    _billAt = at;
    if (at == null || _disposed) return;
    _billTimer = Timer(at.difference(DateTime.now()) + const Duration(seconds: 1), () {
      _billAt = null;
      record();
    });
  }

  static void _log(Object error) => debugPrint('Money: $error');
}
