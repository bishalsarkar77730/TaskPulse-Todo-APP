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

DateTime? nextRing(Json reminder, DateTime now) {
  if (reminder['mode'] != daily) return null;
  final (hour, minute) = parseTime(reminder['time'] ?? '09:00') ?? (9, 0);
  final days = cleanDays(reminder['days']), every = days.isEmpty || days.length == 7;
  for (var i = 0; i < 8; i++) {
    final at = DateTime(now.year, now.month, now.day + i, hour, minute);
    if (at.isAfter(now) && (every || days.contains(at.weekday - 1))) return at;
  }
  return null;
}

class RemindersPage extends StatelessWidget {
  const RemindersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), reminders = RemindersController(db);
    final all = db.cached('reminders', reminders.all);
    final on = all.where(isEnabled);
    final now = DateTime.now(), end = DateTime(now.year, now.month, now.day + 1);
    final rings = {for (final r in all) r: nextRing(r, now)};
    int byTime(Json a, Json b) {
      final x = rings[a], y = rings[b];
      if (x == null || y == null) return (x == null ? 0 : 1) - (y == null ? 0 : 1);
      return x.compareTo(y);
    }

    final groups = [
      (
        'Today',
        [
          for (final r in on)
            if (rings[r] == null || rings[r]!.isBefore(end)) r,
        ]..sort(byTime),
      ),
      (
        'Upcoming',
        [
          for (final r in on)
            if (rings[r] != null && !rings[r]!.isBefore(end)) r,
        ]..sort(byTime),
      ),
      (
        'Off',
        [
          for (final r in all)
            if (!isEnabled(r)) r,
        ],
      ),
    ].where((g) => g.$2.isNotEmpty).toList();

    return Scaffold(
      floatingActionButton: all.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showReminderForm(context),
              icon: const Icon(Icons.add),
              label: const Text('Add reminder'),
            ),
      body: PageBody(
        bar: GlassAppBar(title: const Text('Reminders')),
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
            for (final (i, (name, items)) in groups.indexed) ...[
              _GroupHeader(name, count: items.length, first: i == 0),
              LazyRows(
                count: items.length,
                keyOf: (j) => ValueKey(items[j]['id'] ?? '$name$j'),
                row: (_, j) => _ReminderRow(
                  reminder: items[j],
                  ring: rings[items[j]],
                  today: name == 'Today',
                  reminders: reminders,
                ),
              ),
            ],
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
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.name, {required this.count, required this.first});
  final String name;
  final int count;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(2, first ? 4 : Space.xxl, 2, Space.sm + 2),
    child: Row(
      children: [
        Flexible(
          child: Semantics(header: true, child: Text(name, style: context.text.titleMedium?.copyWith(fontSize: 16))),
        ),
        const SizedBox(width: Space.sm),
        Text('$count', style: context.text.bodySmall?.copyWith(color: context.colors.faint)),
      ],
    ),
  );
}

class _ReminderRow extends StatelessWidget {
  const _ReminderRow({required this.reminder, required this.ring, required this.today, required this.reminders});
  final Json reminder;
  final DateTime? ring;
  final bool today;
  final RemindersController reminders;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final id = '${reminder['id']}', on = isEnabled(reminder), name = '${reminder['text'] ?? ''}';
    final repeating = reminder['mode'] != daily;
    final minutes = reminder['interval'] is num ? (reminder['interval'] as num).toInt() : defaultInterval;
    final (big, small) = repeating
        ? (minutes % 60 == 0 ? '${minutes ~/ 60}h' : '${minutes}m', 'EVERY')
        : (
            formatTime(reminder['time'] ?? '09:00').split(' ').first,
            [
              if (on && !today && ring != null) DateFormat('EEE').format(ring!).toUpperCase(),
              formatTime(reminder['time'] ?? '09:00').split(' ').last,
            ].join(' '),
          );
    final time = ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            big,
            style: context.text.titleLarge?.copyWith(fontSize: 19, letterSpacing: -0.3, color: on ? c.text : c.faint),
          ),
          Text(small, style: context.text.labelSmall?.copyWith(color: c.faint, fontSize: 10.5, letterSpacing: 0.8)),
        ],
      ),
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: on ? null : c.text2),
        ),
        const SizedBox(height: 2),
        Text('${scheduleText(reminder)}${on ? '' : ' · off'}', style: context.text.bodySmall?.copyWith(color: c.text2)),
      ],
    );
    final toggle = Semantics(
      label: name,
      child: Switch(
        value: on,
        onChanged: (value) async {
          final service = context.read<NotificationService>();
          await reminders.setEnabled(id, value);
          if (value) await service.askOnce();
        },
      ),
    );
    final column = MediaQuery.textScalerOf(context).scale(64);
    final stacked = MediaQuery.sizeOf(context).width - 2 * Space.page - 26 < column * 4.2;
    return InkWell(
      onTap: () => showReminderForm(context, reminder),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        child: Row(
          children: [
            if (!stacked) ...[SizedBox(width: column, child: time), const SizedBox(width: Space.sm)],
            Expanded(
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [time, const SizedBox(height: 6), text],
                    )
                  : text,
            ),
            const SizedBox(width: Space.sm),
            toggle,
          ],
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
