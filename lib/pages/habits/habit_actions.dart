import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../controllers/habits.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';

Color statusColor(BuildContext context, HabitStatus status) => switch (status) {
      HabitStatus.doneToday => context.colors.positive,
      HabitStatus.missed => context.colors.warning,
      HabitStatus.lapsed => context.colors.negative,
      _ => context.colors.muted,
    };

String plural(int count, String word) => '$count $word${count == 1 ? '' : 's'}';
String percent(double value) => '${(value * 100).round()}%';

Future<void> restartHabit(BuildContext context, HabitsController habits, Json habit) async {
  final sure = await confirm(
    context,
    title: 'Restart habit',
    message: 'Start "${habit['name']}" over from today? Earlier check-ins will be cleared.',
    action: 'Restart',
  );
  if (sure) await habits.restart('${habit['id']}');
}

/// Adds a habit, or edits [habit].
Future<void> showHabitForm(BuildContext context, [Json? habit]) => showFormSheet<void>(
      context,
      title: habit == null ? 'Add habit' : 'Edit habit',
      builder: (_) => [_HabitForm(habit)],
    );

class _HabitForm extends StatefulWidget {
  const _HabitForm(this.habit);
  final Json? habit;

  @override
  State<_HabitForm> createState() => _HabitFormState();
}

class _HabitFormState extends State<_HabitForm> {
  late final Json _old = widget.habit ?? const {};
  late final _name = TextEditingController(text: '${_old['name'] ?? ''}');
  late final _goal = TextEditingController(text: '${_old['goal'] ?? ''}');
  late final _duration = TextEditingController(text: '${_old['duration'] ?? 30}');
  late String _unit = habitUnits.containsKey(_old['unit']) ? _old['unit'] as String : 'Days';
  String? _nameError, _durationError;

  @override
  void dispose() {
    _name.dispose();
    _goal.dispose();
    _duration.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final habits = HabitsController(context.read<AppDatabase>());
    final duration = int.tryParse(_duration.text) ?? 0;
    setState(() {
      _nameError = _name.text.trim().isEmpty ? 'Give the habit a name.' : null;
      _durationError = duration < 1 || duration > 365 ? 'Enter a number from 1 to 365.' : null;
    });
    if (_nameError != null || _durationError != null) return;
    Navigator.pop(context);
    if (widget.habit == null) {
      await habits.add(_name.text, goal: _goal.text, duration: duration, unit: _unit);
    } else {
      // Only what was changed here: another device may have changed the rest.
      T? changed<T>(T value, Object? old) => value == old ? null : value;
      await habits.update(
        '${_old['id']}',
        name: changed(_name.text, _old['name']),
        goal: changed(_goal.text, _old['goal'] ?? ''),
        duration: changed(duration, _old['duration']),
        unit: changed(_unit, _old['unit']),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Field(
          'Name',
          child: TextField(
            controller: _name,
            autofocus: widget.habit == null,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: 'Read for 20 minutes', errorText: _nameError),
          ),
        ),
        Field(
          'Why it matters (optional)',
          child: TextField(
            controller: _goal,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Finish one book a month'),
          ),
        ),
        Field(
          'Run it for',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _duration,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
              decoration: InputDecoration(errorText: _durationError),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final unit in habitUnits.keys)
                ChoiceChip(
                  label: Text(unit),
                  selected: unit == _unit,
                  onSelected: (_) => setState(() => _unit = unit),
                ),
            ]),
          ]),
        ),
        FilledButton(onPressed: _save, child: Text(widget.habit == null ? 'Add habit' : 'Save')),
      ]);
}
