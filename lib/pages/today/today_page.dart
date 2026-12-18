import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/tasks.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/refresh.dart';
import '../../widgets/widgets.dart';
import '../habits/routines_card.dart';
import '../reminders/special_dates.dart';
import '../settings/safety_banner.dart';
import '../work_mode/work_mode_button.dart';
import 'add_task_sheet.dart';
import 'task_list.dart';
import 'weekly_review_page.dart';

class TodayPage extends StatelessWidget {
  const TodayPage({super.key});
  static const _dismissed = 'left_from_yesterday_dismissed';

  Future<void> _copy(BuildContext context, TaskController tasks, String date) async {
    final count = await tasks.copyToTomorrow(date);
    if (context.mounted && count > 0) {
      notify(context, count == 1 ? '1 task copied to tomorrow' : '$count tasks copied to tomorrow');
    }
  }

  Future<void> _moveToToday(BuildContext context, TaskController tasks, String date, List<Json> left) async {
    final yesterday = dateKey(addDays(parseDate(date), -1));
    final undo = await tasks.move(yesterday, {for (final t in left) '${t['id']}'}, date);
    if (!context.mounted) return;
    notify(
      context,
      left.length == 1 ? 'Moved to today' : '${left.length} tasks moved to today',
      action: 'Undo',
      onAction: undo,
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), tasks = TaskController(db);
    final date = today(), now = parseDate(date);
    final list = tasks.day(date), left = tasks.leftFromDayBefore(date), copied = tasks.isCopied(date);
    final status = TaskController.statusOf(date, list);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Today'),
        actions: [
          const WorkModeButton(),
          const RefreshButton(),
          PopupMenuButton<void>(
            tooltip: 'More',
            itemBuilder: (_) => [
              PopupMenuItem(
                enabled: list.isNotEmpty && !copied,
                onTap: () => _copy(context, tasks, date),
                child: Text(copied ? 'Copied to tomorrow' : 'Copy to tomorrow'),
              ),
              PopupMenuItem(onTap: () => openWeeklyReview(context), child: const Text('Weekly review')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: 'Add task',
        onPressed: () => showAddTask(context, now),
        child: const Icon(Icons.add),
      ),
      body: PageBody(
        children: [
          const SafetyBanner(),
          Text(DateFormat('EEEE, d MMMM').format(now), style: context.text.titleMedium),
          if (status.total > 0) ...[const SizedBox(height: 10), DayProgress(status)],
          const SizedBox(height: 16),
          const RoutinesCard(),
          const ComingUpCard(),
          if (left.isNotEmpty && db.setting(_dismissed) != date) ...[
            _LeftFromYesterday(
              left: left,
              onMove: () => _moveToToday(context, tasks, date, left),
              onDismiss: () => db.setSetting(_dismissed, date),
            ),
            const SizedBox(height: 16),
          ],
          taskRows(
            context,
            date: date,
            tasks: list,
            empty: const EmptyState(
              icon: Icons.check_circle_outline,
              title: 'Nothing planned for today',
              message: 'Add a task, or pick a day in the calendar to plan ahead.',
            ),
          ),
        ],
      ),
    );
  }
}

class DayProgress extends StatelessWidget {
  const DayProgress(this.status, {super.key});
  final DayStatus status;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExcludeSemantics(
        child: LinearProgressIndicator(
          value: status.share,
          color: status.done == status.total ? context.colors.positive : null,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        '${status.done} of ${status.total} done',
        style: context.text.bodySmall?.copyWith(color: context.colors.muted),
      ),
    ],
  );
}

class _LeftFromYesterday extends StatelessWidget {
  const _LeftFromYesterday({required this.left, required this.onMove, required this.onDismiss});
  final List<Json> left;
  final VoidCallback onMove, onDismiss;

  static const _shown = 3;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: context.colors.muted);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              left.length == 1 ? '1 task left from yesterday' : '${left.length} tasks left from yesterday',
              style: context.text.titleSmall,
            ),
            const SizedBox(height: 4),
            for (final t in left.take(_shown))
              Padding(
                padding: const EdgeInsets.only(right: 8, top: 2),
                child: Text('${t['text']}', style: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            if (left.length > _shown) Text('and ${left.length - _shown} more', style: muted),
            const SizedBox(height: 4),
            Transform.translate(
              offset: const Offset(-12, 0),
              child: Wrap(
                children: [
                  TextButton(onPressed: onMove, child: const Text('Move to today')),
                  TextButton(
                    onPressed: onDismiss,
                    style: TextButton.styleFrom(foregroundColor: context.colors.muted),
                    child: const Text('Leave them'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
