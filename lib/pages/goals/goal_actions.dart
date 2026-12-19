import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/goals.dart';
import '../../core/format.dart';
import '../../models/merge.dart';
import '../../widgets/living.dart';
import '../../widgets/moments.dart';
import '../../widgets/widgets.dart';

String goalWhy(Json goal) => '${goal['why'] ?? ''}';

Future<void> tickStep(BuildContext context, GoalsController goals, Json goal, String stepId, bool done) async {
  final id = '${goal['id']}', stakes = done ? null : untickStakes(goal, stepId, goals.now());
  if (stakes != null) {
    final sure = await askStakes(
      context,
      key: 'untick/$id',
      title: 'Untick this step?',
      stakes: stakes,
      unit: '%',
      caption: 'done',
      why: goalWhy(goal),
      go: 'Untick step',
    );
    if (!sure) return;
  }
  await goals.setStep(id, stepId, done: done);
  if (done && context.mounted) await showProgress(context, goals, goal);
}

Future<void> showProgress(BuildContext context, GoalsController goals, Json before) async {
  final goal = goals.get('${before['id']}');
  if (goal == null) return;
  final quarter = passedQuarter(before, goal), text = effortText(goal, goals.now());
  if (quarter == 0) return;
  if (quarter < 100) {
    HapticFeedback.heavyImpact();
    return notify(context, '${goalPercent(goal)}% of the way. $text');
  }
  await Future<void>.delayed(motion(context, 600));
  if (!context.mounted) return;
  await celebrate(
    context,
    title: '${goal['title'] ?? ''}',
    number: 100,
    unit: '%',
    caption: 'done',
    text: text,
    why: goalWhy(goal),
  );
  final now = goals.get('${goal['id']}');
  if (now != null && letterWaiting(now) && context.mounted) await revealLetter(context, goals, now);
}

Future<void> deleteGoal(BuildContext context, GoalsController goals, Json goal, VoidCallback gone) async {
  final id = '${goal['id']}', stakes = giveUpStakes(goal, goals.now());
  if (stakes != null) {
    final sure = await askStakes(
      context,
      key: 'delete/$id',
      title: 'Give up ${goal['title'] ?? 'this goal'}?',
      stakes: stakes,
      unit: '%',
      caption: 'done',
      why: goalWhy(goal),
      go: 'Delete goal',
    );
    if (!sure || !context.mounted) return;
  }
  notify(context, 'Goal deleted', action: 'Undo', onAction: () => goals.undoDelete(id));
  gone();
  await goals.delete(id);
}

Future<bool> mayPostpone(BuildContext context, GoalsController goals, Json goal, String deadline) async {
  final stakes = postponeStakes(goal, deadline, goals.now());
  return stakes == null ||
      await askStakes(
        context,
        key: 'postpone/${goal['id']}',
        title: deadline.isEmpty ? 'Remove the date?' : 'Move the date back?',
        stakes: stakes,
        unit: '%',
        caption: 'done',
        why: goalWhy(goal),
        go: deadline.isEmpty ? 'Remove the date' : 'Move the date',
      );
}

Future<DateTime?> pickDeadline(BuildContext context, DateTime? current) {
  final now = dateOnly(DateTime.now()), initial = dateOnly(current ?? addDays(now, 30));
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: initial.isBefore(now) ? initial : now,
    lastDate: DateTime(now.year + 50, 12, 31),
  );
}
