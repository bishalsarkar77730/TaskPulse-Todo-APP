import 'dart:math';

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
import '../work_mode/work_mode_button.dart';
import 'add_task_sheet.dart';
import 'focal_card.dart';
import 'safety_note.dart';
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
    final open = list.where((t) => t['completed'] != true).length;
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: 'Add task',
        onPressed: () => showAddTask(context, now),
        child: const Icon(Icons.add),
      ),
      body: PageBody(
        bar: GlassAppBar(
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
        children: [
          TodayCard(day: now, status: status, next: nextUp(list, DateTime.now())),
          const SizedBox(height: Space.md),
          const SafetyNote(),
          const RoutinesCard(),
          const ComingUpCard(),
          if (left.isNotEmpty && db.setting(_dismissed) != date) ...[
            _LeftFromYesterday(
              left: left,
              onMove: () => _moveToToday(context, tasks, date, left),
              onDismiss: () => db.setSetting(_dismissed, date),
            ),
            const SizedBox(height: Space.lg),
          ],
          if (list.isNotEmpty) _TasksHeader(open: open, total: list.length) else const SizedBox(height: Space.sm),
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

Json? nextUp(List<Json> tasks, DateTime now) {
  final open = [
    for (final t in tasks)
      if (t['completed'] != true) t,
  ];
  if (open.isEmpty) return null;
  final minute = now.hour * 60 + now.minute;
  int at(Json t) {
    final time = parseTime(t['notif_time']);
    return time.hour * 60 + time.minute;
  }

  final timed = [
    for (final t in open)
      if (t['notif_enabled'] == true && at(t) >= minute) t,
  ]..sort((a, b) => at(a).compareTo(at(b)));
  return timed.firstOrNull ?? open.first;
}

class TodayCard extends StatelessWidget {
  const TodayCard({super.key, required this.day, required this.status, this.next});
  final DateTime day;
  final DayStatus status;
  final Json? next;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final complete = status.total > 0 && status.done == status.total;
    return FocalCard(
      child: LayoutBuilder(
        builder: (context, size) {
          final narrow = size.maxWidth < MediaQuery.textScalerOf(context).scale(250);
          final ring = status.total > 0 && !narrow;
          final date = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                DateFormat('EEEE').format(day).toUpperCase(),
                style: context.text.labelSmall?.copyWith(color: c.accentText, letterSpacing: 1.1),
              ),
              const SizedBox(height: 6),
              Semantics(
                header: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(DateFormat('d MMMM').format(day), style: context.text.displaySmall, maxLines: 1),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                status.total == 0 ? 'A clear day so far' : '${status.done} of ${status.total} done',
                style: context.text.bodyMedium?.copyWith(color: c.text2),
              ),
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: date),
                  if (ring) ...[const SizedBox(width: Space.lg), ProgressRing(share: status.share, complete: complete)],
                ],
              ),
              if (status.total > 0) ...[
                const SizedBox(height: Space.lg),
                Divider(color: c.stroke),
                const SizedBox(height: Space.md),
                _NextUp(task: next, complete: complete, narrow: narrow),
              ] else
                const SizedBox(height: Space.xs),
            ],
          );
        },
      ),
    );
  }
}

class _NextUp extends StatelessWidget {
  const _NextUp({required this.task, required this.complete, required this.narrow});
  final Json? task;
  final bool complete, narrow;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, task = this.task;
    final at = task != null && task['notif_enabled'] == true ? parseTime(task['notif_time']).format(context) : null;
    final label = Text(
      complete
          ? 'ALL DONE'
          : at == null
          ? 'NEXT UP'
          : 'NEXT UP · $at',
      style: context.text.labelSmall?.copyWith(color: c.faint, letterSpacing: 1.1),
    );
    if (task == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label,
          const SizedBox(height: 6),
          Text('Everything on today\'s list is ticked off.', style: context.text.bodyMedium?.copyWith(color: c.text2)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label,
        const SizedBox(height: 6),
        RichText(
          text: TextSpan(
            text: '${task['text'] ?? ''}',
            style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: c.text),
          ),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: narrow ? 3 : 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class ProgressRing extends StatelessWidget {
  const ProgressRing({super.key, required this.share, this.complete = false, this.size = 64});
  final double share;
  final bool complete;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _Ring(share, track: c.stroke, color: complete ? c.positive : c.accent),
            child: Center(
              child: Text(
                '${(share * 100).round()}%',
                style: context.text.titleSmall?.copyWith(fontSize: 14, letterSpacing: -0.2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring(this.share, {required this.track, required this.color});
  final double share;
  final Color track, color;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 5.0;
    final rect = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * pi, false, paint..color = track);
    if (share > 0) canvas.drawArc(rect, -pi / 2, 2 * pi * share.clamp(0.0, 1.0), false, paint..color = color);
  }

  @override
  bool shouldRepaint(_Ring old) => old.share != share || old.color != color || old.track != track;
}

class _TasksHeader extends StatelessWidget {
  const _TasksHeader({required this.open, required this.total});
  final int open, total;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, Space.sm, 2, Space.md),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Semantics(header: true, child: Text('Tasks', style: context.text.titleMedium)),
        ),
        Text(
          open == 0 ? 'All $total ticked' : '$open open',
          style: context.text.bodySmall?.copyWith(color: context.colors.text2),
        ),
      ],
    ),
  );
}

class _LeftFromYesterday extends StatelessWidget {
  const _LeftFromYesterday({required this.left, required this.onMove, required this.onDismiss});
  final List<Json> left;
  final VoidCallback onMove, onDismiss;

  static const _shown = 3;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final muted = context.text.bodyMedium?.copyWith(color: c.text2);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Icon(Icons.history, size: 18, color: c.text2),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      left.length == 1 ? '1 task left from yesterday' : '${left.length} tasks left from yesterday',
                      style: context.text.titleSmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (final t in left.take(_shown))
              Padding(
                padding: const EdgeInsets.only(left: 28, right: 8, top: 2),
                child: Text('${t['text']}', style: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            if (left.length > _shown)
              Padding(
                padding: const EdgeInsets.only(left: 28, top: 2),
                child: Text('and ${left.length - _shown} more', style: muted?.copyWith(color: c.faint)),
              ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton(onPressed: onMove, child: const Text('Move to today')),
                  TextButton(
                    onPressed: onDismiss,
                    style: TextButton.styleFrom(foregroundColor: c.text2),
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
