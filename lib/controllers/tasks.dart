import 'dart:math';

import 'package:intl/intl.dart';

import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';
import 'natural_dates.dart';

const ruleHorizon = {'daily': 60, 'weekly': 26, 'monthly': 12, 'yearly': 3};
const _frequencyLabel = {'daily': 'Daily', 'weekly': 'Weekly', 'monthly': 'Monthly', 'yearly': 'Yearly'};
const _legacyRule = {'Daily': ('daily', 30), 'Weekly': ('weekly', 12), 'Monthly': ('monthly', 6)};

const weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const weekdayLong = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

const periods = {
  'today': 'Today',
  'week': 'This week',
  'month': 'This month',
  'last_month': 'Last month',
  'quarter': 'Last 3 months',
  'year': 'This year',
  'all': 'All time',
  'custom': 'Custom',
};

int? _asInt(Object? value) => value is num ? value.toInt() : int.tryParse('$value'.trim());

Json? normalizeRepeat(Object? rule) {
  if (rule is! Map || !ruleHorizon.containsKey(rule['freq'])) return null;
  final weekdays = {for (final w in rule['weekdays'] as List? ?? const []) ?_asInt(w)}.where((w) => w >= 0 && w <= 6);
  final monthDay = _asInt(rule['month_day']), count = _asInt(rule['count']);
  final until = rule['until'];
  return repeatRule(
    rule['freq'] as String,
    interval: _asInt(rule['interval']) ?? 1,
    weekdays: weekdays.toList()..sort(),
    monthDay: rule['month_day'] == 'last'
        ? 'last'
        : (monthDay != null && monthDay >= 1 && monthDay <= 31 ? monthDay : null),
    until: until is String && DateTime.tryParse(until) != null ? until : null,
    count: count != null && count >= 1 ? count : null,
  );
}

List<String> generateOccurrences(String start, Json rule, {int? horizon}) {
  final r = normalizeRepeat(rule);
  if (r == null) return const [];
  final first = parseDate(start), freq = r['freq'] as String;
  final n = min(r['interval'] as int, 10000);
  final ahead = (horizon ?? ruleHorizon[freq]!) * n;
  final weekdays = (r['weekdays'] as List).cast<int>();
  var end = switch (freq) {
    'daily' => addDays(first, ahead),
    'weekly' => addDays(first, 7 * ahead),
    'monthly' => addMonths(first, ahead),
    _ => addMonths(first, 12 * ahead),
  };
  for (final limit in [DateTime(9999, 12, 31), if (r['until'] != null) parseDate(r['until'] as String)]) {
    if (limit.isBefore(end)) end = limit;
  }

  Iterable<DateTime> candidates() sync* {
    for (var k = 0; ; k++) {
      switch (freq) {
        case 'daily':
          final d = addDays(first, k * n);
          if (d.isAfter(end)) return;
          if (weekdays.isEmpty || weekdays.contains(d.weekday - 1)) yield d;
        case 'weekly':
          final monday = addDays(first, 1 - first.weekday + 7 * k * n);
          if (monday.isAfter(end)) return;
          for (final w in weekdays.isEmpty ? [first.weekday - 1] : weekdays) {
            yield addDays(monday, w);
          }
        case 'monthly':
          final month = DateTime(first.year, first.month + k * n);
          if (month.isAfter(end)) return;
          final last = daysInMonth(month.year, month.month), day = r['month_day'];
          yield DateTime(month.year, month.month, day == 'last' ? last : min(day as int? ?? first.day, last));
        default:
          final d = addMonths(first, 12 * k * n);
          if (d.isAfter(end)) return;
          yield d;
      }
    }
  }

  var dates = candidates().where((d) => d.isAfter(first) && !d.isAfter(end));
  if (r['count'] case final int count) dates = dates.take(count - 1);
  return [for (final d in dates) dateKey(d)];
}

Json? taskRule(Json task) => normalizeRepeat(task['repeat']);

bool isRecurring(Json task) => taskRule(task) != null || _legacyRule.containsKey(task['repeat_type']);
bool inSeries(Json task) => task['series_id'] != null && task['series_generated'] == true;

