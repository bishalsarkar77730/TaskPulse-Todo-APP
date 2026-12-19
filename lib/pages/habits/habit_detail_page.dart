import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/garden/garden.dart';
import '../../controllers/garden/rings.dart';
import '../../controllers/garden/story.dart';
import '../../controllers/habits.dart';
import '../../controllers/plant.dart';
import '../../controllers/reminders.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/living.dart';
import '../../widgets/widgets.dart';
import '../garden/rings.dart';
import '../goals/progress_ring.dart';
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
        appBar: const GlassAppBar(large: false),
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
      body: PageBody(
        bar: GlassAppBar(
          large: false,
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
        children: [
          Text('${habit['name'] ?? ''}', style: context.text.headlineMedium),
          const SizedBox(height: 6),
          Text(
            [
              daysText(habit),
              if (part != 'Any time') part.toLowerCase(),
              if (reminder.isNotEmpty) 'reminder at ${formatTime(reminder)}',
            ].join(', '),
            style: muted,
          ),
          const SizedBox(height: Space.xl),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 4),
                  child: LivingHero(
                    plant: habitPlant(habit, habits.today),
                    voice: habitVoice(habit, habits.now(), name: db.auth.name),
                    why: goal.trim(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
                  child: HabitToday(
                    habits,
                    habit,
                    title: stats.statusLabel,
                    onToggle: () => toggleHabit(context, habits, habit),
                  ),
                ),
                if (stats.openToday || stats.skippedToday) ...[
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: stats.openToday
                          ? TextButton(
                              onPressed: () => skipHabit(context, habits, habit),
                              child: const Text('Skip today'),
                            )
                          : TextButton(onPressed: () => habits.undoSkip(id), child: const Text('Undo skip')),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (habitOnThisDay(habit, habits.today) case final memory?) OnThisDayCard(memory),
          const SizedBox(height: Space.md),
          _Numbers(stats),
          const SectionTitle('Recent days'),
          _RecentDays(habits, habit),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Tap a day you forgot to check in.', style: context.text.bodySmall?.copyWith(color: c.muted)),
          ),
          const SectionTitle('Progress'),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  Text(
                    '${stats.total} of ${countDays(stats.targetDays)} done, ${percent(stats.progress)}',
                    style: context.text.titleSmall,
                  ),
                  ProgressLine(value: stats.progress, color: stats.progress >= 1 ? c.positive : null),
                  Text(
                    'Day ${stats.dayNumber}, for $duration $unit'
                    '${start == null ? '' : ', started ${DateFormat('d MMM yyyy').format(start)}'}',
                    style: context.text.bodySmall?.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
          ),
          StoryTimeline(habitStory(habit, habits.today), today: habits.today),
          if (habitRings(habit, habits.today) case final rings when rings.isNotEmpty) ...[
            const SectionTitle('Growth rings'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Center(child: GrowthRings(rings)),
              ),
            ),
          ],
          const SectionTitle('History'),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Heatmap(counts: db.cached(('habit activity', id), () => habits.activity(habitId: id))),
            ),
          ),
        ],
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
  const _Numbers(this.stats);
  final HabitStats stats;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = context.text.labelMedium?.copyWith(color: c.faint);
    final value = context.text.headlineSmall?.copyWith(fontSize: 24, letterSpacing: -0.6);
    Widget cell(String title, String text, {bool key = false}) => Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(title, style: label),
          Text(text, style: key ? value?.copyWith(color: c.accentText) : value),
        ],
      ),
    );
    final cells = [
      cell('Current streak', countDays(stats.currentStreak), key: stats.currentStreak > 0),
      cell('Best streak', countDays(stats.bestStreak)),
      cell('Since the start', percent(stats.completionRate)),
      cell('Last 30 days', percent(stats.rate30)),
    ];
    return Card(
      child: LayoutBuilder(
        builder: (context, size) {
          final columns = size.maxWidth >= 560 ? 4 : 2;
          return Column(
            children: [
              for (var i = 0; i < cells.length; i += columns) ...[
                if (i > 0) const Divider(),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = i; j < i + columns; j++) ...[
                        if (j > i) const VerticalDivider(width: 1),
                        Expanded(child: cells[j]),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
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
        borderRadius: BorderRadius.circular(12),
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
                  style: context.text.bodySmall?.copyWith(color: today ? c.accentText : c.muted),
                ),
              ),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: done
                      ? c.accent
                      : planned
                      ? c.glass2
                      : c.raised,
                  borderRadius: BorderRadius.circular(11),
                  border: done
                      ? null
                      : planned || today
                      ? Border.all(color: today ? c.accent : c.lineStrong, width: today ? 1.5 : 1)
                      : null,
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
