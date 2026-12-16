/// The small forms of the mode editor.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import 'labels.dart';

/// Minutes of the day.
Future<int?> askTime(BuildContext context, int initial) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
  );
  return picked == null ? null : picked.hour * 60 + picked.minute;
}

/// Null if put away or left empty.
Future<String?> askText(BuildContext context,
    {required String title, required String label, required int maxLength, String initial = ''}) async {
  final text = await showFormSheet<String>(context, title: title, builder: (_) => [
        _OneField(label: label, initial: initial, maxLength: maxLength),
      ]);
  return text == null || text.isEmpty ? null : text;
}

Future<int?> askMinutes(BuildContext context,
        {required String title, required int initial, required int min, required int max}) =>
    showFormSheet<int>(context, title: title, builder: (_) => [
          _OneField(label: 'Minutes ($min to $max)', initial: '$initial', maxLength: 4, min: min, max: max),
        ]);

/// Answers with the text, or with a number if [min] and [max] are given.
class _OneField extends StatefulWidget {
  const _OneField({required this.label, required this.initial, required this.maxLength, this.min, this.max});
  final String label, initial;
  final int maxLength;
  final int? min, max;

  @override
  State<_OneField> createState() => _OneFieldState();
}

class _OneFieldState extends State<_OneField> {
  late final _text = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final text = _text.text.trim(), min = widget.min, max = widget.max;
    if (min == null || max == null) return Navigator.pop(context, text);
    final number = int.tryParse(text);
    if (number != null && number >= min && number <= max) return Navigator.pop(context, number);
    setState(() => _error = 'Enter a number from $min to $max');
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Field(
          widget.label,
          child: TextField(
            controller: _text,
            autofocus: true,
            keyboardType: widget.min == null ? null : TextInputType.number,
            textCapitalization: widget.min == null ? TextCapitalization.sentences : TextCapitalization.none,
            inputFormatters: [
              LengthLimitingTextInputFormatter(widget.maxLength),
              if (widget.min != null) FilteringTextInputFormatter.digitsOnly,
            ],
            decoration: InputDecoration(errorText: _error),
            onSubmitted: (_) => _save(),
          ),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ]);
}

Future<Schedule?> editSchedule(BuildContext context, Schedule? schedule) =>
    showFormSheet<Schedule>(context, title: schedule == null ? 'Add a time' : 'Change the time', builder: (_) => [
          _ScheduleForm(schedule ?? (days: {0, 1, 2, 3, 4}, from: 9 * 60, to: 17 * 60)),
        ]);

class _ScheduleForm extends StatefulWidget {
  const _ScheduleForm(this.initial);
  final Schedule initial;

  @override
  State<_ScheduleForm> createState() => _ScheduleFormState();
}

class _ScheduleFormState extends State<_ScheduleForm> {
  late Schedule _s = widget.initial;

  Future<void> _time({required bool from}) async {
    final picked = await askTime(context, from ? _s.from : _s.to);
    if (picked != null) {
      setState(() => _s = (days: _s.days, from: from ? picked : _s.from, to: from ? _s.to : picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: context.colors.muted);
    final problem = _s.days.isEmpty
        ? 'Choose at least one day'
        : _s.from == _s.to
            ? 'Choose an end that differs from the start'
            : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Field(
        'Days',
        child: Wrap(spacing: 6, runSpacing: 4, children: [
          for (final (i, name) in dayNames.indexed)
            FilterChip(
              label: Text(name.substring(0, 3), semanticsLabel: name),
              selected: _s.days.contains(i),
              onSelected: (on) => setState(() => _s = (
                    days: on ? {..._s.days, i} : ({..._s.days}..remove(i)),
                    from: _s.from,
                    to: _s.to,
                  )),
            ),
        ]),
      ),
      RowGroup(children: [
        ListTile(
          title: const Text('From'),
          trailing: Text(minuteClock(_s.from), style: context.text.titleSmall),
          onTap: () => _time(from: true),
        ),
        ListTile(
          title: const Text('To'),
          subtitle: _s.to < _s.from ? Text('The next day', style: muted) : null,
          trailing: Text(minuteClock(_s.to), style: context.text.titleSmall),
          onTap: () => _time(from: false),
        ),
      ]),
      const SizedBox(height: 12),
      if (problem != null) ...[
        Text(problem, style: TextStyle(color: context.colors.negative)),
        const SizedBox(height: 12),
      ],
      FilledButton(onPressed: problem == null ? () => Navigator.pop(context, _s) : null, child: const Text('Save')),
    ]);
  }
}
