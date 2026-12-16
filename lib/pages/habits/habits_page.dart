import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../controllers/habits.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'habit_actions.dart';
import 'habit_detail_page.dart';
import 'heatmap.dart';

class HabitsPage extends StatelessWidget {
  const HabitsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final habits = HabitsController(context.watch<AppDatabase>()), all = habits.habits();
    return Scaffold(
      appBar: AppBar(title: const Text('Habits')),
      floatingActionButton: all.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showHabitForm(context),
              icon: const Icon(Icons.add),
              label: const Text('Add habit'),
            ),
      body: PageBody(children: [
        if (all.isEmpty)
          EmptyState(
            icon: Icons.repeat,
            title: 'No habits yet',
            message: 'Add something you want to do every day, like reading or a short walk.',
            action: FilledButton(onPressed: () => showHabitForm(context), child: const Text('Add habit')),
          )
        else ...[
          _Summary(habits.summary()),
          for (final habit in all)
            Padding(padding: const EdgeInsets.only(top: 10), child: _HabitCard(habits, habit)),
          const SectionTitle('All habits'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Heatmap(counts: habits.activity(), peak: all.length),
            ),
          ),
        ],
      ]),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.summary);
  final HabitsSummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
          Text('${s.doneToday} of ${s.count} done today', style: context.text.titleMedium),
          LinearProgressIndicator(
            value: s.doneToday / s.count,
            color: s.doneToday == s.count ? context.colors.positive : null,
          ),
          Text(
            [
              s.bestStreak > 0
                  ? 'Longest current streak: ${plural(s.bestStreak, 'day')}, ${s.bestName}'
                  : 'No active streak',
              '${percent(s.rate30)} of the last 30 days',
              if (s.lapsed > 0) '${s.lapsed} lapsed',
            ].join(' · '),
            style: context.text.bodySmall?.copyWith(color: context.colors.muted),
          ),
        ]),
      ),
    );
  }
}

class _HabitCard extends StatelessWidget {
  const _HabitCard(this.habits, this.habit);
  final HabitsController habits;
  final Json habit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, small = context.text.bodySmall;
    final stats = habits.stats(habit), days = checkinDates(habit), week = habits.recentDays();
    final id = '${habit['id']}', name = '${habit['name'] ?? ''}';
    return Card(
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HabitDetailPage(id))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(stats.statusLabel, style: small?.copyWith(color: statusColor(context, stats.status))),
                const SizedBox(height: 10),
                Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Semantics(
                    label: 'Checked in on ${week.where(days.contains).length} of the last 7 days',
                    child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
                      for (final day in week)
                        Container(
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            color: days.contains(day) ? c.accent : c.raised,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: days.contains(day) || day == habits.today ? c.accent : c.lineStrong),
                          ),
                        ),
                    ]),
                  ),
                  Text(stats.currentStreak > 0 ? '${plural(stats.currentStreak, 'day')} in a row' : 'No streak',
                      style: small?.copyWith(color: c.muted)),
                ]),
              ]),
            ),
            const SizedBox(width: 10),
            _CheckInButton(
              label: stats.checkedToday ? 'Undo today\'s check-in: $name' : 'Check in for today: $name',
              checked: stats.checkedToday,
              onTap: () => habits.toggleCheckin(id),
            ),
          ]),
        ),
      ),
    );
  }
}

class _CheckInButton extends StatelessWidget {
  const _CheckInButton({required this.label, required this.checked, required this.onTap});
  final String label;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: label,
      child: Material(
        color: checked ? c.accent : c.surface,
        shape: CircleBorder(side: BorderSide(color: checked ? c.accent : c.lineStrong, width: 1.5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox.square(
            dimension: 56,
            child: Icon(Icons.check, size: 28, color: checked ? c.onAccent : c.faint),
          ),
        ),
      ),
    );
  }
}
