import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../controllers/tasks.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../services/notifications.dart';
import '../../widgets/widgets.dart';
import 'task_list.dart';

enum EditResult { saved, delete }

Future<EditResult?> showEditTask(BuildContext context, String date, Json task) => showFormSheet<EditResult>(
  context,
  title: 'Edit task',
  builder: (_) => [_EditTask(date: date, task: task)],
);

class _EditTask extends StatefulWidget {
  const _EditTask({required this.date, required this.task});
  final String date;
  final Json task;

  @override
  State<_EditTask> createState() => _EditTaskState();
}

class _SubtaskField {
  _SubtaskField(this.subtask) : text = TextEditingController(text: '${subtask['text'] ?? ''}');
  final Json subtask;
  final TextEditingController text;
  final focus = FocusNode();
}

class _EditTaskState extends State<_EditTask> {
  late final _text = TextEditingController(text: '${widget.task['text'] ?? ''}');
  late final _links = TextEditingController(text: linksOf(widget.task).join(', '));
  late final _subtasks = [for (final s in subtasksOf(widget.task)) _SubtaskField(s)];
  final _removed = <_SubtaskField>[];
  late bool _reminder = widget.task['notif_enabled'] == true;
  late TimeOfDay _time = parseTime(widget.task['notif_time']);
  var _saving = false;

  @override
  void dispose() {
    _text.dispose();
    _links.dispose();
    for (final s in [..._subtasks, ..._removed]) {
      s.text.dispose();
      s.focus.dispose();
    }
    super.dispose();
  }

  void _addSubtask() {
    final added = _SubtaskField(newSubtask(''));
    setState(() => _subtasks.add(added));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) added.focus.requestFocus();
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time, helpText: 'Remind me at');
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _save() async {
    final text = _text.text.trim();
    if (text.isEmpty || _saving) return;
    final renamed = text != widget.task['text'];
    var following = false;
    if (renamed && inSeries(widget.task)) {
      final answer = await askFollowing(context, 'Rename');
      if (answer == null || !mounted) return;
      following = answer;
    }
    setState(() => _saving = true);

    final links = [
      for (final link in _links.text.split(','))
        if (link.trim().isNotEmpty) link.trim(),
    ];
    final before = subtasksOf(widget.task);
    final after = [
      for (final s in _subtasks) {...s.subtask, 'text': s.text.text.trim()},
    ];
    final notifications = context.read<NotificationService>();
    final remind = _reminder && (widget.task['notif_enabled'] != true || _time != parseTime(widget.task['notif_time']));
    final saved = await TaskController(context.read<AppDatabase>()).update(
      widget.date,
      '${widget.task['id']}',
      text: renamed ? text : null,
      following: following,
      reminder: _reminder == (widget.task['notif_enabled'] == true) ? null : _reminder,
      time: _time == parseTime(widget.task['notif_time']) ? null : timeKey(_time),
      links: sameJson(links, linksOf(widget.task)) ? null : links,
      subtasks: sameJson(before, after) ? null : (before: before, after: after),
    );
    if (saved && remind) unawaited(notifications.askOnce());
    if (!mounted) return;
    if (!saved) notify(context, 'This task was deleted on another device.');
    Navigator.pop(context, EditResult.saved);
  }

  Widget _subtaskRow(int index) {
    final s = _subtasks[index];
    return Padding(
      key: ObjectKey(s),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Tooltip(
              message: 'Drag to reorder',
              child: SizedBox(
                width: 40,
                height: 48,
                child: Icon(Icons.drag_indicator, size: 20, color: context.colors.faint),
              ),
            ),
          ),
          Expanded(
            child: TextField(
              controller: s.text,
              focusNode: s.focus,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(hintText: 'Subtask'),
              onEditingComplete: _addSubtask,
            ),
          ),
          IconButton(
            tooltip: 'Remove subtask',
            icon: const Icon(Icons.close, size: 20),
            onPressed: () => setState(() => _removed.add(_subtasks.removeAt(index))),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task, c = context.colors;
    final repeat = describeTaskRepeat(task, widget.date);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          'Task',
          child: TextField(
            controller: _text,
            minLines: 1,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
          ),
        ),
        Text('Subtasks', style: context.text.bodySmall?.copyWith(color: c.muted)),
        const SizedBox(height: 6),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderStart: (_) => FocusScope.of(context).unfocus(),
          onReorderItem: (from, to) => setState(() => _subtasks.insert(to, _subtasks.removeAt(from))),
          children: [for (var i = 0; i < _subtasks.length; i++) _subtaskRow(i)],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _addSubtask,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add subtask'),
          ),
        ),
        const SizedBox(height: 8),
        RowGroup(
          children: [
            SwitchListTile(
              secondary: Icon(Icons.notifications_none, color: c.muted),
              title: const Text('Reminder'),
              value: _reminder,
              onChanged: (on) => setState(() => _reminder = on),
            ),
            if (_reminder)
              ListTile(
                leading: const Icon(Icons.schedule),
                title: Text(_time.format(context)),
                trailing: Icon(Icons.chevron_right, color: c.faint),
                onTap: _pickTime,
              ),
            if (repeat.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.repeat),
                title: Text(repeat),
                subtitle: inSeries(task)
                    ? Text('Only a new name can also change the following days.', style: TextStyle(color: c.muted))
                    : null,
              ),
            for (final link in linksOf(task))
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: Text(link, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => _open(link),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Field(
          'Links',
          child: TextField(
            controller: _links,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'Separate links with commas'),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            IconButton(
              tooltip: 'Delete task',
              icon: Icon(Icons.delete_outline, color: c.negative),
              onPressed: () => Navigator.pop(context, EditResult.delete),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _saving || _text.text.trim().isEmpty ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _open(String link) async {
    final url = Uri.tryParse(link.contains(':') ? link : 'https://$link');
    var opened = false;
    try {
      opened = url != null && await launchUrl(url, mode: LaunchMode.externalApplication);
    } on Exception {}
    if (!opened && mounted) notify(context, 'Couldn\'t open this link.');
  }
}
