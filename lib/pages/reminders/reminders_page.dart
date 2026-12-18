import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/reminders.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../services/notifications.dart';
import '../../widgets/widgets.dart';
import 'notification_notice.dart';
import 'reminder_form.dart';
import 'special_dates.dart';

class RemindersPage extends StatelessWidget {
  const RemindersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), reminders = RemindersController(db);
    final all = db.cached('reminders', reminders.all);
    final on = all.where(isEnabled);
    return Scaffold(
      appBar: AppBar(title: const Text('Reminders')),
      floatingActionButton: all.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showReminderForm(context),
              icon: const Icon(Icons.add),
              label: const Text('Add reminder'),
            ),
      body: PageBody(
        children: [
          if (on.isNotEmpty) const NotificationNotice(),
          if (all.isEmpty)
            EmptyState(
              icon: Icons.notifications_none,
              title: 'No reminders yet',
              message: 'A reminder can repeat every few minutes or at a set time on chosen days.',
              action: FilledButton(onPressed: () => showReminderForm(context), child: const Text('Add reminder')),
            )
          else ...[
            LazyRows(
              count: all.length,
              keyOf: (i) => ValueKey(all[i]['id'] ?? i),
              row: (_, i) => _row(context, reminders, all[i]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
              child: _Footer(text: '${on.length} of ${all.length} on.', repeats: on.any((r) => r['mode'] != daily)),
            ),
          ],
          const SpecialDatesSection(),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, RemindersController reminders, Json reminder) {
    final id = '${reminder['id']}', on = isEnabled(reminder), name = '${reminder['text'] ?? ''}';
    return ListTile(
      onTap: () => showReminderForm(context, reminder),
      contentPadding: const EdgeInsets.only(left: 16, right: 10),
      title: Text(name, style: on ? null : TextStyle(color: context.colors.muted)),
      subtitle: Text(
        '${scheduleText(reminder)}${on ? '' : ' · off'}',
        style: context.text.bodySmall?.copyWith(color: context.colors.muted),
      ),
      trailing: Semantics(
        label: name,
        child: Switch(
          value: on,
          onChanged: (value) async {
            final service = context.read<NotificationService>();
            await reminders.setEnabled(id, value);
            if (value) await service.askOnce();
          },
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.text, required this.repeats});
  final String text;
  final bool repeats;

  static String _day(DateTime date) {
    final text = friendlyDate(date);
    return const ['Today', 'Tomorrow'].contains(text) ? text.toLowerCase() : text;
  }

  @override
  Widget build(BuildContext context) {
    final service = context.read<NotificationService>(), quiet = service.quietHours;
    return ValueListenableBuilder(
      valueListenable: service.repeatsUntil,
      builder: (context, until, _) {
        final soon = until != null && until.difference(DateTime.now()).inDays < 7;
        return Text(
          [
            text,
            if (repeats && quiet.on)
              'Reminders that repeat through the day pause from ${formatTime(quiet.start)} to ${formatTime(quiet.end)}.',
            if (repeats && soon)
              'Your phone can line up only so many ahead: these ring until '
                  '${DateFormat('h:mm a').format(until)} ${_day(until)}. Opening TaskPulse lines up more.',
          ].join(' '),
          style: context.text.bodySmall?.copyWith(color: context.colors.muted),
        );
      },
    );
  }
}
