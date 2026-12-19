import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:provider/provider.dart';

import '../../controllers/garden/garden.dart';
import '../../controllers/goals.dart';
import '../../controllers/plant.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/living.dart';
import '../../widgets/widgets.dart';
import 'goal_actions.dart';
import 'goal_form.dart';

Future<void> checkInGoal(BuildContext context, GoalsController goals, Json goal) {
  final page = Navigator.of(context).context;
  if (todaysCheckIn(goal, goals.now()) case final entry?) {
    return showFormSheet<void>(
      context,
      title: 'Checked in today',
      builder: (_) => [_TodayForm(goals, goal, entry, page)],
    );
  }
  return showFormSheet<void>(context, title: 'Check in', builder: (_) => [_CheckInForm(goals, goal, page)]);
}

Future<void> afterCheckIn(BuildContext page, GoalsController goals, Json before) async {
  final id = '${before['id']}', after = goals.get(id);
  if (after == null || !page.mounted) return;
  final now = goals.now(), was = goalPlant(before, now), plant = goalPlant(after, now);
  if (passedQuarter(before, after) > 0) {
    HapticFeedback.lightImpact();
    await showProgress(page, goals, before);
    return;
  }
  await feelCheckIn(was, plant);
  if (!page.mounted) return;
  notify(page, 'Checked in');
  if (!worthAMoment(was, plant)) return;
  final voice = goalVoice(after, now, name: page.read<AppDatabase>().auth.name);
  await showPlantMoment(
    page,
    plant: plant,
    title: plant.comeback ? 'It came back' : 'It just became ${_article(plant.stageName)}',
    line: voice.line,
  );
}

String _article(String noun) => '${'aeiou'.contains(noun[0]) ? 'an' : 'a'} $noun';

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
    try {
      await goals.checkIn(id, note: _note.text, amount: amount);
    } on AlreadyCheckedIn catch (refused) {
      if (page.mounted) notify(page, refused.message);
      return;
    }
    if (before != null && page.mounted) await afterCheckIn(page, goals, before);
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

class _TodayForm extends StatefulWidget {
  const _TodayForm(this.goals, this.goal, this.entry, this.page);
  final GoalsController goals;
  final Json goal, entry;
  final BuildContext page;

  @override
  State<_TodayForm> createState() => _TodayFormState();
}

class _TodayFormState extends State<_TodayForm> {
  late final bool _target = hasTarget(widget.goal);
  late final _amount = TextEditingController(
    text: checkInAmount(widget.entry) > 0 ? plainNumber(checkInAmount(widget.entry)) : '',
  );
  late final _note = TextEditingController(text: checkInNote(widget.entry));
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = _target ? readNumber(_amount.text) : null;
    setState(() => _error = _target && amount == null ? 'Enter a number.' : null);
    if (_error != null) return;
    final goals = widget.goals, id = '${widget.goal['id']}', before = goals.get(id), page = widget.page;
    Navigator.pop(context);
    await goals.editCheckIn(id, '${widget.entry['id']}', note: _note.text, amount: amount);
    if (before == null || !page.mounted) return;
    final after = goals.get(id);
    if (after != null && passedQuarter(before, after) > 0) {
      await showProgress(page, goals, before);
    } else {
      notify(page, 'Check-in updated');
    }
  }

  void _undo() {
    final goals = widget.goals, id = '${widget.goal['id']}', entry = widget.entry, page = widget.page;
    final index = checkInsOf(widget.goal).indexWhere((c) => c['id'] == entry['id']);
    Navigator.pop(context);
    notify(page, 'Check-in removed', action: 'Undo', onAction: () => goals.insertCheckIn(id, index, entry));
    goals.removeCheckIn(id, '${entry['id']}');
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        spacing: 8,
        children: [
          Icon(Icons.check_circle, size: 18, color: context.colors.positive),
          Expanded(
            child: Text(
              'One check-in a day. You can change today\'s or take it back.',
              style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (_target)
        Field(
          'Progress added today',
          child: TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(hintText: '0', helperText: 'Now ${progressText(widget.goal)}', errorText: _error),
          ),
        ),
      Field(
        'Note',
        child: TextField(
          controller: _note,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(hintText: 'What did you do?'),
        ),
      ),
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _undo,
              style: OutlinedButton.styleFrom(foregroundColor: context.colors.negative),
              child: const Text('Undo check-in'),
            ),
          ),
          Expanded(
            child: FilledButton(onPressed: _save, child: const Text('Save changes')),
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
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (final (i, entry) in shown.indexed)
                    _CheckInRow(goals, goal, entry, today: today, first: i == 0, last: i == shown.length - 1),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CheckInRow extends StatelessWidget {
  const _CheckInRow(this.goals, this.goal, this.entry, {required this.today, required this.first, required this.last});
  final GoalsController goals;
  final Json goal, entry;
  final DateTime today;
  final bool first, last;

  void _remove(BuildContext context) {
    final id = '${goal['id']}';
    final index = checkInsOf(goal).indexWhere((c) => c['id'] == entry['id']);
    notify(context, 'Check-in removed', action: 'Undo', onAction: () => goals.insertCheckIn(id, index, entry));
    goals.removeCheckIn(id, '${entry['id']}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, amount = checkInAmount(entry), note = checkInNote(entry);
    final rail = c.isDark ? c.strokeStrong : c.stroke;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: 16),
          SizedBox(
            width: 78,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(checkInDay(entry, today), style: context.text.labelMedium?.copyWith(color: c.text2)),
            ),
          ),
          SizedBox(
            width: 20,
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: VerticalDivider(width: 2, thickness: 2, color: first ? Colors.transparent : rail),
                  ),
                ),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: amount > 0 ? c.positive : c.accent,
                    border: Border.all(color: c.surface, width: 2),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: VerticalDivider(width: 2, thickness: 2, color: last ? Colors.transparent : rail),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (amount > 0) Tag('+${formatNumber(amount)}', tone: Tone.positive),
                    if (note.isNotEmpty || amount == 0)
                      Text(
                        note.isNotEmpty ? note : 'Worked on it',
                        style: note.isNotEmpty
                            ? context.text.bodyMedium
                            : context.text.bodyMedium?.copyWith(color: c.muted),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: IconButton(
              tooltip: 'Remove check-in',
              icon: Icon(Icons.close, size: 18, color: c.faint),
              onPressed: () => _remove(context),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
