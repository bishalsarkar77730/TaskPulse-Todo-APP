import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/habits.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/moments.dart';
import '../../widgets/widgets.dart';
import 'habit_actions.dart';
import 'habit_detail_page.dart';
import 'heatmap.dart';

class HabitsPage extends StatefulWidget {
  const HabitsPage({super.key});

  @override
  State<HabitsPage> createState() => _HabitsPageState();
}

class _HabitsPageState extends State<HabitsPage> {
  static const _fewRows = 12;
  final _settling = <String, Timer>{};

  @override
  void dispose() {
    for (final timer in _settling.values) {
      timer.cancel();
    }
    super.dispose();
  }

  void _toggle(HabitsController habits, Json habit) {
    final id = '${habit['id']}', checked = habits.stats(habit).checkedToday;
    if (!checked) {
      _settling.remove(id)?.cancel();
      _settling[id] = Timer(const Duration(milliseconds: 1400), () => setState(() => _settling.remove(id)));
    }
    toggleHabit(context, habits, habit);
  }

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), habits = HabitsController(db), all = habits.habits();
    final board = habits.board(keep: _settling.keys.toSet()), summary = db.cached('habits summary', habits.summary);
    Widget openRow(Json habit) => Padding(
      key: ValueKey(habit['id']),
      padding: const EdgeInsets.only(bottom: 10),
      child: _OpenHabit(habits, habit, onToggle: () => _toggle(habits, habit)),
    );
    final routines = habits.routines();
    final few = board.left.fold(0, (sum, part) => sum + part.$2.length) <= _fewRows;
    final open = [
      for (final (part, some) in board.left) ...[
        if (board.left.length > 1 || part != '') SectionTitle(timeOfDayNames[part]!) else const SizedBox(height: 12),
        if (few)
          for (final habit in some) openRow(habit)
        else
          LazyRows(
            card: false,
            count: some.length,
            keyOf: (i) => ValueKey(some[i]['id']),
            row: (_, i) => openRow(some[i]),
          ),
      ],
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Habits')),
      floatingActionButton: all.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showHabitForm(context),
              icon: const Icon(Icons.add),
              label: const Text('Add habit'),
            ),
      body: PageBody(
        children: [
          if (all.isEmpty)
            EmptyState(
              icon: Icons.repeat,
              title: 'No habits yet',
              message: 'Add something you want to do regularly, like reading or a short walk.',
              action: FilledButton(onPressed: () => showHabitForm(context), child: const Text('Add habit')),
            )
          else ...[
            _Today(summary, habits.board(), routinesDone: routines.where((h) => habits.stats(h).checkedToday).length),
            if (few && hasMotion(context))
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                alignment: Alignment.topCenter,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: open),
              )
            else
              ...open,
            if (routines.isNotEmpty) ...[
              const SectionTitle('Routines'),
              LazyRows(
                count: routines.length,
                keyOf: (i) => ValueKey(('routine', routines[i]['id'])),
                row: (_, i) => _RoutineHabit(habits, routines[i], onToggle: () => _toggle(habits, routines[i])),
              ),
            ],
            for (final (title, some) in [('Done today', board.done), ('Not planned today', board.other)])
              if (some.isNotEmpty) ...[
                SectionTitle(title),
                LazyRows(
                  count: some.length,
                  keyOf: (i) => ValueKey(some[i]['id']),
                  row: (_, i) => _QuietHabit(habits, some[i], onToggle: () => _toggle(habits, some[i])),
                ),
              ],
            const SectionTitle('All habits'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    _Summary(summary),
                    Heatmap(counts: db.cached('habits activity', habits.activity), peak: all.length),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

void _open(BuildContext context, Json habit) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HabitDetailPage('${habit['id']}')));

class _Today extends StatelessWidget {
  const _Today(this.summary, this.board, {this.routinesDone = 0});
  final HabitsSummary summary;
  final HabitsBoard board;
  final int routinesDone;

  @override
  Widget build(BuildContext context) {
    final left = summary.leftToday, done = board.done.length + routinesDone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Text(
          left > 0
              ? '$left left today'
              : done > 0
              ? 'All done for today'
              : 'Nothing planned today',
          style: context.text.headlineSmall,
        ),
        if (left + done > 0)
          TweenAnimationBuilder(
            tween: Tween(end: done / (left + done)),
            duration: motion(context, 500),
            curve: Curves.easeOut,
            builder: (context, value, _) =>
                LinearProgressIndicator(value: value, color: left == 0 ? context.colors.positive : null),
          ),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.summary);
  final HabitsSummary summary;

