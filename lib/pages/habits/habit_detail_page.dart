import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/habits.dart';
import '../../controllers/reminders.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'habit_actions.dart';
import 'habits_page.dart';
import 'heatmap.dart';

class HabitDetailPage extends StatelessWidget {
  const HabitDetailPage(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), habits = HabitsController(db);
    final habit = db.cached(('habit', id), () => habits.get(id));
    if (habit == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.repeat, title: 'Habit deleted', message: 'It is no longer in your list.'),
      );
    }
    final c = context.colors, muted = TextStyle(color: c.muted);
    final stats = habits.stats(habit), start = parseDay(habit['start_date']);
    final duration = habit['duration'] ?? 30, units = '${habit['unit'] ?? 'Days'}'.toLowerCase();
    final unit = duration == 1 && units.endsWith('s') ? units.substring(0, units.length - 1) : units;
    final goal = '${habit['goal'] ?? ''}', reminder = '${habit['reminder_time'] ?? ''}';
    final part = timeOfDayNames[habit['time_of_day'] ?? ''] ?? '';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Habit'),
        actions: [
          IconButton(
            tooltip: 'Edit habit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showHabitForm(context, habit),
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'More',
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: () => deleteHabit(context, habits, habit, () => Navigator.pop(context)),
                child: const Text('Delete'),
              ),
            ],
          ),
        ],
      ),
      body: PageBody(
        children: [
          Text('${habit['name'] ?? ''}', style: context.text.headlineSmall),
          const SizedBox(height: 4),
          Text(
            [
              daysText(habit),
              if (part != 'Any time') part.toLowerCase(),
              if (reminder.isNotEmpty) 'reminder at ${formatTime(reminder)}',
            ].join(', '),
            style: muted,
          ),
          if (goal.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Why it matters', style: context.text.bodySmall?.copyWith(color: c.muted)),
            Text(goal, style: context.text.bodyLarge),
          ],
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: HabitToday(
                habits,
                habit,
                title: stats.statusLabel,
                onToggle: () => toggleHabit(context, habits, habit),
              ),
            ),
          ),
          if (stats.openToday)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => skipHabit(context, habits, habit), child: const Text('Skip today')),
            )
          else if (stats.skippedToday)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => habits.undoSkip(id), child: const Text('Undo skip')),
            ),
          const SectionTitle('Recent days'),
          _RecentDays(habits, habit),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Tap a day you forgot to check in.', style: context.text.bodySmall?.copyWith(color: c.muted)),
          ),
          const SectionTitle('Progress'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text(
                    '${stats.total} of ${countDays(stats.targetDays)} done, ${percent(stats.progress)}',
                    style: context.text.titleSmall,
                  ),
                  LinearProgressIndicator(value: stats.progress, color: stats.progress >= 1 ? c.positive : null),
                  Text(
                    'Day ${stats.dayNumber}, for $duration $unit'
                    '${start == null ? '' : ', started ${DateFormat('d MMM yyyy').format(start)}'}',
                    style: context.text.bodySmall?.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          TileGrid(
            minWidth: 140,
            children: [
              StatTile(label: 'Current streak', value: countDays(stats.currentStreak)),
              StatTile(label: 'Best streak', value: countDays(stats.bestStreak)),
              StatTile(label: 'Since the start', value: percent(stats.completionRate)),
              StatTile(label: 'Last 30 days', value: percent(stats.rate30)),
            ],
          ),
          const SectionTitle('History'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Heatmap(counts: db.cached(('habit activity', id), () => habits.activity(habitId: id))),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentDays extends StatelessWidget {
  const _RecentDays(this.habits, this.habit);
  final HabitsController habits;
  final Json habit;

  @override
  Widget build(BuildContext context) {
    final checked = checkinDates(habit), skipped = skipDates(habit), planned = plannedDays(habit);
    return LayoutBuilder(
      builder: (context, size) => Row(
        children: [
          for (final day in habits.recentDays((size.maxWidth / 46).floor().clamp(1, 7)))
            Expanded(
              child: _day(
                context,
                day,
                done: checked.contains(day),
                skipped: skipped.contains(day),
                planned: planned(day),
              ),
            ),
        ],
      ),
    );
  }

  Widget _day(BuildContext context, DateTime day, {required bool done, required bool skipped, required bool planned}) {
    final c = context.colors, today = day == habits.today;
    void toggle() => toggleHabit(context, habits, habit, day: day);
    return Semantics(
      button: true,
      checked: done,
      label:
          '${DateFormat('EEEE d MMMM').format(day)}${skipped
              ? ', skipped'
              : planned || done
              ? ''
              : ', not planned'}',
      excludeSemantics: true,
      onTap: toggle,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: toggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            spacing: 6,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${DateFormat('EEE').format(day)}\n${day.day}',
                  textAlign: TextAlign.center,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
                  style: context.text.bodySmall?.copyWith(color: today ? c.accent : c.muted),
                ),
              ),
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: done
                      ? c.accent
                      : planned
                      ? c.surface
                      : c.raised,
                  borderRadius: BorderRadius.circular(8),
                  border: done || planned ? Border.all(color: done || today ? c.accent : c.lineStrong) : null,
                ),
                child: done
                    ? Icon(Icons.check, size: 20, color: c.onAccent)
                    : skipped
                    ? Icon(Icons.remove, size: 20, color: c.muted)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
