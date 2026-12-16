import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/goals.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'goal_form.dart';
import 'goal_steps.dart';

/// The deadline in words, coloured by how pressing it is.
class DeadlineTag extends StatelessWidget {
  const DeadlineTag(this.status, {super.key});
  final DeadlineStatus status;

  @override
  Widget build(BuildContext context) => Tag(
        status.label,
        tone: switch (status.kind) {
          DeadlineKind.done => Tone.positive,
          DeadlineKind.overdue => Tone.negative,
          DeadlineKind.today || DeadlineKind.soon => Tone.warning,
          _ => Tone.neutral,
        },
      );
}

class GoalBar extends StatelessWidget {
  const GoalBar(this.goal, {super.key});
  final Json goal;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
        value: goalProgress(goal),
        color: isComplete(goal) ? context.colors.positive : null,
      );
}

class GoalDetailPage extends StatelessWidget {
  const GoalDetailPage(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final goals = GoalsController(context.watch<AppDatabase>()), goal = goals.get(id);
    if (goal == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(
            icon: Icons.flag_outlined, title: 'Goal deleted', message: 'It is no longer in your list.'),
      );
    }
    final c = context.colors, small = context.text.bodySmall?.copyWith(color: c.muted);
    final status = goals.deadline(goal), deadline = parseDeadline(goal);
    final description = '${goal['description'] ?? ''}'.trim();

    return Scaffold(
      appBar: AppBar(title: const Text('Goal'), actions: [
        IconButton(
          tooltip: 'Edit goal',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => showGoalForm(context, goal),
        ),
        IconButton(
          tooltip: 'Delete goal',
          icon: const Icon(Icons.delete_outline),
          onPressed: () {
            notify(context, 'Goal deleted', action: 'Undo', onAction: () => goals.undoDelete(id));
            Navigator.pop(context);
            goals.delete(id);
          },
        ),
      ]),
      body: PageBody(children: [
        Text('${goal['title'] ?? ''}', style: context.text.headlineSmall),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Tag('${goal['category'] ?? 'Other'}'),
          if (status.kind != DeadlineKind.none) DeadlineTag(status),
          if (deadline != null && status.kind != DeadlineKind.later)
            Text('Due ${DateFormat('d MMM yyyy').format(deadline)}', style: small),
        ]),
        if (description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(description)),
        const SectionTitle('Progress'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${(goalProgress(goal) * 100).round()}%', style: context.text.headlineSmall),
                Text(progressText(goal), style: TextStyle(color: c.muted)),
              ]),
              const SizedBox(height: 10),
              GoalBar(goal),
              if (hasTarget(goal)) ...[
                const SizedBox(height: 16),
                // A new field when the number changes elsewhere.
                _CurrentValue(goals, id, toDouble(goal['current']), key: ValueKey(toDouble(goal['current']))),
                if (stepsOf(goal).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text('Steps don\'t change the percentage while there is a target.', style: small),
                  ),
              ],
            ]),
          ),
        ),
        GoalSteps(goals, goal),
      ]),
    );
  }
}

class _CurrentValue extends StatefulWidget {
  const _CurrentValue(this.goals, this.goalId, this.value, {super.key});
  final GoalsController goals;
  final String goalId;
  final double value;

  @override
  State<_CurrentValue> createState() => _CurrentValueState();
}

class _CurrentValueState extends State<_CurrentValue> {
  late final _text = TextEditingController(text: plainNumber(widget.value));
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final value = readNumber(_text.text);
    setState(() => _error = value == null ? 'Enter a number.' : null);
    if (value == null) return;
    FocusScope.of(context).unfocus();
    widget.goals.setCurrent(widget.goalId, value);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
        Text('Where you are now', style: context.text.bodySmall?.copyWith(color: context.colors.muted)),
        Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
          Expanded(
            child: TextField(
              controller: _text,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(errorText: _error),
            ),
          ),
          OutlinedButton(onPressed: _save, child: const Text('Update')),
        ]),
      ]);
}
