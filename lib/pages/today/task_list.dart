import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/tasks.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'edit_task_sheet.dart';

TimeOfDay parseTime(Object? value) {
  if ([for (final part in '$value'.split(':')) int.tryParse(part)] case [
    final int hour,
    final int minute,
  ] when hour >= 0 && hour < 24 && minute >= 0 && minute < 60) {
    return TimeOfDay(hour: hour, minute: minute);
  }
  return const TimeOfDay(hour: 9, minute: 0);
}

String timeKey(TimeOfDay time) => '${'${time.hour}'.padLeft(2, '0')}:${'${time.minute}'.padLeft(2, '0')}';

Future<bool?> askFollowing(BuildContext context, String verb) => showDialog<bool>(
  context: context,
  builder: (context) => SimpleDialog(
    title: Text('$verb repeating task'),
    children: [
      for (final (following, label) in [(false, 'Only this day'), (true, 'This and following days')])
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          title: Text(label),
          onTap: () => Navigator.pop(context, following),
        ),
    ],
  ),
);

Future<void> deleteTask(BuildContext context, String date, Json task, {required bool following}) async {
  final undo = await TaskController(context.read<AppDatabase>()).delete(date, '${task['id']}', following: following);
  if (undo == null || !context.mounted) return;
  notify(context, following ? 'Deleted from this day on' : 'Task deleted', action: 'Undo', onAction: undo);
}

Widget taskRows(
  BuildContext context, {
  required String date,
  required List<Json> tasks,
  required Widget empty,
  EdgeInsets padding = EdgeInsets.zero,
}) {
  if (tasks.isEmpty) return Padding(padding: padding, child: empty);

  Future<void> edit(Json task) async {
    if (await showEditTask(context, date, task) != EditResult.delete || !context.mounted) return;
    final following = inSeries(task) ? await askFollowing(context, 'Delete') : false;
    if (following != null && context.mounted) await deleteTask(context, date, task, following: following);
  }

  Key keyOf(int i) => ValueKey((date, tasks[i]['id'] ?? i));
  return LazyRows(
    padding: padding,
    count: tasks.length,
    keyOf: keyOf,
    row: (_, i) => _SwipeToDelete(
      key: keyOf(i),
      task: tasks[i],
      onDelete: (following) => deleteTask(context, date, tasks[i], following: following),
      child: _TaskRow(date: date, task: tasks[i], onEdit: () => edit(tasks[i])),
    ),
  );
}

class _SwipeToDelete extends StatefulWidget {
  const _SwipeToDelete({super.key, required this.task, required this.onDelete, required this.child});
  final Json task;
  final void Function(bool following) onDelete;
  final Widget child;

  @override
  State<_SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<_SwipeToDelete> {
  var _following = false;

  @override
  Widget build(BuildContext context) => Dismissible(
    key: widget.key!,
    direction: DismissDirection.endToStart,
    background: ColoredBox(
      color: context.colors.negative,
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Icon(Icons.delete_outline, color: context.colors.onAccent),
        ),
      ),
    ),
    confirmDismiss: (_) async {
      if (!inSeries(widget.task)) return true;
      final following = await askFollowing(context, 'Delete');
      _following = following ?? false;
      return following != null;
    },
    onDismissed: (_) => widget.onDelete(_following),
    child: widget.child,
  );
}

class _TaskRow extends StatefulWidget {
  const _TaskRow({required this.date, required this.task, required this.onEdit});
  final String date;
  final Json task;
  final VoidCallback onEdit;

  @override
  State<_TaskRow> createState() => _TaskRowState();
}

class _TaskRowState extends State<_TaskRow> with AutomaticKeepAliveClientMixin {
  bool? _open;

  @override
  bool get wantKeepAlive => _open != null;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final task = widget.task, id = '${task['id']}', c = context.colors;
    final tasks = TaskController(context.read<AppDatabase>());
    final done = task['completed'] == true, subtasks = subtasksOf(task);
    final open = _open ?? !done;
    final repeat = describeTaskRepeat(task, widget.date);

    Widget detail(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: c.faint),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text, style: context.text.bodySmall?.copyWith(color: c.muted)),
        ),
      ],
    );
    final details = [
      if (task['notif_enabled'] == true)
        detail(Icons.notifications_none, parseTime(task['notif_time']).format(context)),
      if (repeat.isNotEmpty) detail(Icons.repeat, repeat),
      if (linksOf(task) case final links when links.isNotEmpty)
        detail(Icons.link, links.length == 1 ? '1 link' : '${links.length} links'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: widget.onEdit,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 2),
                child: Checkbox(
                  shape: const CircleBorder(),
                  value: done,
                  semanticLabel: '${task['text']}',
                  onChanged: (on) => tasks.toggle(widget.date, id, on!),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 14, 12, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text('${task['text'] ?? ''}', style: _style(context, done, context.text.bodyLarge)),
                      if (details.isNotEmpty) Wrap(spacing: 12, runSpacing: 2, children: details),
                    ],
                  ),
                ),
              ),
              if (subtasks.isNotEmpty)
                TextButton(
                  onPressed: () {
                    setState(() => _open = !open);
                    updateKeepAlive();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: c.muted,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: Semantics(
                    expanded: open,
                    label:
                        'Subtasks, ${subtasks.where((s) => s['completed'] == true).length} of ${subtasks.length} done',
                    excludeSemantics: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${subtasks.where((s) => s['completed'] == true).length}/${subtasks.length}'),
                        Icon(open ? Icons.expand_less : Icons.expand_more, size: 18),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (open && subtasks.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 36, bottom: 8),
            child: Column(
              children: [
                for (final s in subtasks)
                  InkWell(
                    excludeFromSemantics: true,
                    onTap: () => tasks.toggleSubtask(widget.date, id, '${s['id']}', s['completed'] != true),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 44,
                          child: Checkbox(
                            shape: const CircleBorder(),
                            value: s['completed'] == true,
                            semanticLabel: '${s['text']}',
                            onChanged: (on) => tasks.toggleSubtask(widget.date, id, '${s['id']}', on!),
                          ),
                        ),
                        Expanded(
                          child: ExcludeSemantics(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(0, 12, 12, 8),
                              child: Text(
                                '${s['text'] ?? ''}',
                                style: _style(context, s['completed'] == true, context.text.bodyMedium),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  static TextStyle? _style(BuildContext context, bool done, TextStyle? style) => done
      ? style?.copyWith(
          color: context.colors.faint,
          decoration: TextDecoration.lineThrough,
          decorationColor: context.colors.faint,
        )
      : style;
}
