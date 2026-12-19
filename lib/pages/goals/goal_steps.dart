import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/goals.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'goal_actions.dart';

class GoalSteps extends StatelessWidget {
  const GoalSteps(this.goals, this.goal, {super.key});
  final GoalsController goals;
  final Json goal;

  @override
  Widget build(BuildContext context) {
    final id = '${goal['id']}', steps = stepsOf(goal), muted = context.colors.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(steps.isEmpty ? 'Steps' : 'Steps, ${steps.where(isDone).length} of ${steps.length} done'),
        if (steps.isEmpty)
          Text('Break the goal into small steps you can tick off.', style: TextStyle(color: muted))
        else
          Card(
            child: ReorderableListView(
              shrinkWrap: true,
              proxyDecorator: (child, _, _) => Material(
                color: context.colors.surface,
                elevation: 6,
                shadowColor: context.colors.shadow,
                borderRadius: const BorderRadius.all(cardRadius),
                child: child,
              ),
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) => goals.moveStep(id, '${steps[from]['id']}', to - from),
              children: [
                for (final (i, step) in steps.indexed)
                  ReorderableDelayedDragStartListener(
                    key: ValueKey(step['id']),
                    index: i,
                    child: _StepRow(goals, goal, step, index: i, last: i == steps.length - 1),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        _NewStep(goals, id),
        if (steps.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Hold a step and drag it to change the order.',
              style: context.text.bodySmall?.copyWith(color: muted),
            ),
          ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow(this.goals, this.goal, this.step, {required this.index, required this.last});
  final GoalsController goals;
  final Json goal, step;
  final int index;
  final bool last;

  String get goalId => '${goal['id']}';
  String get _id => '${step['id']}';
  String get _text => '${step['text'] ?? ''}';

  void _remove(BuildContext context) {
    notify(context, 'Step removed', action: 'Undo', onAction: () => goals.insertStep(goalId, index, step));
    goals.removeStep(goalId, _id);
  }

  Future<void> _edit(BuildContext context) => showFormSheet<void>(
    context,
    title: 'Edit step',
    builder: (_) => [
      StepForm(
        text: _text,
        onSave: (text) => goals.setStep(goalId, _id, text: text),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors, done = isDone(step);
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: CheckboxListTile(
                value: done,
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsets.only(left: 4),
                horizontalTitleGap: 4,
                title: Text(
                  _text,
                  style: done
                      ? TextStyle(color: c.faint, decoration: TextDecoration.lineThrough, decorationColor: c.faint)
                      : null,
                ),
                onChanged: (value) {
                  if (value!) HapticFeedback.mediumImpact();
                  tickStep(context, goals, goal, _id, value);
                },
              ),
            ),
            PopupMenuButton<VoidCallback>(
              tooltip: 'Step options',
              icon: Icon(Icons.more_vert, color: c.muted),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(value: () => _edit(context), child: const Text('Edit')),
                if (index > 0)
                  PopupMenuItem(value: () => goals.moveStep(goalId, _id, -1), child: const Text('Move up')),
                if (!last) PopupMenuItem(value: () => goals.moveStep(goalId, _id, 1), child: const Text('Move down')),
                PopupMenuItem(value: () => _remove(context), child: const Text('Remove')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class StepForm extends StatefulWidget {
  const StepForm({super.key, required this.text, required this.onSave});
  final String text;
  final void Function(String text) onSave;

  @override
  State<StepForm> createState() => StepFormState();
}

class StepFormState extends State<StepForm> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    if (_text.text.trim().isEmpty) return;
    Navigator.pop(context);
    widget.onSave(_text.text);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      TextField(
        controller: _text,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (_) => _save(),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}

class _NewStep extends StatefulWidget {
  const _NewStep(this.goals, this.goalId);
  final GoalsController goals;
  final String goalId;

  @override
  State<_NewStep> createState() => _NewStepState();
}

class _NewStepState extends State<_NewStep> {
  final _text = TextEditingController(), _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    widget.goals.addStep(widget.goalId, _text.text);
    _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Expanded(
        child: TextField(
          controller: _text,
          focusNode: _focus,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onEditingComplete: _add,
          decoration: const InputDecoration(hintText: 'Add a step'),
        ),
      ),
      IconButton.filledTonal(
        tooltip: 'Add step',
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        onPressed: _add,
        icon: const Icon(Icons.add),
      ),
    ],
  );
}
