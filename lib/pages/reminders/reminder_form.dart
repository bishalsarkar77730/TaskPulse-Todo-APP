import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../controllers/reminders.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../services/notifications.dart';
import '../../widgets/widgets.dart';

Future<void> showReminderForm(BuildContext context, [Json? reminder]) => showFormSheet<void>(
  context,
  title: reminder == null ? 'Add reminder' : 'Edit reminder',
  builder: (_) => [_ReminderForm(page: context, reminder: reminder)],
);

class _ReminderForm extends StatefulWidget {
  const _ReminderForm({required this.page, this.reminder});
  final BuildContext page;
  final Json? reminder;

  @override
  State<_ReminderForm> createState() => _ReminderFormState();
}

class _ReminderFormState extends State<_ReminderForm> {
  static const _common = {15: '15 min', 20: '20 min', 30: '30 min', 45: '45 min', 60: '1 hour', 120: '2 hours'};

  late final _controller = RemindersController(context.read<AppDatabase>());
  late final Json _old = widget.reminder ?? const {};
  late final _text = TextEditingController(text: '${_old['text'] ?? ''}');
  late final _minutes = TextEditingController(text: '${_old['interval'] ?? defaultInterval}');
  late String _mode = _old['mode'] == daily ? daily : interval;
  late (int, int) _time = parseTime(_old['time']) ?? (9, 0);
  late final Set<int> _days = cleanDays(_old['days']).toSet();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final service = context.read<NotificationService>(), navigator = Navigator.of(context);
    final minutes = int.tryParse(_minutes.text.trim()), time = timeKey(_time.$1, _time.$2);
    try {
      if (widget.reminder == null) {
        await _controller.add(_text.text, mode: _mode, minutes: minutes, time: time, days: _days);
      } else {
        await _controller.update('${_old['id']}', _text.text, mode: _mode, minutes: minutes, time: time, days: _days);
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    if (mounted) navigator.pop();
    await service.askOnce();
  }

  Future<void> _delete() async {
    final id = '${_old['id']}';
    notify(widget.page, 'Reminder deleted', action: 'Undo', onAction: () => _controller.undoDelete(id));
    Navigator.pop(context);
    await _controller.delete(id);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _time.$1, minute: _time.$2),
    );
    if (picked != null && mounted) setState(() => _time = (picked.hour, picked.minute));
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodySmall?.copyWith(color: context.colors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          'Remind me to',
          child: TextField(
            controller: _text,
            autofocus: widget.reminder == null,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Drink water, stretch…'),
          ),
        ),
        RadioGroup(
          groupValue: _mode,
          onChanged: (mode) => setState(() => _mode = mode!),
          child: const RowGroup(
            children: [
              RadioListTile(value: interval, title: Text('Every few minutes')),
              RadioListTile(value: daily, title: Text('At a time of day')),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_mode == interval)
          Field(
            'Minutes between reminders',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _minutes,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final MapEntry(:key, :value) in _common.entries)
                      ChoiceChip(
                        label: Text(value),
                        selected: _minutes.text == '$key',
                        onSelected: (_) => setState(() => _minutes.text = '$key'),
                      ),
                  ],
                ),
              ],
            ),
          )
        else ...[
          Field(
            'Time',
            child: OutlinedButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule, size: 20),
              label: Text(formatTime(timeKey(_time.$1, _time.$2))),
            ),
          ),
          Field(
            'Days',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (i, name) in weekdays.indexed)
                      FilterChip(
                        label: Text(name),
                        selected: _days.contains(i),
                        onSelected: (on) => setState(() => on ? _days.add(i) : _days.remove(i)),
                      ),
                  ],
                ),
                Text(_days.isEmpty ? 'Every day. Choose days to limit it.' : 'Only on the chosen days.', style: muted),
              ],
            ),
          ),
        ],
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(error, style: TextStyle(color: context.colors.negative)),
            ),
          ),
        FilledButton(onPressed: _save, child: Text(widget.reminder == null ? 'Add reminder' : 'Save')),
        if (widget.reminder != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextButton(
              onPressed: _delete,
              style: TextButton.styleFrom(minimumSize: const Size(0, 46), foregroundColor: context.colors.negative),
              child: const Text('Delete reminder'),
            ),
          ),
      ],
    );
  }
}