String ordinal(int n) {
  final suffix = n % 100 >= 10 && n % 100 <= 20 ? 'th' : const {1: 'st', 2: 'nd', 3: 'rd'}[n % 10] ?? 'th';
  return '$n$suffix';
}

String describeRepeat(Object? rule, [String? start]) {
  if (rule is String) {
    return const {
          'Daily': 'Every day',
          'Weekly': 'Every week',
          'Monthly': 'Every month',
          'Yearly': 'Every year',
        }[rule] ??
        '';
  }
  final r = normalizeRepeat(rule);
  if (r == null) return '';
  final first = start == null ? null : DateTime.tryParse(start);
  final n = r['interval'] as int, freq = r['freq'] as String;
  final unit = const {'daily': 'day', 'weekly': 'week', 'monthly': 'month', 'yearly': 'year'}[freq]!;
  final every = n == 1 ? 'Every $unit' : 'Every $n ${unit}s';
  var days = (r['weekdays'] as List).cast<int>();
  if (freq == 'weekly' && days.isEmpty && first != null) days = [first.weekday - 1];
  final byDay = freq == 'weekly' || freq == 'daily', key = n == 1 ? days.join() : '';
  final monthDay = r['month_day'] ?? first?.day;

  var text = switch (freq) {
    _ when byDay && key == '01234' => 'Every weekday',
    _ when byDay && key == '56' => 'Every weekend',
    'weekly' when key == '0123456' => 'Every day',
    _ when byDay && days.isNotEmpty => '$every on ${days.map((d) => weekdayShort[d]).join(', ')}',
    'monthly' when monthDay == 'last' => '$every on the last day',
    'monthly' when monthDay is int => '$every on the ${ordinal(monthDay)}',
    'yearly' when first != null => '$every on ${DateFormat('d MMM').format(first)}',
    _ => every,
  };
  if (r['until'] case final String key) {
    final until = parseDate(key), sameYear = until.year == (first ?? DateTime.now()).year;
    text += ' until ${DateFormat(sameYear ? 'd MMM' : 'd MMM yyyy').format(until)}';
  }
  if (r['count'] case final count?) text += ', $count times';
  return text;
}

String describeTaskRepeat(Json task, [String? date]) =>
    describeRepeat(taskRule(task) ?? '${task['repeat_type'] ?? ''}', date);

Json newTask(String text, {Json? repeat, String? time}) {
  final rule = normalizeRepeat(repeat);
  return {
    'id': newId(),
    'text': text.trim(),
    'completed': false,
    'series_id': rule == null ? null : newId(),
    'repeat_type': rule == null ? null : _frequencyLabel[rule['freq']],
    'notif_enabled': time != null,
    'notif_time': time ?? '09:00',
    'urls': <String>[],
    'subtasks': <Json>[],
    'repeat': ?rule,
  };
}

Json newSubtask(String text) => {'id': newId(), 'text': text, 'completed': false, 'urls': <String>[]};

List<Json> subtasksOf(Json task) => [for (final s in task['subtasks'] as List? ?? const []) Json.from(s as Map)];
List<String> linksOf(Json task) => [for (final u in task['urls'] as List? ?? const []) '$u'];

Json _freshCopy(Json task) => {
  ...task,
  'completed': false,
  'subtasks': [
    for (final s in subtasksOf(task)) {...s, 'completed': false},
  ],
};

enum DayState { none, completed, pending, missed }

class DayStatus {
  DayStatus(this.state, List<Json> items)
    : tasks = items.length,
      tasksDone = items.where(_isDone).length,
      subtasks = items.expand(subtasksOf).length,
      subtasksDone = items.expand(subtasksOf).where(_isDone).length;

  static bool _isDone(Json item) => item['completed'] == true;
  static final empty = DayStatus(DayState.none, const []);

  final DayState state;
  final int tasks, tasksDone, subtasks, subtasksDone;

  int get total => tasks + subtasks;
  int get done => tasksDone + subtasksDone;
  double get share => total == 0 ? 0 : done / total;
}

typedef Statuses = Map<String, DayStatus>;

