/// Everything that talks to Android or iOS about notifications.
library;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/theme.dart';
import 'planner.dart';

/// Replaced by a fake in tests.
abstract interface class NotificationPlatform {
  /// Must not show the permission question.
  Future<void> start();

  /// Where the phone is now.
  Future<tz.Location> location();

  Future<bool> isAllowed();
  Future<bool> ask();
  Future<void> openSettings();

  /// Signatures of the waiting notifications, by id.
  Future<Map<int, String?>> pending();

  /// Replaces a waiting one with the same id.
  Future<void> schedule(Planned notification);
  Future<void> cancel(int id);

  /// Waiting and shown ones.
  Future<void> cancelAll();
  Future<void> show(int id, String title, String body);
}

class PhonePlatform implements NotificationPlatform {
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin.resolvePlatformSpecificImplementation();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin.resolvePlatformSpecificImplementation();

  @override
  Future<void> start() async {
    initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
        ),
      ),
    );
  }

  @override
  Future<tz.Location> location() async {
    try {
      return tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier);
    } on Exception {
      // A zone without a name we know: any place with the same clock will do.
      final offset = DateTime.now().timeZoneOffset;
      return tz.timeZoneDatabase.locations.values
          .firstWhere((l) => l.currentTimeZone.offset == offset, orElse: () => tz.UTC);
    }
  }

  @override
  Future<bool> isAllowed() async =>
      await _android?.areNotificationsEnabled() ?? (await _ios?.checkPermissions())?.isEnabled ?? false;

  @override
  Future<bool> ask() async =>
      await _android?.requestNotificationsPermission() ??
      await _ios?.requestPermissions(alert: true, sound: true) ??
      false;

  @override
  Future<void> openSettings() => _plugin.openAppNotificationSettings();

  @override
  Future<Map<int, String?>> pending() async =>
      {for (final p in await _plugin.pendingNotificationRequests()) p.id: p.payload};

  NotificationDetails _details(String body, {bool task = false}) => NotificationDetails(
        android: AndroidNotificationDetails(
          task ? 'tasks' : 'reminders',
          task ? 'Task times' : 'Reminders',
          importance: Importance.high,
          priority: Priority.high,
          color: AppColors.light.accent,
          styleInformation: BigTextStyleInformation(body), // long text can be unfolded
        ),
        iOS: const DarwinNotificationDetails(),
      );

  @override
  Future<void> schedule(Planned n) async {
    if (!n.at.isAfter(DateTime.now())) return; // its minute came while we were busy
    await _plugin.zonedSchedule(
      id: n.id,
      scheduledDate: n.at,
      title: n.title,
      body: n.body,
      payload: n.signature,
      notificationDetails: _details(n.body, task: n.kind == PlannedKind.task),
      // Needs no special permission; Android may deliver some minutes late
      // while the phone sleeps.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  @override
  Future<void> show(int id, String title, String body) =>
      _plugin.show(id: id, title: title, body: body, notificationDetails: _details(body));
}
