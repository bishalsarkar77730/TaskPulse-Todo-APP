import 'dart:math';

import 'package:intl/intl.dart';

import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';
import 'habits.dart' show countDays, parseDay;
import 'plant.dart' show Species;
import 'stakes.dart';

const goalCategories = ['Learning', 'Health', 'Finance', 'Career', 'Personal', 'Other'];
const nearlyDone = 75;
const _behindAfter = 7, _quietAfter = 14;
const _behindBy = .25;
const maxCheckIns = 200, shownCheckIns = 5, _checkInWeek = 7;

enum GoalFilter { all, active, completed, overdue }

enum GoalSort { newest, deadline, progress, title }

DateTime? parseDeadline(Json goal) {
  final raw = '${goal['deadline'] ?? ''}';
  final text = raw.length > 10 ? raw.substring(0, 10) : raw;
  final date = DateTime.tryParse(text);
  return date != null && dateKey(date) == text ? DateTime.utc(date.year, date.month, date.day) : null;
}

List<Json> stepsOf(Json goal) => [for (final s in goal['steps'] as List? ?? const []) Json.from(s as Map)];
bool isDone(Json step) => step['done'] == true;
bool hasTarget(Json goal) => toDouble(goal['target']) > 0;

double goalProgress(Json goal) {
  if (hasTarget(goal)) return (toDouble(goal['current']) / toDouble(goal['target'])).clamp(0.0, 1.0);
  final steps = stepsOf(goal);
  return steps.isEmpty ? 0 : steps.where(isDone).length / steps.length;
}

bool isComplete(Json goal) {
  if (hasTarget(goal)) return toDouble(goal['current']) >= toDouble(goal['target']);
  final steps = stepsOf(goal);
  return steps.isNotEmpty && steps.every(isDone);
}

int goalPercent(Json goal) => (goalProgress(goal) * 100 + 1e-9).floor();

String formatNumber(double value) =>
    NumberFormat(value == value.truncateToDouble() ? '#,##0' : '#,##0.00', 'en_US').format(value);

String progressText(Json goal) {
  if (hasTarget(goal)) return '${formatNumber(toDouble(goal['current']))} of ${formatNumber(toDouble(goal['target']))}';
  final steps = stepsOf(goal), total = steps.length;
  return total == 0 ? 'No steps yet' : '${steps.where(isDone).length} of $total step${total == 1 ? '' : 's'}';
}

enum DeadlineKind { none, done, overdue, today, soon, upcoming, later }

typedef DeadlineStatus = ({DeadlineKind kind, int? days, String label});

DeadlineStatus deadlineStatus(Json goal, DateTime today) {
  final deadline = parseDeadline(goal);
  final days = deadline?.difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  String plural(int n) => '$n day${n == 1 ? '' : 's'}';
  final (kind, label) = switch (days) {
    _ when isComplete(goal) => (DeadlineKind.done, 'Completed'),
    null => (DeadlineKind.none, 'No deadline'),
    < 0 => (DeadlineKind.overdue, 'Overdue by ${plural(-days)}'),
    0 => (DeadlineKind.today, 'Due today'),
    <= 7 => (DeadlineKind.soon, '${plural(days)} left'),
    <= 30 => (DeadlineKind.upcoming, '${plural(days)} left'),
    _ => (DeadlineKind.later, 'Due ${DateFormat('dd MMM yyyy').format(deadline!)}'),
  };
  return (kind: kind, days: days, label: label);
}

DateTime _utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int passedQuarter(Json before, Json after) {
  final old = goalPercent(before), now = goalPercent(after);
  return const [100, 75, 50, 25].where((q) => old < q && q <= now).firstOrNull ?? 0;
}

({String? id, String text}) nextStep(Json goal) {
  if (isComplete(goal)) return (id: null, text: '');
  final open = stepsOf(goal).where((s) => !isDone(s)).firstOrNull;
  if (open != null) return (id: '${open['id']}', text: '${open['text'] ?? ''}');
  final text = hasTarget(goal)
      ? '${formatNumber(toDouble(goal['target']) - toDouble(goal['current']))} to go'
      : 'Add a first small step';
  return (id: null, text: text);
}

int? daysSpent(Json goal, DateTime today) {
  final created = parseDay(goal['created_at']);
  return created == null ? null : max(1, _utc(today).difference(created).inDays);
}

String _doneText(Json goal) => hasTarget(goal)
    ? '${progressText(goal)} reached'
    : stepsOf(goal).isEmpty
    ? 'No steps yet'
    : '${progressText(goal)} done';

String effortText(Json goal, DateTime today) {
  final days = daysSpent(goal, today);
  return '${_doneText(goal)}${days == null ? '' : ' in ${countDays(days)}'}.';
}

