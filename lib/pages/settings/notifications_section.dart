import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/reminders.dart' show formatTime, parseTime, timeKey;
import '../../models/database.dart';
import '../../services/notifications.dart';
import '../../services/planner.dart' show PlanSettings;
import '../../widgets/widgets.dart';
import 'rows.dart';

class NotificationsSection extends StatelessWidget {
  const NotificationsSection({super.key});

  Future<void> _pickTime(BuildContext context, String current, Future<void> Function(String) save) async {
    final (hour, minute) = parseTime(current) ?? (0, 0);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hour, minute: minute),
    );
    if (picked == null) return;
    await save(timeKey(picked.hour, picked.minute));
  }

  Future<void> _test(BuildContext context, NotificationService service) async {
    final sent = await service.sendTest();
    if (context.mounted) {
      notify(context, sent ? 'Sent. It should appear now.' : 'Your phone doesn\'t allow TaskPulse to notify you');
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppDatabase>();
    final service = context.read<NotificationService>();
    final quiet = service.quietHours, on = service.enabled, nudges = service.gardenNudges;
    final nudgeAt = parseTime(nudges.time) ?? (19, 0);
    final hushed = PlanSettings(
      quiet: quiet.on,
      quietStart: parseTime(quiet.start) ?? (22, 0),
      quietEnd: parseTime(quiet.end) ?? (7, 0),
    ).isQuiet(DateTime(2000, 1, 1, nudgeAt.$1, nudgeAt.$2));
    return ValueListenableBuilder(
      valueListenable: service.permission,
      builder: (context, permission, _) => SettingsGroup(
        title: 'Notifications',
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.notifications_none),
            title: const Text('Notifications on this phone'),
            subtitle: const Text('For reminders and tasks with a time.'),
            value: on,
            onChanged: service.setEnabled,
          ),
          if (on && permission == NotificationPermission.denied)
            SettingsRow(
              Icons.notifications_off_outlined,
              'Blocked by your phone',
              detail: 'Tap to allow them in the phone\'s settings.',
              onTap: service.openSystemSettings,
            )
          else if (on && permission == NotificationPermission.notAsked)
            SettingsRow(
              Icons.notifications_off_outlined,
              'Not allowed yet',
              detail: 'Tap to allow notifications.',
              onTap: service.requestPermission,
            ),
          if (on) ...[
            SwitchListTile(
              secondary: const Icon(Icons.bedtime_outlined),
              title: const Text('Quiet hours'),
              subtitle: const Text(
                'Holds back reminders that repeat every few minutes. Ones with a set time still ring.',
              ),
              value: quiet.on,
              onChanged: (on) => service.setQuietHours(on: on),
            ),
            if (quiet.on) ...[
              SettingsRow(
                Icons.schedule,
                'Quiet from',
                value: formatTime(quiet.start),
                onTap: () => _pickTime(context, quiet.start, (time) => service.setQuietHours(start: time)),
              ),
              SettingsRow(
                Icons.schedule,
                'Quiet until',
                value: formatTime(quiet.end),
                onTap: () => _pickTime(context, quiet.end, (time) => service.setQuietHours(end: time)),
              ),
            ],
            SwitchListTile(
              secondary: const Icon(Icons.local_florist_outlined),
              title: const Text('Garden nudges'),
              subtitle: const Text('At most one a day, and only when a plant in your garden needs you.'),
              value: nudges.on,
              onChanged: (on) => service.setGardenNudges(on: on),
            ),
            if (nudges.on)
              SettingsRow(
                Icons.schedule,
                'Nudge time',
                value: formatTime(nudges.time),
                detail: hushed ? 'This falls in your quiet hours, so nudges stay silent.' : null,
                onTap: () => _pickTime(context, nudges.time, (time) => service.setGardenNudges(time: time)),
              ),
            SettingsRow(Icons.send_outlined, 'Send a test notification', onTap: () => _test(context, service)),
          ],
        ],
      ),
    );
  }
}