  @override
  Widget build(BuildContext context) => Text(
    [
      summary.bestStreak > 0
          ? 'Longest current streak: ${countDays(summary.bestStreak)}, ${summary.bestName}'
          : 'No active streak',
      '${percent(summary.rate30)} of the last 30 days',
    ].join(' · '),
    style: context.text.bodySmall?.copyWith(color: context.colors.muted),
  );
}

class _OpenHabit extends StatelessWidget {
  const _OpenHabit(this.habits, this.habit, {required this.onToggle});
  final HabitsController habits;
  final Json habit;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: () => _open(context, habit),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        child: HabitToday(habits, habit, title: '${habit['name'] ?? ''}', onToggle: onToggle),
      ),
    ),
  );
}

class _QuietHabit extends StatelessWidget {
  const _QuietHabit(this.habits, this.habit, {required this.onToggle});
  final HabitsController habits;
  final Json habit;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final stats = habits.stats(habit), name = '${habit['name'] ?? ''}';
    final next = habits.nextDay(habit), tomorrow = next.difference(habits.today).inDays == 1;
    return ListTile(
      onTap: () => _open(context, habit),
      title: Text(name),
      subtitle: Text(
        stats.checkedToday
            ? streakText(habit, stats.currentStreak)
            : stats.skippedToday
            ? 'Skipped today'
            : 'Next ${tomorrow ? 'tomorrow' : 'on ${DateFormat('EEEE').format(next)}'}',
        style: context.text.bodySmall?.copyWith(color: context.colors.muted),
      ),
      trailing: stats.checkedToday
          ? CheckCircle(label: 'Undo today\'s check-in: $name', checked: true, onTap: onToggle, size: 44)
          : stats.skippedToday
          ? TextButton(onPressed: () => habits.undoSkip('${habit['id']}'), child: const Text('Undo skip'))
          : null,
    );
  }
}

class _RoutineHabit extends StatelessWidget {
  const _RoutineHabit(this.habits, this.habit, {required this.onToggle});
  final HabitsController habits;
  final Json habit;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final stats = habits.stats(habit), name = '${habit['name'] ?? ''}';
    return ListTile(
      onTap: () => _open(context, habit),
      title: Text(name),
      subtitle: Text(
        [
          routineNames[habit['time_of_day']] ?? routineNames['']!,
          if (stats.currentStreak > 0) streakText(habit, stats.currentStreak) else stats.statusLabel,
        ].join(' · '),
        style: context.text.bodySmall?.copyWith(color: context.colors.muted),
      ),
      trailing: stats.plannedToday || stats.checkedToday
          ? CheckCircle(
              label: '${stats.checkedToday ? 'Undo today\'s check-in' : 'Check in for today'}: $name',
              checked: stats.checkedToday,
              onTap: onToggle,
              size: 44,
            )
          : null,
    );
  }
}

class HabitToday extends StatelessWidget {
  const HabitToday(this.habits, this.habit, {super.key, required this.title, required this.onToggle});
  final HabitsController habits;
  final Json habit;
  final String title;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, small = context.text.bodySmall?.copyWith(color: c.muted);
    final stats = habits.stats(habit), tonight = habits.endsTonight(stats), streak = stats.currentStreak;
    final text = tonight
        ? 'Your streak of ${countDays(streak)} ends at midnight.'
        : stats.note.isNotEmpty
        ? stats.note
        : streak > 0
        ? streakText(habit, streak)
        : stats.statusLabel;
    return Row(
      spacing: 12,
      children: [
        if (tonight) NumberRing(from: streak, to: 0, whole: streak, size: 48),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              Text(title, style: context.text.titleMedium),
              Text(text, style: tonight ? small?.copyWith(color: c.warning) : small),
            ],
          ),
        ),
        CheckCircle(
          label: '${stats.checkedToday ? 'Undo today\'s check-in' : 'Check in for today'}: ${habit['name'] ?? ''}',
          checked: stats.checkedToday,
          onTap: onToggle,
        ),
      ],
    );
  }
}
