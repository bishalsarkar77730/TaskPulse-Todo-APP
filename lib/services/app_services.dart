/// What works behind the pages, on screen or in the background.
library;

import 'dart:async';

import '../models/database.dart';
import '../models/sync.dart';
import 'home_widgets.dart';
import 'notifications.dart';
import 'work_mode.dart';

class AppServices {
  AppServices(this.db, {NotificationService? notifications, WorkMode? workMode, HomeWidgets? widgets})
      : notifications = notifications ?? NotificationService(db),
        workMode = workMode ?? WorkMode(db),
        widgets = widgets ?? HomeWidgets(db) {
    // Sessions started on the computer reach the phone, and the other way round.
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

  bool get _syncs => db.userId != null && db.sync.hasDatabase && db.sync.enabled;

  Future<void> start({bool visible = true}) async {
    widgets.start(visible: visible);
    _registerCheck();
    await Future.wait([
      notifications.start(),
      workMode.refresh(), // also reports what was done from the quick settings meanwhile
    ]);
  }

  void dispose() {
    for (final source in [db, db.sync, workMode]) {
      source.removeListener(_registerCheck);
    }
    db.sync.onWorkMode = null;
    widgets.dispose();
    notifications.dispose();
    workMode.dispose();
  }

  // ── in the background ────────────────────────────────────────────────

  bool? _checks;

  /// A closed app looks for changes now and then only if that is good for
  /// something: Work mode started on the computer should start here too.
  void _registerCheck() {
    if (_syncs && !workMode.loaded) return; // not known yet
    final wanted = _syncs && workMode.isAndroid && workMode.modes.any(workMode.isReady);
    if (wanted == _checks) return;
    _checks = wanted;
    widgets.platform.checkRegularly(wanted);
  }

  /// Applies ticks from the home screen and syncs. With [refresh] the user
  /// asked for it, so everything is compared. Returns whether the user's
  /// database couldn't be reached.
  Future<bool> runInBackground({bool refresh = false}) async {
    await workMode.refresh();
    if (_syncs) {
      // Ticks don't wait for a slow network for long; they are safe either way.
      final synced = refresh ? db.sync.syncNow() : db.sync.check();
      await synced.then<void>((_) {}).timeout(const Duration(seconds: 25), onTimeout: () {});
    }
    final applied = await widgets.applyTicks(synced: true);
    if (applied > 0 && _syncs && db.sync.state != SyncState.unreachable) await db.sync.check();
    await notifications.sync();
    await widgets.push();
    await workMode.refresh(); // after what sync passed on to it
    return _syncs && db.sync.state != SyncState.synced;
  }
}
