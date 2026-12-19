import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/habits.dart';
import '../../controllers/tasks.dart';
import '../../controllers/weekly_review.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/sync.dart';
import '../../widgets/pause_hidden.dart';
import '../../widgets/widgets.dart';
import 'task_list.dart';

final _shown = Expando<String>();

Future<void> openWeeklyReviewWhenDue(BuildContext context, {bool resumed = false}) async {
  final db = context.read<AppDatabase>(), sync = db.sync;
  if (sync.hasDatabase && sync.enabled && (resumed || sync.state == SyncState.connecting)) {
    final settled = Completer<void>();
    void listen() {
      if (sync.state != SyncState.connecting && !settled.isCompleted) settled.complete();
    }

    sync.addListener(listen);
    await settled.future.timeout(const Duration(seconds: 8), onTimeout: () {});
    sync.removeListener(listen);
  }
  if (!context.mounted || db.userId == null) return;
  final reviews = WeeklyReviewController(db);
  if (!reviews.isDue || _shown[db] == reviews.week) return;
  final review = reviews.review();
  if (review.completed.isEmpty && review.slipped.isEmpty && review.counted.isEmpty && review.goals.isEmpty) return;
  _shown[db] = reviews.week;
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const PauseHidden(child: WeeklyReviewPage(launched: true))));
}

void openWeeklyReview(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PauseHidden(child: WeeklyReviewPage())));

class WeeklyReviewPage extends StatelessWidget {
  const WeeklyReviewPage({super.key, this.launched = false});
  final bool launched;

  static String _day(DateTime date) => DateFormat('EEE d MMM').format(date);

  Future<void> _move(BuildContext context, TaskController tasks, ReviewTask item, DateTime to) async {
    final undo = await tasks.move(item.date, {'${item.task['id']}'}, dateKey(to));
    if (context.mounted) notify(context, 'Moved to ${_day(to)}', action: 'Undo', onAction: undo);
  }

  Future<void> _finish(BuildContext context, WeeklyReviewController reviews) async {
    await reviews.finish();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), reviews = WeeklyReviewController(db), tasks = TaskController(db);
    final review = reviews.review(), plan = reviews.planDays(), c = context.colors;
    final muted = context.text.bodySmall?.copyWith(color: c.muted);
    final counted = review.counted;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && launched) unawaited(reviews.finish());
      },
      child: Scaffold(
        body: PageBody(
          bar: GlassAppBar(title: const Text('Weekly review')),
          children: [
            Text('${_day(review.start)} to ${_day(review.end)}', style: muted),
            const SizedBox(height: 4),
            Text(review.headline, style: context.text.titleMedium),
            const SizedBox(height: 16),
            TileGrid(
              minWidth: MediaQuery.textScalerOf(context).scale(140),
              children: [
                StatTile(label: 'Tasks done', value: '${review.completed.length}'),
                StatTile(
                  label: 'Slipped',
                  value: '${review.slipped.length}',
                  color: review.slipped.isEmpty ? null : c.warning,
                ),
                StatTile(label: 'Habits kept', value: counted.isEmpty ? '-' : '${review.kept} of ${counted.length}'),
                StatTile(label: 'Goals moved', value: '${review.goals.length}'),
              ],
            ),
            const SectionTitle('Plan the week ahead'),
            if (review.slipped.isEmpty)
              Text('Nothing slipped. The week ahead starts clean.', style: TextStyle(color: c.muted))
            else
              LazyRows(
                count: review.slipped.length,
                keyOf: (i) => ValueKey(('slipped', review.slipped[i].date, review.slipped[i].task['id'] ?? i)),
                row: (_, i) {
                  final item = review.slipped[i];
                  return ListTile(
                    title: Text('${item.task['text'] ?? ''}'),
                    subtitle: Text(friendlyDate(parseDate(item.date)), style: muted),
                    trailing: PopupMenuButton<void>(
                      tooltip: 'Plan',
                      icon: const Icon(Icons.more_vert),
                      itemBuilder: (_) => [
                        for (final day in plan)
                          PopupMenuItem(
                            onTap: () => _move(context, tasks, item, day),
                            child: Text('Move to ${_day(day)}'),
                          ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          onTap: () => deleteTask(context, item.date, item.task, following: false),
                          child: Text('Delete', style: TextStyle(color: c.negative)),
                        ),
                      ],
                    ),
                  );
                },
              ),
            SectionTitle('Done this week · ${review.completed.length}'),
            if (review.completed.isEmpty)
              Text('No tasks were ticked off this week.', style: TextStyle(color: c.muted))
            else
              LazyRows(
                count: review.completed.length,
                keyOf: (i) => ValueKey(('done', review.completed[i].date, review.completed[i].task['id'] ?? i)),
                row: (_, i) {
                  final item = review.completed[i];
                  return ListTile(
                    leading: Icon(Icons.check_circle, color: c.positive),
                    title: Text('${item.task['text'] ?? ''}'),
                    subtitle: Text(_day(parseDate(item.date)), style: muted),
                  );
                },
              ),
            if (review.habits.isNotEmpty) ...[
              const SectionTitle('Habits'),
              LazyRows(
                count: review.habits.length,
                keyOf: (i) => ValueKey(('habit', review.habits[i].habit['id'] ?? i)),
                row: (_, i) {
                  final h = review.habits[i], counts = h.scheduled > 0 || h.done > 0;
                  return ListTile(
                    title: Text('${h.habit['name'] ?? 'Habit'}'),
                    subtitle: Text(
                      [
                        if (counts)
                          '${h.done} of ${h.scheduled} ${h.scheduled == 1 ? 'day' : 'days'}'
                        else
                          'Not planned this week',
                        if (h.streak > 0) streakText(h.habit, h.streak),
                      ].join(' · '),
                      style: muted,
                    ),
                    trailing: counts
                        ? Tag(h.kept ? 'Kept' : 'Slipped', tone: h.kept ? Tone.positive : Tone.warning)
                        : null,
                  );
                },
              ),
            ],
            if (review.goals.isNotEmpty) ...[
              const SectionTitle('Goals moved forward'),
              LazyRows(
                count: review.goals.length,
                keyOf: (i) => ValueKey(('goal', review.goals[i].goal['id'] ?? i)),
                row: (_, i) => ListTile(
                  title: Text('${review.goals[i].goal['title'] ?? ''}'),
                  subtitle: Text(review.goals[i].progress, style: muted),
                ),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(onPressed: () => _finish(context, reviews), child: const Text('Finish review')),
          ],
        ),
      ),
    );
  }
}