class Summary {
  Summary(Iterable<MapEntry<String, DayStatus>> entries) {
    for (final MapEntry(key: date, value: day) in entries) {
      days++;
      tasks += day.tasks;
      tasksDone += day.tasksDone;
      subtasks += day.subtasks;
      subtasksDone += day.subtasksDone;
      if (day.state == DayState.completed) daysDone++;
      if (day.state == DayState.missed) daysMissed++;
      byWeekday[parseDate(date).weekday - 1] += day.tasksDone;
    }
  }

  int days = 0, tasks = 0, tasksDone = 0, subtasks = 0, subtasksDone = 0, daysDone = 0, daysMissed = 0;
  final byWeekday = List.filled(7, 0);

  int get total => tasks + subtasks;
  int get done => tasksDone + subtasksDone;
  int get daysOpen => days - daysDone - daysMissed;
  double get rate => tasks == 0 ? 0 : tasksDone / tasks;
  double get subtaskRate => subtasks == 0 ? 0 : subtasksDone / subtasks;
}

String percent(double share) {
  final value = share * 100, floor = value.floor();
  return '${value - floor == .5 && floor.isEven ? floor : value.round()}%';
}

(String?, String?) periodRange(String period, {(String, String)? custom}) {
  final t = dateOnly(DateTime.now());
  (String, String) range(DateTime from, DateTime to) => (dateKey(from), dateKey(to));
  return switch (period) {
    'today' => range(t, t),
    'week' => range(addDays(t, 1 - t.weekday), t),
    'month' => range(DateTime(t.year, t.month), t),
    'last_month' => range(DateTime(t.year, t.month - 1), DateTime(t.year, t.month, 0)),
    'quarter' => range(addDays(t, -90), t),
    'year' => range(DateTime(t.year), t),
    'custom' when custom != null => custom.$1.compareTo(custom.$2) <= 0 ? custom : (custom.$2, custom.$1),
    _ => (null, null),
  };
}

int computeStreak(DayStatus? Function(String date) statusOn) {
  final start = dateOnly(DateTime.now());
  var streak = 0;
  for (var i = 0; i < 730; i++) {
    switch (statusOn(dateKey(addDays(start, -i)))?.state ?? DayState.none) {
      case DayState.completed:
        streak++;
      case DayState.none:
        break;
      case DayState.pending when i == 0:
        break;
      default:
        return streak;
    }
  }
  return streak;
}

typedef ActivityPoint = ({String label, int total, int done});
typedef Undo = Future<void> Function();

class TaskController {
  TaskController(this.db);
  final AppDatabase db;

  List<Json> day(String date) => db.tasks.day(date);

  static DayStatus statusOf(String date, List<Json> tasks) => DayStatus(
    tasks.isEmpty
        ? DayState.none
        : tasks.every((t) => t['completed'] == true)
        ? DayState.completed
        : date.compareTo(today()) < 0
        ? DayState.missed
        : DayState.pending,
    tasks,
  );

  Statuses statuses() => {
    for (final doc in db.tasks.each()) '${doc['date']}': statusOf('${doc['date']}', tasksOf(doc)),
  };

  Statuses statusesBetween(DateTime first, DateTime last) => {
    for (var day = first; !day.isAfter(last); day = addDays(day, 1)) dateKey(day): ?statusOn(dateKey(day)),
  };

  DayStatus? statusOn(String date) => switch (db.tasks.get(date)) {
    final doc? => statusOf(date, tasksOf(doc)),
    null => null,
  };

  Future<bool> _change(
    String date,
    String id,
    void Function(Json task) change, {
    Map<String, List<Json>> alsoSave = const {},
  }) async {
    final tasks = day(date);
    final task = tasks.where((t) => t['id'] == id).firstOrNull;
    if (task == null) return false;
    change(task);
    await db.tasks.saveDays({...alsoSave, date: tasks});
    return true;
  }

  Future<bool> toggle(String date, String id, bool done) => _change(date, id, (task) {
    task['completed'] = done;
    if (done) {
      task['subtasks'] = [
        for (final s in subtasksOf(task)) {...s, 'completed': true},
      ];
    }
  });