Stakes? giveUpStakes(Json goal, DateTime today) =>
    isComplete(goal) || goalPercent(goal) == 0 ? null : Stakes(goalPercent(goal), 0, 100, effortText(goal, today));

Stakes? untickStakes(Json goal, String stepId, DateTime today) {
  if (hasTarget(goal) || goalPercent(goal) < nearlyDone || justNow((goal['step_done_at'] as Map?)?[stepId])) {
    return null;
  }
  final steps = [
    for (final s in stepsOf(goal)) s['id'] == stepId ? {...s, 'done': false} : s,
  ];
  final after = goalPercent({...goal, 'steps': steps});
  return Stakes(goalPercent(goal), after, 100, '${effortText(goal, today)} Without this step it goes back to $after%.');
}

Stakes? postponeStakes(Json goal, String deadline, DateTime today) {
  final old = parseDeadline(goal), date = parseDeadline({'deadline': deadline});
  if (giveUpStakes(goal, today) == null || old == null || old.isBefore(_utc(today))) return null;
  if (date != null && !date.isAfter(old)) return null;
  String text(DateTime d) => DateFormat('dd MMM yyyy').format(d);
  final move = date == null
      ? 'The date, ${text(old)}, would be gone.'
      : 'The date moves from ${text(old)} to ${text(date)}.';
  return Stakes(goalPercent(goal), goalPercent(goal), 100, '${effortText(goal, today)} $move');
}

List<Json> checkInsOf(Json goal) => [
  for (final c in goal['check_ins'] as List? ?? const [])
    if (c is Map) Json.from(c),
];

double checkInAmount(Json entry) => max(0, toDouble(entry['amount']));

String checkInNote(Json entry) => entry['note'] is String ? (entry['note'] as String).trim() : '';

String _shortDate(DateTime day, DateTime today) =>
    DateFormat(day.year == today.year ? 'd MMM' : 'd MMM yyyy').format(day);

String checkInDay(Json entry, DateTime today) {
  final day = parseDay(entry['at']);
  if (day == null) return '';
  return switch (_utc(today).difference(day).inDays) {
    0 => 'Today',
    1 => 'Yesterday',
    _ => _shortDate(day, today),
  };
}

Json? todaysCheckIn(Json goal, DateTime today) {
  final day = _utc(today);
  return checkInsOf(goal).where((c) => parseDay(c['at']) == day).lastOrNull;
}

class AlreadyCheckedIn implements Exception {
  const AlreadyCheckedIn(this.entry);
  final Json entry;
  String get message => 'Already checked in today. You can change or undo today\'s check-in.';
  @override
  String toString() => message;
}

const letterPrompt = 'Write a note to open when you reach this goal';

bool hasLetter(Json goal) => '${goal['letter'] ?? ''}'.trim().isNotEmpty;
bool letterSealed(Json goal) => hasLetter(goal) && !isComplete(goal);
bool letterWaiting(Json goal) => hasLetter(goal) && isComplete(goal) && '${goal['letter_opened_at'] ?? ''}'.isEmpty;
DateTime? letterWritten(Json goal) => parseDay(goal['letter_at']) ?? parseDay(goal['created_at']);

String checkInSummary(Json goal, DateTime today) {
  final days = {for (final c in checkInsOf(goal)) ?parseDay(c['at'])};
  if (days.isEmpty) return 'No check-ins yet';
  final last = days.reduce((a, b) => a.isAfter(b) ? a : b), now = _utc(today);
  final week = days.where((d) => now.difference(d).inDays >= 0 && now.difference(d).inDays < _checkInWeek).length;
  final when = switch (now.difference(last).inDays) {
    0 => 'today',
    1 => 'yesterday',
    _ => _shortDate(last, today),
  };
  return '$week check-in${week == 1 ? '' : 's'} this week · last $when';
}

enum NudgeKind { overdue, behind, quiet }

({NudgeKind kind, String text})? nudge(Json goal, DateTime today) {
  if (isComplete(goal)) return null;
  today = _utc(today);
  final spent = daysSpent(goal, today), deadline = parseDeadline(goal);
  if (deadline != null && deadline.isBefore(today)) {
    final days = countDays(today.difference(deadline).inDays);
    return (kind: NudgeKind.overdue, text: '${_doneText(goal)}, and the date was $days ago.');
  }
  if (deadline != null && spent != null) {
    final total = deadline.difference(today).inDays + spent;
    if (spent >= _behindAfter && spent / total - goalProgress(goal) >= _behindBy) {
      return (kind: NudgeKind.behind, text: '${_doneText(goal)}, and $spent of $total days have passed.');
    }
  }
  if (goalPercent(goal) == 0) {
    return spent != null && spent >= _quietAfter
        ? (kind: NudgeKind.quiet, text: 'Added ${countDays(spent)} ago and not started yet.')
        : null;
  }
  final last = parseDay(goal['progressed_at']);
  if (last == null) return null;
  final idle = today.difference(last).inDays;
  return idle < _quietAfter
      ? null
      : (kind: NudgeKind.quiet, text: '${_doneText(goal)}. The last progress was ${countDays(idle)} ago.');
}

