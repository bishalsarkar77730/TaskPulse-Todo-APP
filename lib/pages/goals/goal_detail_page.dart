import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/goals.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/moments.dart';
import '../../widgets/widgets.dart';
import 'goal_actions.dart';
import 'goal_check_ins.dart';
import 'goal_form.dart';
import 'goal_steps.dart';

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
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(end: goalProgress(goal)),
    duration: motion(context, 700),
    curve: Curves.easeInOut,
    builder: (context, value, _) =>
        LinearProgressIndicator(value: value, color: isComplete(goal) ? context.colors.positive : null),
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
          icon: Icons.flag_outlined,
          title: 'Goal deleted',
          message: 'It is no longer in your list.',
        ),
      );
    }
    final c = context.colors, small = context.text.bodySmall?.copyWith(color: c.muted);
    final status = goals.deadline(goal), deadline = parseDeadline(goal);
    final description = '${goal['description'] ?? ''}'.trim();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Goal'),
        actions: [
          IconButton(
            tooltip: 'Edit goal',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showGoalForm(context, goal),
          ),
          IconButton(
            tooltip: 'Delete goal',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => deleteGoal(context, goals, goal, () => Navigator.pop(context)),
          ),
        ],
      ),
      body: PageBody(
        children: [
          Text('${goal['title'] ?? ''}', style: context.text.headlineSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tag('${goal['category'] ?? 'Other'}'),
              if (status.kind != DeadlineKind.none) DeadlineTag(status),
              if (deadline != null && status.kind != DeadlineKind.later)
                Text('Due ${DateFormat('d MMM yyyy').format(deadline)}', style: small),
            ],
          ),
          if (goalWhy(goal) case final why when why.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Why it matters', style: small),
            Text(why, style: context.text.bodyLarge),
          ],
          if (description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(description)),
          if (nudge(goal, goals.now()) case final hint?) ...[
            const SizedBox(height: 16),
            _Nudge(goals, goal, hint.text),
          ],
          _NextStep(goals, goal),
          const SectionTitle('Progress'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('${goalPercent(goal)}%', style: context.text.headlineSmall),
                      Text(progressText(goal), style: TextStyle(color: c.muted)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  GoalBar(goal),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: () => checkInGoal(context, goals, goal),
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Check in'),
                      ),
                      Text(checkInSummary(goal, goals.now()), style: small),
                    ],
                  ),
                  if (hasTarget(goal)) ...[
                    const SizedBox(height: 16),
                    _CurrentValue(goals, id, toDouble(goal['current']), key: ValueKey(toDouble(goal['current']))),
                    if (stepsOf(goal).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text('Steps don\'t change the percentage while there is a target.', style: small),
                      ),
                  ],
                ],
              ),
            ),
          ),
          GoalCheckIns(goals, goal),
          GoalSteps(goals, goal),
        ],
      ),
    );
  }
}

class _NextStep extends StatefulWidget {
  const _NextStep(this.goals, this.goal);
  final GoalsController goals;
  final Json goal;

  @override
  State<_NextStep> createState() => _NextStepState();
}

class _NextStepState extends State<_NextStep> {
  ({String? id, String text})? _ticked;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick(({String? id, String text}) step) {
    if (_ticked != null) return;
    setState(() => _ticked = step);
    _timer = Timer(const Duration(milliseconds: 1000), () => setState(() => _ticked = null));
    tickStep(context, widget.goals, widget.goal, step.id!, true);
  }

  @override
  Widget build(BuildContext context) {
    final next = _ticked ?? nextStep(widget.goal), id = next.id;
    if (next.text.isEmpty) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          child: AnimatedSwitcher(
            duration: motion(context, 250),
            child: Row(
              key: ValueKey((id, next.text)),
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text('Next step', style: context.text.bodySmall?.copyWith(color: context.colors.muted)),
                      Text(next.text, style: context.text.titleMedium),
                    ],
                  ),
                ),
                if (id != null)
                  CheckCircle(label: 'Tick step: ${next.text}', checked: _ticked != null, onTap: () => _tick(next)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Nudge extends StatelessWidget {
  const _Nudge(this.goals, this.goal, this.text);
  final GoalsController goals;
  final Json goal;
  final String text;

  Future<void> _newDate(BuildContext context) async {
    final picked = await pickDeadline(context, parseDeadline(goal));
    if (picked != null) await goals.update('${goal['id']}', {'deadline': dateKey(picked)});
  }

  Future<void> _smallerStep(BuildContext context) => showFormSheet<void>(
    context,
    title: 'What could you do in 10 minutes?',
    builder: (_) => [StepForm(text: '', onSave: (text) => goals.addStep('${goal['id']}', text, first: true))],
  );

  @override
  Widget build(BuildContext context) => Card(
    color: context.colors.raised,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$text A smaller step or a new date can help.'),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            children: [
              TextButton(onPressed: () => _smallerStep(context), child: const Text('Add a smaller step')),
              TextButton(onPressed: () => _newDate(context), child: const Text('New date')),
            ],
          ),
        ],
      ),
    ),
  );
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

  Future<void> _save() async {
    final value = readNumber(_text.text);
    setState(() => _error = value == null ? 'Enter a number.' : null);
    if (value == null) return;
    FocusScope.of(context).unfocus();
    final goals = widget.goals, before = goals.get(widget.goalId), page = Navigator.of(context).context;
    await goals.setCurrent(widget.goalId, value);
    if (before != null && page.mounted) await showProgress(page, goals, before);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      Text('Where you are now', style: context.text.bodySmall?.copyWith(color: context.colors.muted)),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(errorText: _error),
            ),
          ),
          OutlinedButton(onPressed: _save, child: const Text('Update')),
        ],
      ),
    ],
  );
}