  Future<bool> toggleSubtask(String date, String id, String subtaskId, bool done) => _change(
    date,
    id,
    (task) => task['subtasks'] = [
      for (final s in subtasksOf(task)) s['id'] == subtaskId ? {...s, 'completed': done} : s,
    ],
  );

  Future<bool> update(
    String date,
    String id, {
    String? text,
    bool following = false,
    bool? reminder,
    String? time,
    List<String>? links,
    ({List<Json> before, List<Json> after})? subtasks,
  }) {
    final seriesId = day(date).where((t) => t['id'] == id).firstOrNull?['series_id'];
    final later = <String, List<Json>>{};
    if (text != null && following && seriesId != null) {
      for (final doc in db.tasks.from(date)) {
        final tasks = tasksOf(doc);
        if (doc['date'] == date || !tasks.any((t) => t['series_id'] == seriesId)) continue;
        later['${doc['date']}'] = [
          for (final t in tasks) t['series_id'] == seriesId ? {...t, 'text': text} : t,
        ];
      }
    }
    return _change(date, id, alsoSave: later, (task) {
      if (text != null) task['text'] = text;
      if (reminder != null) task['notif_enabled'] = reminder;
      if (time != null) task['notif_time'] = time;
      if (links != null) task['urls'] = links;
      if (subtasks != null) task['subtasks'] = _mergeSubtasks(subtasks.before, subtasks.after, subtasksOf(task));
    });
  }

  static List<Json> _mergeSubtasks(List<Json> before, List<Json> after, List<Json> now) {
    Json? find(List<Json> list, Object? id) => list.where((s) => s['id'] == id).firstOrNull;
    return [
      for (final s in after)
        if ('${s['text']}'.trim().isNotEmpty)
          if (find(before, s['id']) case final old?) ...[
            if (find(now, s['id']) case final current?)
              s['text'] == old['text'] ? current : {...current, 'text': s['text']},
          ] else
            s,
      for (final s in now)
        if (find(before, s['id']) == null) s,
    ];
  }

  Future<Json?> add(String date, String text, {Json? repeat, String? time}) async {
    if (text.trim().isEmpty) return null;
    final task = newTask(text, repeat: repeat, time: time);
    final tasks = [...day(date), task];
    await db.tasks.saveDays({..._occurrences(date, tasks), date: tasks});
    return task;
  }

  Map<String, List<Json>> _occurrences(String date, List<Json> tasks) {
    final days = <String, List<Json>>{};
    for (final task in tasks) {
      if (!isRecurring(task) || task['series_generated'] == true) continue;
      task['series_id'] ??= newId();
      task['series_generated'] = true;
      final rule = taskRule(task);
      if (rule != null) task['repeat'] = rule;
      final (freq, horizon) = rule == null ? _legacyRule[task['repeat_type']]! : ('', null);
      for (final d in generateOccurrences(date, rule ?? repeatRule(freq), horizon: horizon)) {
        (days[d] ??= day(d)).add({..._freshCopy(task), 'id': newId()});
      }
    }
    return days;
  }

  Future<Undo?> delete(String date, String id, {bool following = false}) async {
    final task = day(date).where((t) => t['id'] == id).firstOrNull;
    if (task == null) return null;
    final seriesId = following ? task['series_id'] : null;
    bool goes(Json t) => seriesId == null ? t['id'] == id : t['series_id'] == seriesId;
    final before = <String, List<Json>>{
      if (seriesId == null)
        date: day(date)
      else
        for (final doc in db.tasks.from(date))
          if (tasksOf(doc).any(goes)) '${doc['date']}': tasksOf(doc),
    };
    await Future.wait([
      db.trash.add('task', {'date': date, 'task': task}, '${task['text'] ?? ''}'.isEmpty ? 'Task' : '${task['text']}'),
      db.tasks.saveDays(before.map((d, tasks) => MapEntry(d, tasks.where((t) => !goes(t)).toList()))),
    ]);
    return () async {
      await _putBack(before, goes);
      for (final item in db.trash.all()) {
        final payload = item['payload'];
        if (item['type'] == 'task' && payload['date'] == date && payload['task']['id'] == id) {
          await db.trash.remove('${item['id']}');
        }
      }
    };
  }