typedef GoalsSummary = ({int count, int completed, int active, int overdue});

class GoalsController {
  GoalsController(this.db, {this.now = DateTime.now});
  final AppDatabase db;
  final DateTime Function() now;

  DeadlineStatus deadline(Json goal) => deadlineStatus(goal, now());

  List<Json> goals({GoalFilter filter = GoalFilter.all, String? category, GoalSort sort = GoalSort.newest}) {
    bool matches(Json g) =>
        (category == null || _or(g['category'], 'Other') == category) &&
        switch (filter) {
          GoalFilter.all => true,
          GoalFilter.active => !isComplete(g),
          GoalFilter.completed => isComplete(g),
          GoalFilter.overdue => deadline(g).kind == DeadlineKind.overdue,
        };
    String created(Json g) => '${g['created_at'] ?? ''}';
    String due(Json g) => '${isComplete(g) ? 1 : 0}${parseDeadline(g) == null ? '1' : '0${g['deadline']}'}';
    return db.goals.views().where(matches).toList()..sort((a, b) {
      final order = switch (sort) {
        GoalSort.newest => 0,
        GoalSort.deadline => due(a).compareTo(due(b)),
        GoalSort.progress => goalProgress(b).compareTo(goalProgress(a)),
        GoalSort.title => '${a['title'] ?? ''}'.toLowerCase().compareTo('${b['title'] ?? ''}'.toLowerCase()),
      };
      return order != 0 ? order : created(b).compareTo(created(a));
    });
  }

  Json? get(String id) => db.goals.get(id);

  GoalsSummary summary() {
    final all = db.goals.views(), completed = all.where(isComplete).length;
    return (
      count: all.length,
      completed: completed,
      active: all.length - completed,
      overdue: all.where((g) => deadline(g).kind == DeadlineKind.overdue).length,
    );
  }

  Future<Json> add(Json data) async => db.goals.save({
    if ('${data['letter'] ?? ''}'.trim().isNotEmpty) 'letter_at': nowIso(),
    ..._clean({
      'title': '',
      'description': '',
      'why': '',
      'category': '',
      'deadline': '',
      'steps': const [],
      'target': 0,
      'current': 0,
      ...data,
    }),
    'created_at': nowIso(),
  });

  Future<Json?> update(String id, Json data) async {
    final goal = get(id);
    if (goal == null) return null;
    if (toDouble(data['current']) > toDouble(goal['current'])) goal['progressed_at'] = nowIso();
    final clean = _clean(data);
    if (clean.containsKey('letter') && clean['letter'] != '${goal['letter'] ?? ''}'.trim()) {
      goal['letter_at'] = nowIso();
    }
    return db.goals.save(goal..addAll(clean));
  }

  Future<Json?> setCurrent(String id, double value) => update(id, {'current': value < 0 ? 0 : value});

  static String _or(Object? value, String fallback) => '${value ?? ''}'.isEmpty ? fallback : '$value';

  static Json _clean(Json data) => {
    for (final MapEntry(:key, :value) in data.entries)
      key: switch (key) {
        'title' =>
          '${value ?? ''}'.trim().isEmpty ? throw const FormatException('Give the goal a title.') : '$value'.trim(),
        'description' || 'why' => '${value ?? ''}'.trim(),
        'category' => goalCategories.contains(value) ? value : 'Other',
        'deadline' => value ?? '',
        'plant' => Species.values.any((s) => s.name == value) ? value : '',
        'letter' => '${value ?? ''}'.trim(),
        'steps' => [
          for (final step in value as List? ?? const [])
            if ('${(step as Map)['text'] ?? ''}'.trim() case final text when text.isNotEmpty)
              {'id': _or(step['id'], newId()), 'text': text, 'done': step['done'] == true},
        ],
        'target' || 'current' => toDouble(value),
        _ => throw ArgumentError.value(key, 'data', 'Not a goal field'),
      },
  };

  Future<bool> _editSteps(
    String id,
    List<Json>? Function(List<Json> steps) change, [
    void Function(Json goal)? alsoChange,
  ]) async {
    final goal = get(id);
    final steps = goal == null ? null : change(stepsOf(goal));
    if (steps == null) return false;
    alsoChange?.call(goal!);
    await db.goals.save(goal!..['steps'] = steps);
    return true;
  }

  Future<bool> addStep(String id, String text, {bool first = false}) => _editSteps(id, (steps) {
    if (text.trim().isEmpty) return null;
    final open = first ? steps.indexWhere((s) => !isDone(s)) : -1;
    return steps..insert(open < 0 ? steps.length : open, {'id': newId(), 'text': text.trim(), 'done': false});
  });

