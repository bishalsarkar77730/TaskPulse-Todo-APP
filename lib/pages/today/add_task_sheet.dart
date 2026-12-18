import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/natural_dates.dart';
import '../../controllers/tasks.dart';
import '../../controllers/voice_text.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../services/notifications.dart';
import '../../services/voice_input.dart';
import '../../widgets/widgets.dart';
import 'repeat_sheet.dart';
import 'task_list.dart';

Future<void> showAddTask(BuildContext context, DateTime date, {String heard = ''}) async {
  final added = await showFormSheet<DateTime>(
    context,
    title: 'Add task',
    builder: (_) => [_AddTask(date: date, heard: heard)],
  );
  if (added == null || added == dateOnly(date) || !context.mounted) return;
  final label = friendlyDate(added);
  notify(context, 'Added to ${const {'Today', 'Tomorrow'}.contains(label) ? label.toLowerCase() : label}');
}

class _AddTask extends StatefulWidget {
  const _AddTask({required this.date, this.heard = ''});
  final DateTime date;
  final String heard;

  @override
  State<_AddTask> createState() => _AddTaskState();
}

class _AddTaskState extends State<_AddTask> {
  late final _input = TextEditingController(text: spokenTask(widget.heard));
  final _focus = FocusNode();
  var _voice = false, _listening = false;

  @override
  void initState() {
    super.initState();
    VoiceInput.available().then((on) {
      if (on && mounted) setState(() => _voice = true);
    });
  }

  Future<void> _listen() async {
    if (_listening) return;
    setState(() => _listening = true);
    final heard = await VoiceInput.listen();
    if (!mounted) return;
    final text = heard == null ? '' : spokenTask(heard);
    if (text.isNotEmpty) {
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    setState(() => _listening = false);
    _focus.requestFocus();
  }

  DateTime? _date;
  ({String? at})? _time;
  RepeatChoice? _repeat;
  var _saving = false;

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  ({String text, DateTime date, String? time, Json? repeat, bool recognised}) get _draft {
    final typed = parseEntry(_input.text, defaultDate: _date ?? widget.date);
    var date = _date ?? parseDate(typed.date);
    final repeat = _repeat == null ? typed.repeat : _repeat!.ruleFor(date);
    if (repeat != null) date = firstOccurrence(repeat, date);
    return (
      text: typed.text,
      date: date,
      time: _time == null ? typed.time : _time!.at,
      repeat: repeat,
      recognised: typed.hasDate || typed.time != null || typed.repeat != null,
    );
  }

  bool _hasPassed(DateTime date) => date.isBefore(dateOnly(DateTime.now()));

  Future<void> _add() async {
    final draft = _draft;
    if (_saving || draft.text.isEmpty || _hasPassed(draft.date)) return _focus.requestFocus();
    setState(() => _saving = true);
    final notifications = context.read<NotificationService>();
    await TaskController(
      context.read<AppDatabase>(),
    ).add(dateKey(draft.date), draft.text, repeat: draft.repeat, time: draft.time);
    if (mounted) Navigator.pop(context, draft.date);
    if (draft.time != null) await notifications.askOnce();
  }

  Future<void> _pickDate(DateTime current) async {
    final now = dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _hasPassed(current) ? now : current,
      firstDate: now,
      lastDate: DateTime(now.year + 20),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime(String? current) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: parseTime(current ?? '09:00'),
      helpText: 'Remind me at',
    );
    if (picked != null) setState(() => _time = (at: timeKey(picked)));
  }

  Future<void> _pickRepeat(DateTime date, Json? current) async {
    final choice = await showRepeatSheet(context, date, current);
    if (choice != null) setState(() => _repeat = choice);
  }

  Widget _choice(
    IconData icon,
    String label,
    String tooltip, {
    required bool set,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    final c = context.colors;
    return InputChip(
      avatar: Icon(icon, size: 18, color: set ? c.accent : c.muted),
      label: Text(label),
      tooltip: tooltip,
      selected: set,
      onPressed: onTap,
      onDeleted: set ? onClear : null,
      deleteIcon: const Icon(Icons.close, size: 18),
      deleteButtonTooltipMessage: 'Remove',
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft, c = context.colors;
    final time = draft.time == null ? null : parseTime(draft.time).format(context);
    final repeat = describeRepeat(draft.repeat, dateKey(draft.date));
    final passed = _hasPassed(draft.date);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _input,
          focusNode: _focus,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            hintText: 'Call mom tomorrow 6pm',
            suffixIcon: _voice
                ? IconButton(
                    tooltip: 'Say a task',
                    icon: Icon(_listening ? Icons.mic : Icons.mic_none, color: _listening ? c.accent : null),
                    onPressed: _listening ? null : _listen,
                  )
                : null,
          ),
          onChanged: (_) => setState(() {}),
          onEditingComplete: _add,
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            passed
                ? '${friendlyDate(draft.date)} has passed. Pick another date.'
                : draft.recognised && draft.text.isNotEmpty
                ? ['"${draft.text}"', friendlyDate(draft.date), ?time, if (repeat.isNotEmpty) repeat].join(' · ')
                : 'Dates, times and repeats you type are picked up. Put text in quotes to keep it as written.',
            style: context.text.bodySmall?.copyWith(color: passed ? c.negative : c.muted),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            _choice(
              Icons.event_outlined,
              friendlyDate(draft.date),
              'Date',
              set: draft.date != widget.date,
              onTap: () => _pickDate(draft.date),
            ),
            _choice(
              Icons.notifications_none,
              time ?? 'Reminder',
              'Reminder time',
              set: time != null,
              onTap: () => _pickTime(draft.time),
              onClear: () => setState(() => _time = (at: null)),
            ),
            _choice(
              Icons.repeat,
              repeat.isEmpty ? 'Repeat' : repeat,
              'Repeat',
              set: repeat.isNotEmpty,
              onTap: () => _pickRepeat(draft.date, draft.repeat),
              onClear: () => setState(() => _repeat = RepeatChoice((_) => null)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _saving || passed || draft.text.isEmpty ? null : _add, child: const Text('Add task')),
      ],
    );
  }
}
