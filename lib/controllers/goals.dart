/// Goals: steps, progress and deadlines, ported from
/// soft/taskpulse/controllers/goals.py.
///
/// Records: `{id, title, description, category, deadline: 'YYYY-MM-DD' | '',
/// steps: [{id, text, done}], target, current, created_at}`. Progress follows
/// the numeric target when there is one, otherwise the steps that are done.
library;

import 'package:intl/intl.dart';

import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';

const goalCategories = ['Learning', 'Health', 'Finance', 'Career', 'Personal', 'Other'];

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

/// From 0 to 1.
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

/// `12,400` or `12.50`.
String formatNumber(double value) =>
    NumberFormat(value == value.truncateToDouble() ? '#,##0' : '#,##0.00', 'en_US').format(value);

/// "4 of 10", "1 of 3 steps" or "No steps yet".
String progressText(Json goal) {
  if (hasTarget(goal)) return '${formatNumber(toDouble(goal['current']))} of ${formatNumber(toDouble(goal['target']))}';
  final steps = stepsOf(goal), total = steps.length;
  return total == 0 ? 'No steps yet' : '${steps.where(isDone).length} of $total step${total == 1 ? '' : 's'}';
}

enum DeadlineKind { none, done, overdue, today, soon, upcoming, later }

/// [days] until the deadline, negative when it has passed.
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

typedef GoalsSummary = ({int count, int completed, int active, int overdue, double averageProgress});

/// Saving throws a [FormatException] whose message is for the user.
class GoalsController {
  GoalsController(this.db, {this.now = DateTime.now});
  final AppDatabase db;
  final DateTime Function() now;

  DeadlineStatus deadline(Json goal) => deadlineStatus(goal, now());

  List<Json> goals(
      {GoalFilter filter = GoalFilter.all, String? category, GoalSort sort = GoalSort.newest, String query = ''}) {
    final words = query.trim().toLowerCase();
    bool matches(Json g) =>
        (category == null || _or(g['category'], 'Other') == category) &&
        (words.isEmpty ||
            '${g['title'] ?? ''}'.toLowerCase().contains(words) ||
            '${g['description'] ?? ''}'.toLowerCase().contains(words)) &&
        switch (filter) {
          GoalFilter.all => true,
          GoalFilter.active => !isComplete(g),
          GoalFilter.completed => isComplete(g),
          GoalFilter.overdue => deadline(g).kind == DeadlineKind.overdue,
        };
    String created(Json g) => '${g['created_at'] ?? ''}';
    // Finished goals last, then those without a deadline, then by date.
    String due(Json g) => '${isComplete(g) ? 1 : 0}${parseDeadline(g) == null ? '1' : '0${g['deadline']}'}';
    // Newest first is also the order among equals.
    return db.goals.all().where(matches).toList()
      ..sort((a, b) {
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
    final all = db.goals.all(), completed = all.where(isComplete).length;
    return (
      count: all.length,
      completed: completed,
      active: all.length - completed,
      overdue: all.where((g) => deadline(g).kind == DeadlineKind.overdue).length,
      averageProgress: all.isEmpty ? 0 : all.map(goalProgress).reduce((a, b) => a + b) / all.length,
    );
  }

  Future<Json> add(Json data) async => db.goals.save({
        ..._clean({'title': '', 'description': '', 'category': '', 'deadline': '', 'steps': const [], 'target': 0, 'current': 0, ...data}),
        'created_at': nowIso(),
      });

  /// Changes only the fields in [data].
  Future<Json?> update(String id, Json data) async {
    final goal = get(id);
    return goal == null ? null : db.goals.save(goal..addAll(_clean(data)));
  }

  Future<Json?> setCurrent(String id, double value) => update(id, {'current': value < 0 ? 0 : value});

  static String _or(Object? value, String fallback) => '${value ?? ''}'.isEmpty ? fallback : '$value';

  /// The known fields of [data] as they are stored.
  static Json _clean(Json data) => {
        for (final MapEntry(:key, :value) in data.entries)
          key: switch (key) {
            'title' => '${value ?? ''}'.trim().isEmpty
                ? throw const FormatException('Give the goal a title.')
                : '$value'.trim(),
            'description' => '${value ?? ''}'.trim(),
            'category' => goalCategories.contains(value) ? value : 'Other',
            'deadline' => value ?? '',
            'steps' => [
                for (final step in value as List? ?? const [])
                  if ('${(step as Map)['text'] ?? ''}'.trim() case final text when text.isNotEmpty)
                    {'id': _or(step['id'], newId()), 'text': text, 'done': step['done'] == true}
              ],
            'target' || 'current' => toDouble(value),
            _ => throw ArgumentError.value(key, 'data', 'Not a goal field'),
          }
      };

  // ── steps ────────────────────────────────────────────────────────────

  /// Stores what [change] makes of the goal's steps; null changes nothing.
  Future<bool> _editSteps(String id, List<Json>? Function(List<Json> steps) change) async {
    final goal = get(id);
    final steps = goal == null ? null : change(stepsOf(goal));
    if (steps == null) return false;
    await db.goals.save(goal!..['steps'] = steps);
    return true;
  }

  Future<bool> addStep(String id, String text) => _editSteps(
      id, (steps) => text.trim().isEmpty ? null : [...steps, {'id': newId(), 'text': text.trim(), 'done': false}]);

  Future<bool> setStep(String id, String stepId, {bool? done, String? text}) => _editSteps(id, (steps) {
        final step = steps.where((s) => s['id'] == stepId).firstOrNull;
        if (step == null || text?.trim() == '') return null;
        if (done != null) step['done'] = done;
        if (text != null) step['text'] = text.trim();
        return steps;
      });

  Future<bool> removeStep(String id, String stepId) => _editSteps(id, (steps) {
        final kept = steps.where((s) => s['id'] != stepId).toList();
        return kept.length == steps.length ? null : kept;
      });

  /// Puts a removed step back.
  Future<bool> insertStep(String id, int index, Json step) => _editSteps(id,
      (steps) => steps.any((s) => s['id'] == step['id']) ? null : (steps..insert(index.clamp(0, steps.length), step)));

  /// Moves a step up (negative [delta]) or down.
  Future<bool> moveStep(String id, String stepId, int delta) => _editSteps(id, (steps) {
        final from = steps.indexWhere((s) => s['id'] == stepId);
        if (from < 0) return null;
        final to = (from + delta).clamp(0, steps.length - 1);
        return to == from ? null : (steps..insert(to, steps.removeAt(from)));
      });

  /// Moves the goal to Recently deleted.
  Future<void> delete(String id) => db.goals.delete(id);

  Future<void> undoDelete(String id) async {
    final item = db.trash.all().where((t) => t['type'] == 'goal' && (t['payload'] as Map)['id'] == id).firstOrNull;
    if (item != null) await db.trash.restore('${item['id']}');
  }
}