  Future<bool> setStep(String id, String stepId, {bool? done, String? text}) => _editSteps(
    id,
    (steps) {
      final step = steps.where((s) => s['id'] == stepId).firstOrNull;
      if (step == null || text?.trim() == '') return null;
      if (done != null) step['done'] = done;
      if (text != null) step['text'] = text.trim();
      return steps;
    },
    (goal) {
      if (done == null) return;
      final moments = Json.from(goal['step_done_at'] as Map? ?? const {})..remove(stepId);
      if (done) moments[stepId] = goal['progressed_at'] = nowIso();
      goal['step_done_at'] = moments;
    },
  );

  Future<bool> removeStep(String id, String stepId) => _editSteps(id, (steps) {
    final kept = steps.where((s) => s['id'] != stepId).toList();
    return kept.length == steps.length ? null : kept;
  });

  Future<bool> insertStep(String id, int index, Json step) => _editSteps(
    id,
    (steps) => steps.any((s) => s['id'] == step['id']) ? null : (steps..insert(index.clamp(0, steps.length), step)),
  );

  Future<bool> moveStep(String id, String stepId, int delta) => _editSteps(id, (steps) {
    final from = steps.indexWhere((s) => s['id'] == stepId);
    if (from < 0) return null;
    final to = (from + delta).clamp(0, steps.length - 1);
    return to == from ? null : (steps..insert(to, steps.removeAt(from)));
  });

  Future<Json?> checkIn(String id, {String note = '', double amount = 0}) async {
    final goal = get(id);
    if (goal == null) return null;
    final at = nowIso();
    if (todaysCheckIn(goal, parseDay(at)!) case final done?) throw AlreadyCheckedIn(done);
    final entry = <String, dynamic>{'id': newId(), 'at': at, 'note': note.trim()};
    if (hasTarget(goal) && amount.isFinite && amount > 0) {
      entry['amount'] = amount;
      goal['current'] = toDouble(goal['current']) + amount;
    }
    final items = [...goal['check_ins'] as List? ?? const [], entry];
    goal['check_ins'] = items.length > maxCheckIns ? items.sublist(items.length - maxCheckIns) : items;
    goal['progressed_at'] = at;
    await db.goals.save(goal);
    return entry;
  }

  Future<bool> removeCheckIn(String id, String checkInId) async {
    final goal = get(id);
    if (goal == null) return false;
    final items = [...goal['check_ins'] as List? ?? const []];
    final at = items.indexWhere((c) => c is Map && c['id'] == checkInId);
    if (at < 0) return false;
    final amount = checkInAmount(Json.from(items.removeAt(at) as Map));
    if (amount > 0) goal['current'] = max(0.0, toDouble(goal['current']) - amount);
    goal['check_ins'] = items;
    await db.goals.save(goal);
    return true;
  }

  Future<Json?> editCheckIn(String id, String checkInId, {String? note, double? amount}) async {
    final goal = get(id);
    if (goal == null) return null;
    final items = [...goal['check_ins'] as List? ?? const []];
    final at = items.indexWhere((c) => c is Map && c['id'] == checkInId);
    if (at < 0) return null;
    final entry = Json.from(items[at] as Map);
    if (note != null) entry['note'] = note.trim();
    if (amount != null && hasTarget(goal) && amount.isFinite) {
      final old = checkInAmount(entry), now = max(0.0, amount);
      goal['current'] = max(0.0, toDouble(goal['current']) + now - old);
      if (now > 0) {
        entry['amount'] = now;
      } else {
        entry.remove('amount');
      }
    }
    items[at] = entry;
    goal['check_ins'] = items;
    await db.goals.save(goal);
    return entry;
  }

  Future<bool> openLetter(String id) async {
    final goal = get(id);
    if (goal == null || !letterWaiting(goal)) return false;
    await db.goals.save(goal..['letter_opened_at'] = nowIso());
    return true;
  }

  Future<bool> insertCheckIn(String id, int index, Json entry) async {
    final goal = get(id);
    if (goal == null) return false;
    final items = [...goal['check_ins'] as List? ?? const []];
    if (items.any((c) => c is Map && c['id'] == entry['id'])) return false;
    final amount = checkInAmount(entry);
    if (amount > 0) goal['current'] = toDouble(goal['current']) + amount;
    goal['check_ins'] = items..insert(index.clamp(0, items.length), entry);
    await db.goals.save(goal);
    return true;
  }

  Future<void> delete(String id) => db.goals.delete(id);

  Future<void> undoDelete(String id) async {
    final item = db.trash.all().where((t) => t['type'] == 'goal' && (t['payload'] as Map)['id'] == id).firstOrNull;
    if (item != null) await db.trash.restore('${item['id']}');
  }
}
