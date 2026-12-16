import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/database.dart';
import '../../services/notifications.dart';

/// Says so when reminders can't show on this phone, with the button that fixes
/// it. Takes no room otherwise.
class NotificationNotice extends StatelessWidget {
  const NotificationNotice({super.key});

  @override
  Widget build(BuildContext context) {
    context.watch<AppDatabase>(); // the switch in Settings
    final service = context.read<NotificationService>();
    return ValueListenableBuilder(
      valueListenable: service.permission,
      builder: (context, permission, _) {
        final (text, action, onPressed) = switch (permission) {
          _ when !service.enabled => (
              'Notifications are turned off in TaskPulse on this phone.',
              'Turn on',
              () => service.setEnabled(true)
            ),
          NotificationPermission.notAsked => (
              'TaskPulse needs your permission to show reminders on this phone.',
              'Allow notifications',
              service.requestPermission
            ),
          NotificationPermission.denied => (
              'Notifications for TaskPulse are off in your phone\'s settings, so reminders can\'t show here.',
              'Open settings',
              service.openSystemSettings
            ),
          _ => ('', '', null),
        };
        if (onPressed == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.notifications_off_outlined, size: 20, color: context.colors.warning),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(text),
                    const SizedBox(height: 10),
                    OutlinedButton(onPressed: onPressed, child: Text(action)),
                  ]),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
