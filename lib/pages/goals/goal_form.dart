import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/goals.dart';
import '../../controllers/plant.dart';
import '../../core/format.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/living.dart';
import '../../widgets/widgets.dart';
import 'goal_actions.dart';

String plainNumber(double value) => value == value.truncateToDouble() ? '${value.truncate()}' : '$value';

double? readNumber(String text) {
  final clean = text.replaceAll(',', '').trim();
  final value = clean.isEmpty ? 0.0 : double.tryParse(clean);
  return value == null || !value.isFinite || value < 0 || value > 1e9 ? null : value;
}

Future<void> showGoalForm(BuildContext context, [Json? goal]) =>
    showFormSheet<void>(context, title: goal == null ? 'Add goal' : 'Edit goal', builder: (_) => [_GoalForm(goal)]);

class _GoalForm extends StatefulWidget {
  const _GoalForm(this.goal);
  final Json? goal;

  @override
  State<_GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<_GoalForm> {
  late final Json _old = widget.goal ?? const {};
  late final _title = TextEditingController(text: '${_old['title'] ?? ''}');
  late final _description = TextEditingController(text: '${_old['description'] ?? ''}');
  late final _why = TextEditingController(text: goalWhy(_old));
  late final _target = TextEditingController(text: hasTarget(_old) ? plainNumber(toDouble(_old['target'])) : '');
  late final _current = TextEditingController(text: plainNumber(toDouble(_old['current'])));
  final _steps = TextEditingController();
  late final _letter = TextEditingController(text: '${_old['letter'] ?? ''}');
  late Species? _plant = Species.values.where((s) => s.name == _old['plant']).firstOrNull;
  late String _category = goalCategories.contains(_old['category']) ? _old['category'] as String : 'Other';
  late DateTime? _deadline = parseDeadline(_old);
  String? _titleError, _targetError, _currentError;

  @override
  void dispose() {
    for (final c in [_title, _why, _description, _target, _current, _steps, _letter]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDeadline() async {
    final picked = await pickDeadline(context, _deadline);
    if (picked != null && mounted) setState(() => _deadline = picked);
  }

  Future<void> _save() async {
    final target = readNumber(_target.text), current = readNumber(_current.text);
    const wrong = 'Enter a number, up to 1,000,000,000.';
    setState(() {
      _titleError = _title.text.trim().isEmpty ? 'Give the goal a title.' : null;
      _targetError = target == null ? wrong : null;
      _currentError = current == null ? wrong : null;
    });
    if (_titleError != null || target == null || current == null) return;
    final goals = GoalsController(context.read<AppDatabase>());
    final data = <String, dynamic>{
      'title': _title.text.trim(),
      'why': _why.text.trim(),
      'description': _description.text.trim(),
      'category': _category,
      'deadline': _deadline == null ? '' : dateKey(_deadline!),
      'target': target,
      'current': current,
      'plant': _plant?.name ?? '',
      'letter': _letter.text.trim(),
    };
    if (widget.goal case final goal? when data['deadline'] != (goal['deadline'] ?? '')) {
      if (!await mayPostpone(context, goals, goal, '${data['deadline']}')) {
        if (mounted) setState(() => _deadline = parseDeadline(goal));
        return;
      }
      if (!mounted) return;
    }
    Navigator.pop(context);
    if (widget.goal == null) {
      final lines = _steps.text.split('\n');
      await goals.add({
        ...data,
        'steps': [
          for (final line in lines) {'text': line},
        ],
      });
    } else {
      await goals.update('${_old['id']}', data..removeWhere((key, value) => (_old[key] ?? '') == value));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field(
        'Title',
        child: TextField(
          controller: _title,
          autofocus: widget.goal == null,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: 'Run a 10 km race', errorText: _titleError),
        ),
      ),
      Field(
        'Why it matters (optional)',
        child: TextField(
          controller: _why,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Feel fit enough to play with the children'),
        ),
      ),
      Field(
        'Description (optional)',
        child: TextField(
          controller: _description,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'What does done look like?'),
        ),
      ),
      Field(
        'Category',
        child: Wrap(
          spacing: 8,
          children: [
            for (final category in goalCategories)
              ChoiceChip(
                label: Text(category),
                selected: category == _category,
                onSelected: (_) => setState(() => _category = category),
              ),
          ],
        ),
      ),
      Field(
        'Living thing',
        child: SpeciesPicker(
          value: _plant,
          auto: goalSpecies({'title': _title.text, 'category': _category}),
          onChanged: (species) => setState(() => _plant = species),
        ),
      ),
      Field(
        'Deadline (optional)',
        child: Row(
          spacing: 4,
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _pickDeadline,
                child: Text(_deadline == null ? 'Choose a date' : friendlyDate(_deadline!)),
              ),
            ),
            if (_deadline != null)
              IconButton(
                tooltip: 'Remove deadline',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _deadline = null),
              ),
          ],
        ),
      ),
      if (widget.goal == null)
        Field(
          'Steps (optional, one per line)',
          child: TextField(
            controller: _steps,
            minLines: 2,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
          ),
        ),
      Field(
        'Target number (optional)',
        child: TextField(
          controller: _target,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            errorText: _targetError,
            hintText: 'None',
            helperText: 'With a target, progress follows this number instead of the steps.',
            helperMaxLines: 5,
          ),
        ),
      ),
      if (_target.text.trim().isNotEmpty)
        Field(
          'Where you are now',
          child: TextField(
            controller: _current,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(errorText: _currentError),
          ),
        ),
      if (!isComplete(_old) || '${_old['letter'] ?? ''}'.isEmpty)
        Field(
          'Letter to your future self (optional)',
          child: TextField(
            controller: _letter,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: letterPrompt,
              helperText: 'It stays sealed until you reach this goal.',
            ),
          ),
        ),
      FilledButton(onPressed: _save, child: Text(widget.goal == null ? 'Add goal' : 'Save')),
    ],
  );
}
