import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/theme.dart';
import 'planner.dart';

abstract interface class NotificationPlatform {
  Future<void> start();
  Future<tz.Location> location();

  Future<bool> isAllowed();
  Future<bool> ask();
  Future<void> openSettings();
  Future<Map<int, String?>> pending();
  Future<void> schedule(Planned notification);
  Future<void> cancel(int id);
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
      final offset = DateTime.now().timeZoneOffset;
      return tz.timeZoneDatabase.locations.values.firstWhere(
        (l) => l.currentTimeZone.offset == offset,
        orElse: () => tz.UTC,
      );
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
  Future<Map<int, String?>> pending() async => {
    for (final p in await _plugin.pendingNotificationRequests()) p.id: p.payload,
  };

  NotificationDetails _details(String body, {PlannedKind? kind}) => NotificationDetails(
    android: AndroidNotificationDetails(
      switch (kind) {
        PlannedKind.task => 'tasks',
        PlannedKind.garden => 'garden',
        _ => 'reminders',
      },
      switch (kind) {
        PlannedKind.task => 'Task times',
        PlannedKind.garden => 'Garden nudges',
        _ => 'Reminders',
      },
      importance: kind == PlannedKind.garden ? Importance.defaultImportance : Importance.high,
      priority: kind == PlannedKind.garden ? Priority.defaultPriority : Priority.high,
      color: AppColors.light.accent,
      styleInformation: BigTextStyleInformation(body),
    ),
    iOS: const DarwinNotificationDetails(),
  );

  @override
  Future<void> schedule(Planned n) async {
    if (!n.at.isAfter(DateTime.now())) return;
    await _plugin.zonedSchedule(
      id: n.id,
      scheduledDate: n.at,
      title: n.title,
      body: n.body,
      payload: n.signature,
      notificationDetails: _details(n.body, kind: n.kind),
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
