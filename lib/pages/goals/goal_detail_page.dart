import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/garden/garden.dart';
import '../../controllers/garden/rings.dart';
import '../../controllers/garden/story.dart';
import '../../controllers/goals.dart';
import '../../controllers/plant.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/living.dart';
import '../../widgets/moments.dart';
import '../../widgets/widgets.dart';
import '../garden/rings.dart';
import 'goal_actions.dart';
import 'goal_check_ins.dart';
import 'goal_form.dart';
import 'goal_steps.dart';
import 'progress_ring.dart';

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
  Widget build(BuildContext context) =>
      ProgressLine(value: goalProgress(goal), color: isComplete(goal) ? context.colors.positive : null);
}

class GoalDetailPage extends StatelessWidget {
  const GoalDetailPage(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final goals = GoalsController(context.watch<AppDatabase>()), goal = goals.get(id);
    if (goal == null) {
      return Scaffold(
        appBar: const GlassAppBar(large: false),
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
      body: PageBody(
        bar: GlassAppBar(
          large: false,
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
        children: [
          Text('${goal['title'] ?? ''}', style: context.text.headlineMedium),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tag('${goal['category'] ?? 'Other'}', icon: Icons.sell_outlined),
              if (status.kind != DeadlineKind.none) DeadlineTag(status),
              if (deadline != null && status.kind != DeadlineKind.later)
                Text('Due ${DateFormat('d MMM yyyy').format(deadline)}', style: small),
            ],
          ),
          if (description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.md),
              child: Text(description, style: context.text.bodyMedium?.copyWith(color: c.text2)),
            ),
          const SizedBox(height: Space.xl),
          _Hero(goals, goal),
          if (nudge(goal, goals.now()) case final hint?) ...[
            const SizedBox(height: Space.md),
            _Nudge(goals, goal, hint.text),
          ],
          LetterCard(goals, goal),
          if (goalOnThisDay(goal, goals.now()) case final memory?) OnThisDayCard(memory),
          _NextStep(goals, goal),
          GoalCheckIns(goals, goal),
          GoalSteps(goals, goal),
          StoryTimeline(goalStory(goal, goals.now()), today: goals.now()),
          if (goalRings(goal, goals.now()) case final rings when rings.isNotEmpty) ...[
            const SectionTitle('Growth rings'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Center(child: GrowthRings(rings)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero(this.goals, this.goal);
  final GoalsController goals;
  final Json goal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, id = '${goal['id']}', done = isComplete(goal), now = goals.now();
    final small = context.text.bodySmall?.copyWith(color: c.text2);
    final plant = goalPlant(goal, now), today = todaysCheckIn(goal, now);
    final name = context.read<AppDatabase>().auth.name;
    final facts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: 10,
          children: [
            Text(
              '${goalPercent(goal)}%',
              style: context.text.displaySmall?.copyWith(
                fontSize: 30,
                letterSpacing: -0.8,
                color: done ? c.positive : c.text,
              ),
            ),
            Flexible(child: Text(progressText(goal), style: context.text.titleSmall?.copyWith(color: c.text2))),
          ],
        ),
        const SizedBox(height: 8),
        ProgressLine(value: goalProgress(goal), color: done ? c.positive : null),
        const SizedBox(height: 8),
        Text(checkInSummary(goal, now), style: small),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        child: LayoutBuilder(
          builder: (context, size) {
            final roomy = size.maxWidth >= 290 && MediaQuery.textScalerOf(context).scale(10) <= 13;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LivingHero(
                  plant: plant,
                  voice: goalVoice(goal, now, name: name),
                  why: goalWhy(goal).trim(),
                  size: roomy ? 150 : 136,
                ),
                const SizedBox(height: Space.lg),
                facts,
                const SizedBox(height: Space.xl),
                if (today == null)
                  FilledButton.icon(
                    onPressed: () => checkInGoal(context, goals, goal),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.water_drop_outlined),
                    label: const Text('Check in'),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () => checkInGoal(context, goals, goal),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: c.positive),
                    icon: const Icon(Icons.check),
                    label: const Text('Checked in today'),
                  ),
                if (hasTarget(goal)) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: Space.lg),
                    child: Divider(),
                  ),
                  _CurrentValue(goals, id, toDouble(goal['current']), key: ValueKey(toDouble(goal['current']))),
                  if (stepsOf(goal).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text('Steps don\'t change the percentage while there is a target.', style: small),
                    ),
                ],
              ],
            );
          },
        ),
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
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
          child: AnimatedSwitcher(
            duration: motion(context, 250),
            child: Row(
              key: ValueKey((id, next.text)),
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text('Next step', style: context.text.labelMedium?.copyWith(color: c.accentText)),
                      Text(next.text, style: context.text.titleMedium),
                    ],
                  ),
                ),
                if (id != null)
                  CheckCircle(
                    label: 'Tick step: ${next.text}',
                    checked: _ticked != null,
                    onTap: () => _tick(next),
                    size: 52,
                  ),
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
  Widget build(BuildContext context) {
    final c = context.colors;
    return Card(
      color: c.warningSoft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(Icons.tips_and_updates_outlined, size: 20, color: c.warning),
                ),
                Expanded(child: Text('$text A smaller step or a new date can help.')),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton(onPressed: () => _smallerStep(context), child: const Text('Add a smaller step')),
                  TextButton(onPressed: () => _newDate(context), child: const Text('New date')),
                ],
              ),
            ),
          ],
        ),
      ),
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