  Future<void> _putBack(
    Map<String, List<Json>> before,
    bool Function(Json) went, {
    Map<String, List<Json>> alsoSave = const {},
  }) {
    final days = <String, List<Json>>{};
    before.forEach((date, old) {
      final tasks = day(date);
      for (final (i, task) in old.indexed) {
        if (went(task) && !tasks.any((t) => t['id'] == task['id'])) tasks.insert(min(i, tasks.length), task);
      }
      days[date] = tasks;
    });
    return db.tasks.saveDays({...alsoSave, ...days});
  }

  List<Json> leftFromDayBefore(String date) {
    final series = {for (final t in day(date)) ?t['series_id']};
    return [
      for (final t in day(dateKey(addDays(parseDate(date), -1))))
        if (t['completed'] != true && !series.contains(t['series_id'])) t,
    ];
  }

  Future<Undo> move(String from, Set<String> ids, String to) async {
    final before = day(from);
    bool goes(Json t) => ids.contains(t['id']);
    await db.tasks.saveDays({
      from: [...before.where((t) => !goes(t))],
      to: [...day(to).where((t) => !goes(t)), ...before.where(goes).map(_withoutSeries)],
    });
    return () => _putBack(
      {from: before},
      goes,
      alsoSave: {
        to: [...day(to).where((t) => !goes(t))],
      },
    );
  }

  static Json _withoutSeries(Json task) =>
      {...task}
        ..removeWhere((key, _) => const {'series_id', 'repeat_type', 'series_generated', 'repeat'}.contains(key));

  bool isCopied(String date) => db.tasks.isReplicated(date);

  Future<int> copyToTomorrow(String date) async {
    final tasks = day(date);
    if (tasks.isEmpty || isCopied(date)) return 0;
    final next = dateKey(addDays(parseDate(date), 1));
    final copies = [
      for (final t in tasks) {..._withoutSeries(_freshCopy(t)), 'id': newId()},
    ];
    await Future.wait([
      db.tasks.saveDay(next, [...day(next), ...copies]),
      db.tasks.markReplicated(date),
    ]);
    return copies.length;
  }

  Summary summary(String? start, String? end, Statuses statuses) => Summary(
    statuses.entries.where(
      (e) =>
          e.value.tasks > 0 &&
          (start == null || e.key.compareTo(start) >= 0) &&
          (end == null || e.key.compareTo(end) <= 0),
    ),
  );

  Summary monthSummary(DateTime month, Statuses statuses) =>
      Summary(statuses.entries.where((e) => e.value.tasks > 0 && e.key.startsWith('${monthKey(month)}-')));

  List<ActivityPoint> activity(String? start, String? end, Statuses statuses) {
    final last = end == null ? dateOnly(DateTime.now()) : parseDate(end);
    final planned = [
      for (final e in statuses.entries)
        if (e.value.tasks > 0) e.key,
    ]..sort();
    final first = start != null ? parseDate(start) : (planned.isEmpty ? last : parseDate(planned.first));
    final span =
        DateTime.utc(
          last.year,
          last.month,
          last.day,
        ).difference(DateTime.utc(first.year, first.month, first.day)).inDays +
        1;

    ActivityPoint point(String label, DateTime to, int days) {
      final range = [for (var i = 0; i < days; i++) statuses[dateKey(addDays(to, -i))] ?? DayStatus.empty];
      return (
        label: label,
        total: range.fold(0, (sum, d) => sum + d.tasks),
        done: range.fold(0, (sum, d) => sum + d.tasksDone),
      );
    }

    if (span <= 31) {
      final n = max(7, span);
      return [
        for (var i = n - 1; i >= 0; i--)
          if (addDays(last, -i) case final d) point(n == 7 ? DateFormat('EEE').format(d) : '${d.day}', d, 1),
      ];
    }
    return [
      for (var i = min(26, (span + 6) ~/ 7) - 1; i >= 0; i--)
        if (addDays(last, -7 * i) case final d) point(DateFormat('d MMM').format(d), d, 7),
    ];
  }
}
