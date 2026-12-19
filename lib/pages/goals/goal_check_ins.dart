import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/goals.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'goal_actions.dart';
import 'goal_form.dart';

Future<void> checkInGoal(BuildContext context, GoalsController goals, Json goal) => showFormSheet<void>(
  context,
  title: 'Check in',
  builder: (_) => [_CheckInForm(goals, goal, Navigator.of(context).context)],
);

class _CheckInForm extends StatefulWidget {
  const _CheckInForm(this.goals, this.goal, this.page);
  final GoalsController goals;
  final Json goal;
  final BuildContext page;

  @override
  State<_CheckInForm> createState() => _CheckInFormState();
}

class _CheckInFormState extends State<_CheckInForm> {
  final _amount = TextEditingController(), _note = TextEditingController();
  late final bool _target = hasTarget(widget.goal);
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = _target ? readNumber(_amount.text) : 0.0;
    setState(() => _error = amount == null ? 'Enter a number.' : null);
    if (amount == null) return;
    final goals = widget.goals, id = '${widget.goal['id']}', before = goals.get(id), page = widget.page;
    Navigator.pop(context);
    HapticFeedback.mediumImpact();
    await goals.checkIn(id, note: _note.text, amount: amount);
    if (before == null || !page.mounted) return;
    final after = goals.get(id);
    if (after != null && passedQuarter(before, after) > 0) {
      await showProgress(page, goals, before);
    } else {
      notify(page, 'Checked in');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('${widget.goal['title'] ?? ''}', style: context.text.bodyMedium?.copyWith(color: context.colors.muted)),
      const SizedBox(height: 12),
      if (_target)
        Field(
          'Add progress',
          child: TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              hintText: '0',
              helperText: 'Now ${progressText(widget.goal)}',
              errorText: _error,
            ),
          ),
        ),
      Field(
        'Note (optional)',
        child: TextField(
          controller: _note,
          autofocus: !_target,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(hintText: 'What did you do?'),
        ),
      ),
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ),
          Expanded(
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ],
      ),
    ],
  );
}

class GoalCheckIns extends StatelessWidget {
  const GoalCheckIns(this.goals, this.goal, {super.key});
  final GoalsController goals;
  final Json goal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, items = checkInsOf(goal), today = goals.now();
    final shown = items.reversed.take(shownCheckIns).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Check-ins'),
        if (shown.isEmpty)
          Text('Press Check in whenever you work on this goal.', style: TextStyle(color: c.muted))
        else
          Card(
            child: Column(
              children: [
                for (final (i, entry) in shown.indexed)
                  _CheckInRow(goals, goal, entry, today: today, last: i == shown.length - 1),
              ],
            ),
          ),
      ],
    );
  }
}

class _CheckInRow extends StatelessWidget {
  const _CheckInRow(this.goals, this.goal, this.entry, {required this.today, required this.last});
  final GoalsController goals;
  final Json goal, entry;
  final DateTime today;
  final bool last;

  void _remove(BuildContext context) {
    final id = '${goal['id']}';
    final index = checkInsOf(goal).indexWhere((c) => c['id'] == entry['id']);
    notify(context, 'Check-in removed', action: 'Undo', onAction: () => goals.insertCheckIn(id, index, entry));
    goals.removeCheckIn(id, '${entry['id']}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, amount = checkInAmount(entry), note = checkInNote(entry);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: 14),
        child: Row(
          spacing: 10,
          children: [
            SizedBox(
              width: 82,
              child: Text(checkInDay(entry, today), style: context.text.bodySmall?.copyWith(color: c.muted)),
            ),
            if (amount > 0)
              Text(
                '+${formatNumber(amount)}',
                style: TextStyle(color: c.positive, fontWeight: FontWeight.w600),
              ),
            Expanded(
              child: Text(
                note.isNotEmpty ? note : (amount > 0 ? '' : 'Worked on it'),
                style: note.isNotEmpty ? null : TextStyle(color: c.muted),
              ),
            ),
            IconButton(
              tooltip: 'Remove check-in',
              icon: Icon(Icons.close, size: 18, color: c.muted),
              onPressed: () => _remove(context),
            ),
          ],
        ),
      ),
    );
  }
}
