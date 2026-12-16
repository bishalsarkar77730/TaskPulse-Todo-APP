import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/natural_dates.dart';
import '../../controllers/tasks.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';

class RepeatChoice {
  const RepeatChoice(this.ruleFor);
  final Json? Function(DateTime date) ruleFor;
}

List<RepeatChoice> _presets(DateTime date) => [
  RepeatChoice((_) => null),
  RepeatChoice((_) => repeatRule('daily')),
  RepeatChoice((_) => repeatRule('weekly', weekdays: [0, 1, 2, 3, 4])),
  RepeatChoice((d) => repeatRule('weekly', weekdays: [d.weekday - 1])),
  RepeatChoice((d) => repeatRule('monthly', monthDay: d.day)),
  if (date.day == daysInMonth(date.year, date.month)) RepeatChoice((_) => repeatRule('monthly', monthDay: 'last')),
  RepeatChoice((_) => repeatRule('yearly')),
];

Future<RepeatChoice?> showRepeatSheet(BuildContext context, DateTime date, Json? current) {
  final presets = _presets(date);
  final chosen = presets.indexWhere((p) => sameJson(p.ruleFor(date), current));
  return showFormSheet<RepeatChoice>(
    context,
    title: 'Repeat',
    builder: (context) => [
      RowGroup(
        children: [
          for (final (i, preset) in presets.indexed)
            ListTile(
              title: Text(i == 0 ? 'Doesn\'t repeat' : describeRepeat(preset.ruleFor(date), dateKey(date))),
              selected: i == chosen,
              selectedColor: context.colors.text,
              trailing: i == chosen ? Icon(Icons.check, color: context.colors.accent) : null,
              onTap: () => Navigator.pop(context, preset),
            ),
          ListTile(
            title: const Text('Custom'),
            subtitle: chosen < 0 ? Text(describeRepeat(current, dateKey(date))) : null,
            trailing: chosen < 0 ? Icon(Icons.check, color: context.colors.accent) : const Icon(Icons.chevron_right),
            onTap: () async {
              final rule = await showFormSheet<Json>(
                context,
                title: 'Custom repeat',
                builder: (_) => [_CustomRepeat(date: date, rule: current ?? repeatRule('weekly'))],
              );
              if (rule != null && context.mounted) Navigator.pop(context, RepeatChoice((_) => {...rule}));
            },
          ),
        ],
      ),
    ],
  );
}

enum _End { never, on, after }

class _CustomRepeat extends StatefulWidget {
  const _CustomRepeat({required this.date, required this.rule});
  final DateTime date;
  final Json rule;

  @override
  State<_CustomRepeat> createState() => _CustomRepeatState();
}

class _CustomRepeatState extends State<_CustomRepeat> {
  static const _units = {'daily': 'Days', 'weekly': 'Weeks', 'monthly': 'Months', 'yearly': 'Years'};

  late String _freq = widget.rule['freq'] as String;
  late final _interval = TextEditingController(text: '${widget.rule['interval']}');
  late final _count = TextEditingController(text: '${widget.rule['count'] ?? 10}');
  late final Set<int> _weekdays = {...(widget.rule['weekdays'] as List).cast<int>()};
  late Object _monthDay = widget.rule['month_day'] as Object? ?? widget.date.day;
  late DateTime _until = widget.rule['until'] == null
      ? addDays(widget.date, 90)
      : parseDate(widget.rule['until'] as String);
  late _End _end = widget.rule['until'] != null
      ? _End.on
      : widget.rule['count'] != null
      ? _End.after
      : _End.never;

  @override
  void initState() {
    super.initState();
    if (_weekdays.isEmpty) _weekdays.add(widget.date.weekday - 1);
  }

  @override
  void dispose() {
    _interval.dispose();
    _count.dispose();
    super.dispose();
  }

  (Json?, String) get _result {
    final interval = int.tryParse(_interval.text) ?? 0, count = int.tryParse(_count.text) ?? 0;
    if (interval < 1) return (null, 'Enter how often it repeats.');
    if (_freq == 'weekly' && _weekdays.isEmpty) return (null, 'Pick at least one day.');
    if (_end == _End.after && count < 1) return (null, 'Enter how many times.');
    final rule = repeatRule(
      _freq,
      interval: interval,
      weekdays: _freq == 'weekly' ? (_weekdays.toList()..sort()) : const [],
      monthDay: _freq == 'monthly' ? _monthDay : null,
      until: _end == _End.on ? dateKey(_until) : null,
      count: _end == _End.after ? count : null,
    );
    return (rule, describeRepeat(rule, dateKey(widget.date)));
  }

  Widget _number(TextEditingController controller, String label, {int digits = 2}) => SizedBox(
    width: 88,
    child: TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(digits)],
      decoration: InputDecoration(hintText: label),
      onChanged: (_) => setState(() {}),
    ),
  );

  Widget _chips<T>(Map<T, String> options, bool Function(T) selected, void Function(T) onTap) => Wrap(
    spacing: 8,
    children: [
      for (final MapEntry(key: value, value: label) in options.entries)
        ChoiceChip(label: Text(label), selected: selected(value), onSelected: (_) => setState(() => onTap(value))),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final (rule, summary) = _result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          'Repeat every',
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [_number(_interval, 'How many'), _chips(_units, (u) => u == _freq, (u) => _freq = u)],
          ),
        ),
        if (_freq == 'weekly')
          Field(
            'On',
            child: _chips(
              {for (final (i, name) in weekdayShort.indexed) i: name},
              _weekdays.contains,
              (i) => _weekdays.remove(i) || _weekdays.add(i),
            ),
          ),
        if (_freq == 'monthly')
          Field(
            'On',
            child: DropdownButtonFormField<Object>(
              initialValue: _monthDay,
              isExpanded: true,
              items: [
                for (var day = 1; day <= 31; day++) DropdownMenuItem(value: day, child: Text('Day $day')),
                const DropdownMenuItem(value: 'last', child: Text('The last day')),
              ],
              onChanged: (day) => setState(() => _monthDay = day!),
            ),
          ),
        if (_freq == 'monthly' && _monthDay is int && _monthDay as int > 28)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              'Shorter months use their last day.',
              style: context.text.bodySmall?.copyWith(color: context.colors.muted),
            ),
          ),
        Field(
          'Ends',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              _chips(
                {_End.never: 'Never', _End.on: 'On a date', _End.after: 'After a number of times'},
                (e) => e == _end,
                (e) => _end = e,
              ),
              if (_end == _End.on)
                OutlinedButton.icon(
                  icon: const Icon(Icons.event_outlined, size: 18),
                  label: Text(friendlyDate(_until)),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _until.isBefore(widget.date) ? widget.date : _until,
                      firstDate: widget.date,
                      lastDate: DateTime(widget.date.year + 50),
                    );
                    if (picked != null) setState(() => _until = picked);
                  },
                ),
              if (_end == _End.after)
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [_number(_count, 'Times', digits: 3), const Text('times')],
                ),
            ],
          ),
        ),
        Text(summary, style: TextStyle(color: rule == null ? context.colors.negative : context.colors.muted)),
        const SizedBox(height: 16),
        FilledButton(onPressed: rule == null ? null : () => Navigator.pop(context, rule), child: const Text('Done')),
      ],
    );
  }
}
