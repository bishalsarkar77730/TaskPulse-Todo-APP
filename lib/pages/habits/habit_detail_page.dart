import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/habits.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';
import 'habit_actions.dart';
import 'heatmap.dart';

class HabitDetailPage extends StatelessWidget {
  const HabitDetailPage(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final habits = HabitsController(context.watch<AppDatabase>()), habit = habits.get(id);
    if (habit == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.repeat, title: 'Habit deleted', message: 'It is no longer in your list.'),
      );
    }
    final c = context.colors;
    final stats = habits.stats(habit), start = parseDay(habit['start_date']);
    final duration = habit['duration'] ?? 30, units = '${habit['unit'] ?? 'Days'}'.toLowerCase();
    final unit = duration == 1 && units.endsWith('s') ? units.substring(0, units.length - 1) : units;
    final goal = '${habit['goal'] ?? ''}';

    return Scaffold(
      appBar: AppBar(title: const Text('Habit'), actions: [
        IconButton(
          tooltip: 'Edit habit',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => showHabitForm(context, habit),
        ),
        PopupMenuButton<VoidCallback>(
          tooltip: 'More',
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            PopupMenuItem(value: () => restartHabit(context, habits, habit), child: const Text('Restart from today')),
            PopupMenuItem(
              value: () {
                notify(context, 'Habit deleted', action: 'Undo', onAction: () => habits.undoDelete(id));
                Navigator.pop(context);
                habits.delete(id);
              },
              child: const Text('Delete'),
            ),
          ],
        ),
      ]),
      body: PageBody(children: [
        Text('${habit['name'] ?? ''}', style: context.text.headlineSmall),
        if (goal.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(goal)),
        const SizedBox(height: 4),
        Text('For $duration $unit${start == null ? '' : ', started ${DateFormat('d MMM yyyy').format(start)}'}',
            style: TextStyle(color: c.muted)),
        const SizedBox(height: 16),
        if (stats.checkedToday)
          OutlinedButton.icon(
            onPressed: () => habits.toggleCheckin(id),
            icon: Icon(Icons.check_circle, color: c.positive),
            label: const Text('Checked in today'),
          )
        else ...[
          FilledButton.icon(
            onPressed: () => habits.toggleCheckin(id),
            icon: const Icon(Icons.check),
            label: const Text('Check in for today'),
          ),
          if (stats.status != HabitStatus.onTrack)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(stats.statusLabel, style: TextStyle(color: statusColor(context, stats.status))),
            ),
          if (stats.lapsed)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton(
                  onPressed: () => restartHabit(context, habits, habit),
                  child: const Text('Restart from today'),
                ),
              ),
            ),
        ],
        const SectionTitle('Recent days'),
        _RecentDays(habits, id, checkinDates(habit)),
        const SectionTitle('Progress'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
              Text('${stats.total} of ${plural(stats.targetDays, 'day')} done, ${percent(stats.progress)}',
                  style: context.text.titleSmall),
              LinearProgressIndicator(value: stats.progress, color: stats.progress >= 1 ? c.positive : null),
              Text('Day ${stats.dayNumber}', style: context.text.bodySmall?.copyWith(color: c.muted)),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        TileGrid(minWidth: 140, children: [
          StatTile(label: 'Current streak', value: plural(stats.currentStreak, 'day')),
          StatTile(label: 'Best streak', value: plural(stats.bestStreak, 'day')),
          StatTile(label: 'Since the start', value: percent(stats.completionRate)),
          StatTile(label: 'Last 30 days', value: percent(stats.rate30)),
        ]),
        const SectionTitle('History'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Heatmap(counts: habits.activity(habitId: id)),
          ),
        ),
      ]),
    );
  }
}

/// Up to a week of days to tick, as many as leave room for a finger.
class _RecentDays extends StatelessWidget {
  const _RecentDays(this.habits, this.id, this.checked);
  final HabitsController habits;
  final String id;
  final Set<DateTime> checked;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, size) => Row(children: [
          for (final day in habits.recentDays((size.maxWidth / 46).floor().clamp(1, 7)))
            Expanded(child: _day(context, day, checked.contains(day))),
        ]),
      );

  Widget _day(BuildContext context, DateTime day, bool done) {
    final c = context.colors, today = day == habits.today;
    void toggle() => habits.toggleCheckin(id, day);
    return Semantics(
      button: true,
      checked: done,
      label: DateFormat('EEEE d MMMM').format(day),
      excludeSemantics: true,
      onTap: toggle,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: toggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(spacing: 6, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${DateFormat('EEE').format(day)}\n${day.day}',
                textAlign: TextAlign.center,
                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4), // seven in a row
                style: context.text.bodySmall?.copyWith(color: today ? c.accent : c.muted),
              ),
            ),
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: done ? c.accent : c.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: done || today ? c.accent : c.lineStrong),
              ),
              child: done ? Icon(Icons.check, size: 20, color: c.onAccent) : null,
            ),
          ]),
        ),
      ),
    );
  }
}
