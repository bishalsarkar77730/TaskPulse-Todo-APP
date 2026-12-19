import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../controllers/garden/garden.dart';
import '../../controllers/garden/story.dart';
import '../../controllers/habits.dart';
import '../../controllers/plant.dart';
import '../../controllers/reminders.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../services/notifications.dart';
import '../../widgets/living.dart';
import '../../widgets/moments.dart';
import '../../widgets/widgets.dart';

const timeOfDayNames = {'morning': 'Morning', 'afternoon': 'Afternoon', 'evening': 'Evening', '': 'Any time'};

String percent(double value) => '${(value * 100).round()}%';

String _why(Json habit) => '${habit['goal'] ?? ''}';
String _inARow(Json habit) => cleanDays(habit['days']).length % 7 == 0 ? 'days in a row' : 'in a row';

Future<void> toggleHabit(BuildContext context, HabitsController habits, Json habit, {DateTime? day}) async {
  final id = '${habit['id']}', date = day ?? habits.today, isToday = date == habits.today;
  if (checkinDates(habit).contains(date)) {
    final stakes = undoStakes(habit, date, habits.today);
    if (stakes != null) {
      final sure = await askStakes(
        context,
        key: 'undo/$id',
        title: isToday ? 'Undo today\'s check-in?' : 'Undo this check-in?',
        stakes: stakes,
        caption: _inARow(habit),
        why: _why(habit),
        go: 'Undo check-in',
      );
      if (!sure) return;
    }
    await habits.toggleCheckin(id, date);
    return;
  }
  final was = habitPlant(habit, habits.today);
  await habits.toggleCheckin(id, date);
  final after = habits.get(id) ?? habit, plant = habitPlant(after, habits.today);
  final stats = habits.stats(after), streak = stats.currentStreak;
  if (!context.mounted) return;
  if (!isToday || !milestones.contains(streak)) {
    if (plant.comeback && !was.comeback) {
      comebackTap();
    } else if (plant.stage > was.stage) {
      HapticFeedback.mediumImpact();
    }
    final record = isToday && streakMilestones.contains(streak);
    if (!worthAMoment(was, plant) && !record) return;
    final voice = habitVoice(after, habits.now(), name: context.read<AppDatabase>().auth.name);
    await showPlantMoment(
      context,
      plant: plant,
      title: plant.comeback && !was.comeback
          ? 'It came back'
          : plant.stage > was.stage
          ? 'It just became ${withArticle(plant.stageName)}'
          : 'That is ${streakText(habit, streak)}',
      line: voice.line,
    );
    return;
  }
  await Future<void>.delayed(motion(context, 600));
  if (!context.mounted) return;
  await celebrate(
    context,
    title: '${habit['name'] ?? ''}',
    number: streak,
    caption: _inARow(habit),
    text: 'That is ${streakText(habit, streak)}, and ${stats.total} check-ins in all.',
    why: _why(habit),
  );
}

Future<void> skipHabit(BuildContext context, HabitsController habits, Json habit) async {
  final id = '${habit['id']}';
  final sure = await askStakes(
    context,
    key: 'skip/$id',
    title: 'Skip today?',
    stakes: skipStakes(habit, habits.today),
    caption: _inARow(habit),
    go: habits.stats(habit).skipsLeft > 0 ? 'Skip today' : null,
  );
  if (sure) await habits.skipToday(id);
}

