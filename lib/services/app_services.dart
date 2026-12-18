import 'dart:async';

import '../models/database.dart';
import '../models/sync.dart';
import 'home_widgets.dart';
import 'money_widget.dart';
import 'money_watch.dart';
import 'notifications.dart';
import 'sms_spending.dart';
import 'spending.dart';
import 'work_mode.dart';

class AppServices {
  AppServices(
    this.db, {
    NotificationService? notifications,
    WorkMode? workMode,
    HomeWidgets? widgets,
    NoteSpending? spending,
    SmsSpending? sms,
  }) : notifications = notifications ?? NotificationService(db),
       workMode = workMode ?? WorkMode(db),
       widgets = widgets ?? HomeWidgets(db),
       spending = spending ?? NoteSpending(db),
       sms = sms ?? SmsSpending(db) {
    this.workMode.onUserChange = db.sync.shareWorkMode;
    db.sync.onWorkMode = this.workMode.applyShared;
    for (final source in [db, db.sync, this.workMode]) {
      source.addListener(_registerCheck);
    }
  }

  final AppDatabase db;
  final NotificationService notifications;
  final WorkMode workMode;
  final HomeWidgets widgets;
  final NoteSpending spending;
  final SmsSpending sms;
  late final MoneyWatch money = MoneyWatch(db);
  late final MoneyWidget moneyWidget = MoneyWidget(db);

  bool get _syncs => db.userId != null && db.sync.hasDatabase && db.sync.enabled;

  Future<void> start({bool visible = true}) async {
    widgets.start(visible: visible);
    moneyWidget.start();
    _registerCheck();
    money.start();
    await Future.wait([notifications.start(), spending.start(visible: visible), sms.start(), workMode.refresh()]);
  }

  void dispose() {
    for (final source in [db, db.sync, workMode]) {
      source.removeListener(_registerCheck);
    }
    db.sync.onWorkMode = null;
    money.dispose();
    widgets.dispose();
    moneyWidget.dispose();
    spending.dispose();
    sms.dispose();
    notifications.dispose();
    workMode.dispose();
  }

  bool? _checks;

  void _registerCheck() {
    if (_syncs && !workMode.loaded) return;
    final wanted = _syncs && workMode.isAndroid && workMode.modes.any(workMode.isReady);
    if (wanted == _checks) return;
    _checks = wanted;
    widgets.platform.checkRegularly(wanted);
  }

  Future<bool> runInBackground({bool refresh = false}) async {
    await workMode.refresh();
    if (_syncs) {
      final synced = refresh ? db.sync.syncNow() : db.sync.check();
      await synced.then<void>((_) {}).timeout(const Duration(seconds: 25), onTimeout: () {});
    }
    final applied = await widgets.applyTicks(synced: true) + await spending.applyNoted(synced: true);
    if (applied > 0 && _syncs && db.sync.state != SyncState.unreachable) await db.sync.check();
    await money.record();
    await notifications.sync();
    await widgets.push();
    await moneyWidget.push();
    await workMode.refresh();
    return _syncs && db.sync.state != SyncState.synced;
  }
}
