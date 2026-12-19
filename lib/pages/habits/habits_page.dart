import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/habits.dart';
import '../../controllers/plant.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/moments.dart';
import '../../widgets/plant.dart';
import '../../widgets/widgets.dart';
import '../garden/garden_page.dart';
import '../goals/progress_ring.dart';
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
      floatingActionButton: all.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showHabitForm(context),
              icon: const Icon(Icons.add),
              label: const Text('Add habit'),
            ),
      body: PageBody(
        bar: GlassAppBar(title: const Text('Habits')),
        children: [
          if (all.isEmpty)
            EmptyState(
              icon: Icons.repeat,
              title: 'No habits yet',
              message: 'Add something you want to do regularly, like reading or a short walk.',
              action: FilledButton(onPressed: () => showHabitForm(context), child: const Text('Add habit')),
            )
          else ...[
            _Hero(
              summary,
              habits.board(),
              routinesDone: routines.where((h) => habits.stats(h).checkedToday).length,
              activity: db.cached('habits activity', habits.activity),
              peak: all.length,
              plants: [for (final h in all) habitPlant(h, habits.today)],
            ),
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
          ],
        ],
      ),
    );
  }
}

void _open(BuildContext context, Json habit) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HabitDetailPage('${habit['id']}')));

class _Hero extends StatelessWidget {
  const _Hero(
    this.summary,
    this.board, {
    required this.routinesDone,
    required this.activity,
    required this.peak,
    required this.plants,
  });
  final List<PlantState> plants;
  final HabitsSummary summary;
  final HabitsBoard board;
  final int routinesDone, peak;
  final Map<DateTime, int> activity;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, left = summary.leftToday, done = board.done.length + routinesDone;
    final planned = left + done;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    left > 0
                        ? '$left left today'
                        : done > 0
                        ? 'All done for today'
                        : 'Nothing planned today',
                    style: context.text.headlineSmall,
                  ),
                ),
                if (planned > 0) ...[
                  const SizedBox(width: Space.lg),
                  Semantics(
                    label: '$done of $planned checked in',
                    excludeSemantics: true,
                    child: ProgressRing(
                      value: done / planned,
                      size: 60,
                      thickness: 6,
                      duration: 500,
                      color: left == 0 ? c.positive : c.accent,
                      child: Text('$done/$planned', style: context.text.titleSmall),
                    ),
                  ),
                ],
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.lg),
              child: Divider(),
            ),
            _Streaks(summary),
            const SizedBox(height: Space.xl),
            Heatmap(counts: activity, peak: peak),
            const SizedBox(height: Space.md),
            _GardenStrip(plants),
          ],
        ),
      ),
    );
  }
}

class _GardenStrip extends StatelessWidget {
  const _GardenStrip(this.plants);
  final List<PlantState> plants;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final needs = plants.where((p) => !p.recovering && p.health <= 2).length;
    return Semantics(
      button: true,
      label: 'Open your garden. ${plants.length} plants${needs > 0 ? ', $needs need you' : ''}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.control),
        onTap: () => openGarden(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final fit = max(1, (box.maxWidth / 34).floor());
                    return Row(
                      children: [
                        for (final p in plants.take(fit)) SizedBox(width: 34, child: SmallPlant(p, size: 40, label: false)),
                      ],
                    );
                  },
                ),
              ),
              Text('Garden', style: context.text.labelLarge?.copyWith(color: c.accentText)),
              Icon(Icons.chevron_right, color: c.accentText),
            ],
          ),
        ),
      ),
    );
  }
}

class _Streaks extends StatelessWidget {
  const _Streaks(this.summary);
  final HabitsSummary summary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, best = summary.bestStreak;
    final label = context.text.labelMedium?.copyWith(color: c.faint);
    final big = context.text.headlineLarge?.copyWith(fontSize: 30, letterSpacing: -0.8, height: 1.1);
    final unit = context.text.titleSmall?.copyWith(color: c.text2, fontWeight: FontWeight.w500);
    Widget metric(String title, Widget value, Widget? caption) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(title, style: label),
        value,
        ?caption,
      ],
    );
    final streak = metric(
      'Longest current streak',
      best > 0
          ? Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$best',
                    style: big?.copyWith(color: c.accentText),
                  ),
                  TextSpan(text: best == 1 ? ' day' : ' days', style: unit),
                ],
              ),
            )
          : Text('No active streak', style: context.text.titleMedium?.copyWith(color: c.text2)),
      best > 0 && summary.bestName.isNotEmpty
          ? RichText(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textScaler: MediaQuery.textScalerOf(context),
              text: TextSpan(
                text: summary.bestName,
                style: context.text.bodySmall?.copyWith(color: c.text2),
              ),
            )
          : null,
    );
    final rate = metric(
      'Last 30 days',
      Text.rich(
        TextSpan(
          children: [
            TextSpan(text: percent(summary.rate30).replaceAll('%', ''), style: big),
            TextSpan(text: '%', style: unit),
          ],
        ),
      ),
      Text('of planned days', style: context.text.bodySmall?.copyWith(color: c.text2)),
    );
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth < 280 || MediaQuery.textScalerOf(context).scale(10) > 15) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: Space.lg, children: [streak, rate]);
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: streak),
              const VerticalDivider(width: 33),
              Expanded(child: rate),
            ],
          ),
        );
      },
    );
  }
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
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
        child: HabitToday(
          habits,
          habit,
          title: '${habit['name'] ?? ''}',
          onToggle: onToggle,
          check: 52,
          leading: SmallPlant(habitPlant(habit, habits.today)),
        ),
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
      leading: SmallPlant(habitPlant(habit, habits.today), size: 40),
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
      leading: SmallPlant(habitPlant(habit, habits.today), size: 40),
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
  const HabitToday(
    this.habits,
    this.habit, {
    super.key,
    required this.title,
    required this.onToggle,
    this.check = 64,
    this.leading,
  });
  final HabitsController habits;
  final Json habit;
  final String title;
  final VoidCallback onToggle;
  final double check;
  final Widget? leading;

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
        if (tonight) NumberRing(from: streak, to: 0, whole: streak, size: 48) else ?leading,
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
          size: check,
        ),
      ],
    );
  }
}