Future<void> deleteHabit(BuildContext context, HabitsController habits, Json habit, VoidCallback gone) async {
  final id = '${habit['id']}', stakes = deleteStakes(habit, habits.today);
  if (stakes != null) {
    final sure = await askStakes(
      context,
      key: 'delete/$id',
      title: 'Delete ${habit['name'] ?? 'habit'}?',
      stakes: stakes,
      caption: habits.stats(habit).currentStreak >= stakesFrom ? _inARow(habit) : 'check-ins',
      why: _why(habit),
      go: 'Delete habit',
    );
    if (!sure || !context.mounted) return;
  }
  notify(context, 'Habit deleted', action: 'Undo', onAction: () => habits.undoDelete(id));
  gone();
  await habits.delete(id);
}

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
  late final _goal = TextEditingController(text: _why(_old));
  late final _duration = TextEditingController(text: '${_old['duration'] ?? 30}');
  late String _unit = habitUnits.containsKey(_old['unit']) ? _old['unit'] as String : 'Days';
  late final Set<int> _days = cleanDays(_old['days']).toSet();
  late String _part = timesOfDay.contains(_old['time_of_day']) ? _old['time_of_day'] as String : '';
  late (int, int)? _time = parseTime(_old['reminder_time']);
  late bool _routine = isRoutine(_old);
  late Species? _plant = Species.values.where((s) => s.name == _old['plant']).firstOrNull;
  String? _nameError, _durationError;

  @override
  void dispose() {
    _name.dispose();
    _goal.dispose();
    _duration.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final (hour, minute) = _time ?? const {'afternoon': (14, 0), 'evening': (20, 0)}[_part] ?? (8, 0);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hour, minute: minute),
    );
    if (picked != null && mounted) setState(() => _time = (picked.hour, picked.minute));
  }

  Future<void> _save() async {
    final habits = HabitsController(context.read<AppDatabase>());
    final duration = int.tryParse(_duration.text) ?? 0;
    setState(() {
      _nameError = _name.text.trim().isEmpty ? 'Give the habit a name.' : null;
      _durationError = duration < 1 || duration > 365 ? 'Enter a number from 1 to 365.' : null;
    });
    if (_nameError != null || _durationError != null) return;
    final service = _time == null ? null : context.read<NotificationService>();
    final reminder = _time == null ? '' : timeKey(_time!.$1, _time!.$2);
    Navigator.pop(context);
    if (widget.habit == null) {
      await habits.add(
        _name.text,
        goal: _goal.text,
        duration: duration,
        unit: _unit,
        days: _days,
        timeOfDay: _part,
        reminderTime: reminder,
        routine: _routine,
        plant: _plant?.name ?? '',
      );
    } else {
      T? changed<T>(T value, Object? old) => value == old ? null : value;
      await habits.update(
        '${_old['id']}',
        name: changed(_name.text, _old['name']),
        goal: changed(_goal.text, _old['goal'] ?? ''),
        duration: changed(duration, _old['duration']),
        unit: changed(_unit, _old['unit']),
        days: sameJson(_days.toList()..sort(), cleanDays(_old['days'])) ? null : _days,
        timeOfDay: changed(_part, _old['time_of_day'] ?? ''),
        reminderTime: changed(reminder, _old['reminder_time'] ?? ''),
        routine: changed(_routine, isRoutine(_old)),
        plant: changed(_plant?.name ?? '', _old['plant'] ?? ''),
      );
    }
    await service?.askOnce();
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodySmall?.copyWith(color: context.colors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
              Text(
                _days.isEmpty || _days.length == 7
                    ? 'Every day. Choose days to limit it.'
                    : 'Other days never count as missed.',
                style: muted,
              ),
            ],
          ),
        ),
        Field(
          'Living thing',
          child: SpeciesPicker(
            value: _plant,
            auto: habitSpecies({'days': _days.toList()}),
            onChanged: (species) => setState(() => _plant = species),
          ),
        ),
        Field(
          'Time of day',
          child: Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(:key, :value) in timeOfDayNames.entries)
                ChoiceChip(label: Text(value), selected: key == _part, onSelected: (_) => setState(() => _part = key)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Part of a routine'),
            subtitle: const Text('Shows in the daily checklist on Today, grouped by time of day.'),
            value: _routine,
            onChanged: (on) => setState(() => _routine = on),
          ),
        ),
        Field(
          'Reminder (optional)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 4,
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickTime,
                      icon: const Icon(Icons.schedule, size: 20),
                      label: Text(_time == null ? 'Choose a time' : formatTime(timeKey(_time!.$1, _time!.$2))),
                    ),
                  ),
                  if (_time != null)
                    IconButton(
                      tooltip: 'Remove reminder',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _time = null),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text('Only on planned days, and only if you haven\'t checked in yet.', style: muted),
            ],
          ),
        ),
        Field(
          'Run it for',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _duration,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                decoration: InputDecoration(errorText: _durationError),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final unit in habitUnits.keys)
                    ChoiceChip(
                      label: Text(unit),
                      selected: unit == _unit,
                      onSelected: (_) => setState(() => _unit = unit),
                    ),
                ],
              ),
            ],
          ),
        ),
        FilledButton(onPressed: _save, child: Text(widget.habit == null ? 'Add habit' : 'Save')),
      ],
    );
  }
}
