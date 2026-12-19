import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:timezone/timezone.dart' as tz;

import '../controllers/garden/nudges.dart';
import '../controllers/reminders.dart';
import '../core/format.dart';
import '../models/database.dart';
import 'money_reminders.dart';
import 'notification_platform.dart';
import 'planner.dart';
import 'special_reminders.dart';

enum NotificationPermission { unknown, notAsked, granted, denied }

typedef QuietHours = ({bool on, String start, String end});

class NotificationService {
  NotificationService(this.db, {NotificationPlatform? platform, this.now = DateTime.now})
    : _platform = platform ?? PhonePlatform();

  final AppDatabase db;
  final DateTime Function() now;
  final NotificationPlatform _platform;

  static const _enabledKey = 'phone_notifications', _askedKey = 'phone_notifications_asked';
  static const _quietKey = 'phone_quiet_hours', _startKey = 'phone_quiet_start', _endKey = 'phone_quiet_end';
  static const _nudgesKey = 'phone_garden_nudges', _nudgeTimeKey = 'phone_garden_nudge_time';
  static const _testId = 1;

  final _permission = ValueNotifier(NotificationPermission.unknown);
  ValueListenable<NotificationPermission> get permission => _permission;
  final _repeatsUntil = ValueNotifier<DateTime?>(null);
  ValueListenable<DateTime?> get repeatsUntil => _repeatsUntil;

  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  Future<void> _running = Future.value();
  bool _ready = false, _disposed = false;
  bool _renew = true;

  bool get enabled => db.setting(_enabledKey) as bool? ?? true;

  Future<void> setEnabled(bool on) async {
    await db.setSetting(_enabledKey, on);
    if (on) await askOnce();
  }

  QuietHours get quietHours => (
    on: db.setting(_quietKey) as bool? ?? true,
    start: db.setting(_startKey) as String? ?? '22:00',
    end: db.setting(_endKey) as String? ?? '07:00',
  );

  Future<void> setQuietHours({bool? on, String? start, String? end}) async {
    if (on != null) await db.setSetting(_quietKey, on);
    if (start != null) await db.setSetting(_startKey, start);
    if (end != null) await db.setSetting(_endKey, end);
  }

  NudgeSettings get gardenNudges => (
    on: db.setting(_nudgesKey) as bool? ?? true,
    time: db.setting(_nudgeTimeKey) as String? ?? defaultNudgeTime,
  );

  Future<void> setGardenNudges({bool? on, String? time}) async {
    if (on != null) await db.setSetting(_nudgesKey, on);
    if (time != null) await db.setSetting(_nudgeTimeKey, time);
  }

  Future<void> askOnce() async {
    await _checkPermission();
    if (_permission.value == NotificationPermission.notAsked) await requestPermission();
  }

  Future<bool> requestPermission() async {
    try {
      await _platform.ask();
      await db.setSetting(_askedKey, true);
    } catch (e) {
      _log(e);
    }
    await _checkPermission();
    await sync();
    return _permission.value == NotificationPermission.granted;
  }

  Future<void> openSystemSettings() async {
    try {
      await _platform.openSettings();
    } catch (e) {
      _log(e);
    }
  }

  Future<void> _checkPermission() async {
    try {
      _permission.value = await _platform.isAllowed()
          ? NotificationPermission.granted
          : db.setting(_askedKey) == true
          ? NotificationPermission.denied
          : NotificationPermission.notAsked;
    } catch (e) {
      _log(e);
    }
  }

  Future<bool> sendTest() async {
    await askOnce();
    if (_permission.value != NotificationPermission.granted) return false;
    try {
      await _platform.show(_testId, 'TaskPulse', 'Notifications are working. This is how reminders will look.');
      return true;
    } catch (e) {
      _log(e);
      return false;
    }
  }

  Future<void> start() async {
    db.addListener(_soon);
    _lifecycle = AppLifecycleListener(
      onResume: () async {
        await _checkPermission();
        _soon();
      },
      onHide: () {
        if (_timer?.isActive ?? false) sync();
      },
    );
    try {
      await _platform.start();
      _ready = true;
    } catch (e) {
      _log(e);
    }
    await _checkPermission();
    _soon();
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _lifecycle?.dispose();
    db.removeListener(_soon);
  }

  void _soon() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 800), sync);
  }

  Future<void> sync() {
    _timer?.cancel();
    return _running = _running.then((_) => _sync()).catchError(_log);
  }

  Future<void> _sync() async {
    if (!_ready || _disposed) return;
    if (db.userId == null) {
      _repeatsUntil.value = null;
      return _platform.cancelAll();
    }
    final location = await _platform.location();
    if (db.userId == null) return;
    final (:on, :start, :end) = quietHours;
    final at = tz.TZDateTime.from(now(), location);
    final settings = PlanSettings(
      enabled: enabled,
      quiet: on,
      quietStart: parseTime(start) ?? (22, 0),
      quietEnd: parseTime(end) ?? (7, 0),
    );
    final habits = db.habits.views();
    final planned = plan(at, db.tasks.from(dateKey(at)), db.reminders.all(), settings, habits: habits);
    _repeatsUntil.value = planned.length < maxPlanned
        ? null
        : planned.where((p) => p.kind == PlannedKind.interval).lastOrNull?.at;
    if (_permission.value != NotificationPermission.granted) return;
    final moneyPlan = enabled ? MoneyPlan(db, at) : null;
    final datesPlan = enabled ? SpecialDatesPlan(db, at) : null;

    final garden = planGardenNudgesFor(at, habits, db.goals.views(), gardenNudges, settings, name: db.auth.name);
    final scheduled = [...planned, ...garden, ...?moneyPlan?.later, ...?datesPlan?.later];
    final waiting = await _platform.pending(), wanted = {for (final p in scheduled) p.id};
    for (final id in waiting.keys.where((id) => !wanted.contains(id))) {
      await _platform.cancel(id);
    }
    for (final p in scheduled) {
      if (_renew || waiting[p.id] != p.signature) await _platform.schedule(p);
    }
    _renew = false;
    for (final p in [...?moneyPlan?.due, ...?datesPlan?.due]) {
      await _platform.show(p.id, p.title, p.body);
    }
    await moneyPlan?.remember(at);
    await datesPlan?.remember(at);
  }

  static void _log(Object error) => debugPrint('Notifications: $error');
}
