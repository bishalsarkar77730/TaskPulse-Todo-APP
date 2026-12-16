/// Keeps the phone's waiting notifications in step with tasks and reminders.
/// What rings when is decided in planner.dart.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:timezone/timezone.dart' as tz;

import '../controllers/reminders.dart';
import '../models/database.dart';
import 'notification_platform.dart';
import 'planner.dart';

enum NotificationPermission {
  /// Not known yet.
  unknown,
  notAsked,
  granted,

  /// Can only be changed in the phone's settings.
  denied,
}

typedef QuietHours = ({bool on, String start, String end});

class NotificationService {
  NotificationService(this.db, {NotificationPlatform? platform, this.now = DateTime.now})
      : _platform = platform ?? PhonePlatform();

  final AppDatabase db;
  final DateTime Function() now;
  final NotificationPlatform _platform;

  static const _enabledKey = 'phone_notifications', _askedKey = 'phone_notifications_asked';
  static const _quietKey = 'phone_quiet_hours', _startKey = 'phone_quiet_start', _endKey = 'phone_quiet_end';
  static const _testId = 1;

  final _permission = ValueNotifier(NotificationPermission.unknown);
  ValueListenable<NotificationPermission> get permission => _permission;

  /// When reminders that repeat every few minutes stop unless the app is
  /// opened before; null while everything fits.
  final _repeatsUntil = ValueNotifier<DateTime?>(null);
  ValueListenable<DateTime?> get repeatsUntil => _repeatsUntil;

  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  Future<void> _running = Future.value();
  bool _ready = false, _disposed = false;

  /// Hand over everything again, even what the system says it has: Android
  /// forgets its alarms when the app is force-stopped, but the list stays.
  bool _renew = true;

  // ── settings ─────────────────────────────────────────────────────────

  /// The user's own switch, on unless turned off.
  bool get enabled => db.setting(_enabledKey) as bool? ?? true;

  /// Also asks for permission when turning on.
  Future<void> setEnabled(bool on) async {
    await db.setSetting(_enabledKey, on);
    if (on) await askOnce();
  }

  QuietHours get quietHours => (
        on: db.setting(_quietKey) as bool? ?? true,
        start: db.setting(_startKey) as String? ?? '22:00',
        end: db.setting(_endKey) as String? ?? '07:00',
      );

  /// Times are `HH:MM`.
  Future<void> setQuietHours({bool? on, String? start, String? end}) async {
    if (on != null) await db.setSetting(_quietKey, on);
    if (start != null) await db.setSetting(_startKey, start);
    if (end != null) await db.setSetting(_endKey, end);
  }

  // ── permission ───────────────────────────────────────────────────────

  /// Call when the user turns on a reminder or gives a task a time. Shows the
  /// system's question the first time only.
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

  /// Shows a sample now. False if notifications aren't allowed.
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

  // ── keeping in step ──────────────────────────────────────────────────

  Future<void> start() async {
    db.addListener(_soon);
    _lifecycle = AppLifecycleListener(
      onResume: () async {
        await _checkPermission(); // may have changed in the phone's settings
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

  /// Makes the system's list match the plan. Runs one at a time.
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
    if (db.userId == null) return; // signed out meanwhile; another round follows
    final (:on, :start, :end) = quietHours;
    final planned = plan(
      tz.TZDateTime.from(now(), location),
      db.tasks.all(),
      db.reminders.all(),
      PlanSettings(
        enabled: enabled,
        quiet: on,
        quietStart: parseTime(start) ?? (22, 0),
        quietEnd: parseTime(end) ?? (7, 0),
      ),
    );
    _repeatsUntil.value = planned.length < maxPlanned
        ? null
        : planned.where((p) => p.kind == PlannedKind.interval).lastOrNull?.at;
    if (_permission.value != NotificationPermission.granted) return;

    final waiting = await _platform.pending(), wanted = {for (final p in planned) p.id};
    for (final id in waiting.keys.where((id) => !wanted.contains(id))) {
      await _platform.cancel(id);
    }
    for (final p in planned) {
      if (_renew || waiting[p.id] != p.signature) await _platform.schedule(p);
    }
    _renew = false;
  }

  static void _log(Object error) => debugPrint('Notifications: $error');
}
