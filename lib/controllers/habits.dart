import 'dart:math';
import 'dart:typed_data';

import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import 'cache.dart';
import 'reminders.dart';
import 'stakes.dart';

const habitUnits = {'Days': 1, 'Weeks': 7, 'Months': 30};
const timesOfDay = ['morning', 'afternoon', 'evening', ''];
const lapseAfter = 3;
const plantIds = ['oak', 'sunflower', 'mango', 'cactus', 'bonsai'];
const maxSkips = 4;
const milestones = [7, 21, 50, 100, 200, 365];
const stakesFrom = 3;
const _lateStreak = 7, _lateHour = 20, _recentDays = 40;
DateTime _utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);
const _day = Duration(days: 1);

int? _dayNumber(Object? value) {
  final text = '$value';
  if (text.length < 10 || text.codeUnitAt(4) != 45 || text.codeUnitAt(7) != 45) return null;
  int number(int from, int to) {
    var number = 0;
    for (var i = from; i < to; i++) {
      final digit = text.codeUnitAt(i) ^ 48;
      if (digit > 9) return -1;
      number = number * 10 + digit;
    }
    return number;
  }

  final year = number(0, 4), month = number(5, 7), date = number(8, 10);
  if (year < 0 || month < 1 || month > 12 || date < 1) return null;
  final leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
  if (date > (month == 2 ? (leap ? 29 : 28) : const [31, 0, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1])) {
    return null;
  }
  final y = month <= 2 ? year - 1 : year, era = y ~/ 400 - (y < 0 ? 1 : 0), inEra = y - era * 400;
  final inYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) ~/ 5 + date - 1;
  return era * 146097 + inEra * 365 + inEra ~/ 4 - inEra ~/ 100 + inYear - 719468;
}

int _numberOf(DateTime day) => day.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
DateTime _dayOf(int number) => DateTime.fromMillisecondsSinceEpoch(number * Duration.millisecondsPerDay, isUtc: true);

DateTime? parseDay(Object? value) => switch (_dayNumber(value)) {
  final number? => _dayOf(number),
  null => null,
};

Set<DateTime> _dates(Object? values) => {for (final raw in values as List? ?? const []) ?parseDay(raw)};
Set<DateTime> checkinDates(Json habit) => _dates(habit['checkins']);

Set<DateTime> skipDates(Json habit) => switch (_dates(habit['skips'])) {
  final skips when skips.isEmpty => skips,
  final skips => skips.difference(checkinDates(habit)),
};

int targetDays(Json habit) {
  final raw = habit.containsKey('duration') ? habit['duration'] ?? 0 : 30;
  final duration = raw is num ? raw.toInt() : int.tryParse('$raw'.trim()) ?? 30;
  return max(1, duration * (habitUnits[habit['unit'] ?? 'Days'] ?? 1));
}

typedef DayTest = bool Function(DateTime day);

List<int> _weekdaysOf(Json habit) {
  final days = cleanDays(habit['days']);
  return days.isEmpty ? const [0, 1, 2, 3, 4, 5, 6] : days;
}

DayTest plannedDays(Json habit) {
  final since = habit['days_from'] as Map? ?? const {};
  final first = {for (final d in _weekdaysOf(habit)) d: parseDay(since['$d'])};
  return (day) => first.containsKey(day.weekday - 1) && !(first[day.weekday - 1]?.isAfter(day) ?? false);
}

String daysText(Json habit) {
  final days = _weekdaysOf(habit);
  return switch (days.join()) {
    '0123456' => 'Every day',
    '01234' => 'Weekdays',
    '56' => 'Weekends',
    _ => days.map((d) => weekdays[d]).join(', '),
  };
}

String countDays(int n) => '$n day${n == 1 ? '' : 's'}';

String streakText(Json habit, int streak) =>
    '${_weekdaysOf(habit).length == 7 ? countDays(streak) : '$streak'} in a row';

int skipLimit(Json habit) => min(maxSkips, _weekdaysOf(habit).length);

(String, String) reminderText(Json habit) {
  String or(Object? value, String fallback) => '${value ?? ''}'.isEmpty ? fallback : '$value';
  return (or(habit['name'], 'Habit'), or(habit['goal'], 'Not checked in yet today.'));
}

bool isRoutine(Json habit) => habit['routine'] == true;

const routineNames = {
  'morning': 'Morning routine',
  'afternoon': 'Afternoon routine',
  'evening': 'Evening routine',
  '': 'Routine',
};

String partOfDay(DateTime now) => now.hour < 12
    ? 'morning'
    : now.hour < 17
    ? 'afternoon'
    : 'evening';

typedef RoutineGroup = ({String part, String title, List<Json> items, int done});

enum HabitStatus { doneToday, skipped, lapsed, missed, off, fresh, onTrack }

class HabitStats {
  const HabitStats._({
    required this.currentStreak,
    required this.bestStreak,
    required this.total,
    required this.targetDays,
    required this.progress,
    required this.completionRate,
    required this.rate30,
    required this.plannedToday,
    required this.skipsLeft,
    required this.dayNumber,
    required this.status,
    required this.statusLabel,
    required this.note,
  });

  final int currentStreak, bestStreak, total, targetDays;

  final bool plannedToday;
  final int skipsLeft;
  final int dayNumber;
  final double progress, completionRate, rate30;
  final HabitStatus status;
  final String statusLabel;
  final String note;

  bool get checkedToday => status == HabitStatus.doneToday;
  bool get skippedToday => status == HabitStatus.skipped;
  bool get openToday => plannedToday && !checkedToday && !skippedToday;
}

class _History {
  _History(Json habit, this.today) {
    final dates = [for (final raw in habit['checkins'] as List? ?? const []) ?_dayNumber(raw)];
    start = _dayNumber(habit['start_date']) ?? today;
    for (final day in dates) {
      if (day <= today) start = min(start, day);
    }
    _from = min(start, today - 1);
    _done = Uint8List(today - _from + 1);
    _needed = Uint8List(today - _from + 1);
    for (final day in dates) {
      if (day > today || _done[day - _from] == 1) continue;
      _done[day - _from] = 1;
      total++;
    }
    final since = habit['days_from'] as Map? ?? const {};
    final first = {for (final d in _weekdaysOf(habit)) d: _dayNumber(since['$d']) ?? _from};
    final plannedFrom = [for (var weekday = 0; weekday < 7; weekday++) first[weekday] ?? today + 1];
    for (var day = _from; day <= today; day++) {
      if (day >= plannedFrom[(day + 3) % 7]) _needed[day - _from] = 1;
    }
    plannedToday = needed(today);
    final skips = {for (final raw in habit['skips'] as List? ?? const []) ?_dayNumber(raw)}..removeAll(dates);
    final month = _dayOf(today);
    for (final day in skips) {
      if (day >= _from && day <= today) _needed[day - _from] = 0;
      final date = _dayOf(day);
      if (date.year == month.year && date.month == month.month) skipsThisMonth++;
    }
    skippedToday = skips.contains(today);
  }

  final int today;
  late int start;
  late final int _from;
  late final Uint8List _done, _needed;
  late final bool plannedToday, skippedToday;
  var total = 0, skipsThisMonth = 0;

  bool done(int day) => _done[day - _from] == 1;
  bool needed(int day) => _needed[day - _from] == 1;

  int currentStreak() {
    var count = 0;
    for (var day = today; day >= _from; day--) {
      if (done(day)) {
        count++;
      } else if (day != today && needed(day)) {
        break;
      }
    }
    return count;
  }

  int bestStreak() {
    var best = 0, run = 0;
    for (var day = _from; day <= today; day++) {
      if (done(day)) {
        best = max(best, ++run);
      } else if (needed(day)) {
        run = 0;
      }
    }
    return best;
  }

  int missed() {
    var count = 0;
    for (var day = today - 1; day >= start && !done(day); day--) {
      if (needed(day)) count++;
    }
    return count;
  }

  (int, int) share(int first, int last) {
    var did = 0, of = 0;
    for (var day = max(first, start); day <= last; day++) {
      if (done(day)) did++;
      if (done(day) || needed(day)) of++;
    }
    return (did, of);
  }
}

HabitStats habitStats(Json habit, DateTime day) {
  final today = _numberOf(_utc(day)), days = _History(habit, today), yesterday = today - 1;
  final unit = _weekdaysOf(habit).length == 7 ? 'days' : 'planned days', needed = days.needed, total = days.total;
  double rate(int first) {
    final (done, of) = days.share(first, today);
    return done / max(1, of);
  }

  final missed = days.missed(), best = days.bestStreak();
  final (status, label) = switch (missed) {
    _ when days.done(today) => (HabitStatus.doneToday, 'Checked in today'),
    _ when days.skippedToday => (HabitStatus.skipped, 'Skipped today'),
    > 1 => (missed < lapseAfter ? HabitStatus.missed : HabitStatus.lapsed, 'Missed the last $missed $unit'),
    1 => (HabitStatus.missed, needed(yesterday) ? 'Missed yesterday' : 'Missed the last planned day'),
    _ when !days.plannedToday => (HabitStatus.off, 'Not planned today'),
    _ when total == 0 => (HabitStatus.fresh, 'Not started yet'),
    _ => (HabitStatus.onTrack, 'Not checked in today'),
  };

  var note = '';
  if (missed > 0 && needed(today) && !days.done(today)) {
    final (done, of) = days.share(today - _recentDays, yesterday);
    final recent = '$done of the last $of $unit.';
    note = total == 0
        ? 'No check-ins yet. Today can be the first.'
        : missed >= lapseAfter
        ? 'Nothing is lost: $total done so far, best streak ${countDays(best)}. Check in to start again.'
        : of < 3
        ? 'Today is open again.'
        : done < 3 || done * 2 < of
        ? '$recent Today is open again.'
        : '$recent ${missed == 1 ? 'One miss doesn\'t' : 'Two misses don\'t'} undo that.';
  }

  final target = targetDays(habit);
  return HabitStats._(
    currentStreak: days.currentStreak(),
    bestStreak: best,
    total: total,
    targetDays: target,
    progress: min(1, total / target),
    completionRate: rate(days.start),
    rate30: rate(today - 29),
    plannedToday: days.plannedToday,
    skipsLeft: max(0, skipLimit(habit) - days.skipsThisMonth),
    dayNumber: max(1, today - days.start + 1),
    status: status,
    statusLabel: label,
    note: note,
  );
}

enum DayMark { done, missed, rest }

List<DayMark> habitMarks(Json habit, DateTime day) {
  final today = _numberOf(_utc(day)), days = _History(habit, today);
  return [
    for (var d = days.start; d <= today; d++)
      days.done(d)
          ? DayMark.done
          : d < today && days.needed(d)
          ? DayMark.missed
          : DayMark.rest,
  ];
}

Stakes? undoStakes(Json habit, DateTime day, DateTime today) {
  (day, today) = (_utc(day), _utc(today));
  if (justNow((habit['marked_at'] as Map?)?[dateKey(day)])) return null;
  final before = habitStats(habit, today);
  final after = habitStats({
    ...habit,
    'checkins': [
      for (final d in checkinDates(habit))
        if (d != day) dateKey(d),
    ],
  }, today);
  final streak = before.currentStreak, left = after.currentStreak;
  if (streak >= stakesFrom && left < streak) {
    return day == today && after.openToday
        ? Stakes(
            streak,
            0,
            streak,
            'Your streak is ${countDays(streak)}. Without today\'s check-in it ends at midnight.',
          )
        : Stakes(streak, left, streak, 'Your streak goes from ${countDays(streak)} to ${countDays(left)}.');
  }
  final best = before.bestStreak, rest = after.bestStreak;
  return best >= stakesFrom && rest < best
      ? Stakes(best, rest, best, 'Your best streak goes from ${countDays(best)} to ${countDays(rest)}.')
      : null;
}

Stakes skipStakes(Json habit, DateTime today) {
  final stats = habitStats(habit, today), limit = skipLimit(habit), streak = stats.currentStreak;
  return Stakes(
    streak,
    streak,
    max(1, streak),
    [
      streak > 0
          ? 'Your streak stays at ${countDays(streak)}, but today won\'t count as done.'
          : 'Today won\'t count as missed, and not as done either.',
      'Skips are for days you are ill, travelling or need rest.',
      stats.skipsLeft > 0
          ? 'This is skip ${limit - stats.skipsLeft + 1} of $limit this month.'
          : 'All $limit for this month are used.',
    ].join(' '),
  );
}

Stakes? deleteStakes(Json habit, DateTime today) {
  final stats = habitStats(habit, today), streak = stats.currentStreak, total = stats.total;
  if (total < stakesFrom) return null;
  return streak >= stakesFrom
      ? Stakes(streak, 0, streak, '$total check-ins and a streak of ${countDays(streak)} go with it.')
      : Stakes(total, 0, total, '$total check-ins go with it.');
}

typedef HabitsSummary = ({int leftToday, int bestStreak, String bestName, double rate30});
typedef HabitsBoard = ({List<(String, List<Json>)> left, List<Json> done, List<Json> other});

class HabitsController {
  HabitsController(this.db, {this.now = DateTime.now});
  final AppDatabase db;
  final DateTime Function() now;

  DateTime get today => _utc(now());

  List<Json> habits() {
    String key(Json h) => '${h['start_date'] ?? ''} ${h['created_at'] ?? ''}';
    return db.cached('habits', () => db.habits.views()..sort((a, b) => key(a).compareTo(key(b))));
  }

  Json? get(String id) => db.habits.get(id);

  static final _known = Expando<Map<String, (Json, DateTime, HabitStats)>>();

  HabitStats stats(Json habit) {
    final id = '${habit['id']}', known = _known[db] ??= {};
    final stats = switch (known[id]) {
      (final before, final day, final stats)
          when day == today && (identical(before, habit) || sameJson(before, habit)) =>
        stats,
      _ => habitStats(habit, today),
    };
    known[id] = (habit, today, stats);
    return stats;
  }

  List<DateTime> recentDays([int count = 7]) => [
    for (var i = count - 1; i >= 0; i--) today.subtract(Duration(days: i)),
  ];

  DateTime nextDay(Json habit) {
    final planned = plannedDays(habit);
    var day = today.add(_day);
    while (!planned(day)) {
      day = day.add(_day);
    }
    return day;
  }

  HabitsBoard board({Set<String> keep = const {}}) {
    final left = {for (final part in timesOfDay) part: <Json>[]}, done = <Json>[], other = <Json>[];
    for (final habit in habits()) {
      if (isRoutine(habit)) continue;
      final s = stats(habit);
      final list = s.openToday || keep.contains(habit['id'])
          ? left[habit['time_of_day']] ?? left['']!
          : s.checkedToday || s.skippedToday
          ? done
          : other;
      list.add(habit);
    }
    return (
      left: [
        for (final e in left.entries)
          if (e.value.isNotEmpty) (e.key, e.value),
      ],
      done: done,
      other: other,
    );
  }

  List<Json> routines() => [
    for (final habit in habits())
      if (isRoutine(habit)) habit,
  ];

  List<RoutineGroup> routineGroups() {
    final groups = {for (final part in timesOfDay) part: <Json>[]};
    for (final habit in routines()) {
      final s = stats(habit);
      if (s.plannedToday || s.checkedToday) (groups[habit['time_of_day']] ?? groups['']!).add(habit);
    }
    return [
      for (final MapEntry(key: part, value: items) in groups.entries)
        if (items.isNotEmpty)
          (
            part: part,
            title: routineNames[part]!,
            items: items,
            done: items.where((h) => stats(h).checkedToday).length,
          ),
    ];
  }

  bool endsTonight(HabitStats s) => s.openToday && s.currentStreak >= _lateStreak && now().hour >= _lateHour;

  Map<DateTime, int> activity({String? habitId}) {
    const weeks = 52;
    final first = today.subtract(Duration(days: today.weekday - 1 + 7 * (weeks - 1)));
    final counts = {for (var d = first; !d.isAfter(today); d = d.add(_day)) d: 0};
    final from = dateKey(first);
    for (final habit in habitId == null ? habits() : [?get(habitId)]) {
      for (final day in _dates([
        for (final date in habit['checkins'] as List? ?? const [])
          if ('$date'.compareTo(from) >= 0) date,
      ])) {
        if (counts.containsKey(day)) counts[day] = counts[day]! + 1;
      }
    }
    return counts;
  }

  HabitsSummary summary() {
    var left = 0, best = 0, name = '';
    var rates = 0.0;
    final all = habits();
    for (final habit in all) {
      final s = stats(habit);
      if (s.openToday) left++;
      rates += s.rate30;
      if (s.currentStreak > best) (best, name) = (s.currentStreak, '${habit['name'] ?? ''}');
    }
    return (leftToday: left, bestStreak: best, bestName: name, rate30: all.isEmpty ? 0 : rates / all.length);
  }

  static String _name(String name) =>
      name.trim().isEmpty ? throw const FormatException('Give the habit a name.') : name.trim();

  static String _unit(String unit) => habitUnits.containsKey(unit) ? unit : 'Days';

  static List<int> _days(Object? days) {
    final clean = cleanDays(days);
    return clean.length == 7 ? [] : clean;
  }

  static String _plant(String value) => plantIds.contains(value) ? value : '';

  static String _part(String value) => timesOfDay.contains(value) ? value : '';

  static String _time(String value) {
    final time = parseTime(value);
    return time == null ? '' : timeKey(time.$1, time.$2);
  }

  Future<Json> add(
    String name, {
    String goal = '',
    int duration = 30,
    String unit = 'Days',
    Iterable<int> days = const [],
    String timeOfDay = '',
    String reminderTime = '',
    bool routine = false,
    String plant = '',
  }) async => db.habits.save({
    'name': _name(name),
    'goal': goal.trim(),
    'duration': duration,
    'unit': _unit(unit),
    'days': _days(days),
    'time_of_day': _part(timeOfDay),
    'reminder_time': _time(reminderTime),
    'start_date': dateKey(today),
    'checkins': <String>[],
    'streak': 0,
    'created_at': nowIso(),
    if (routine) 'routine': true,
    if (_plant(plant).isNotEmpty) 'plant': _plant(plant),
  });

  Future<Json?> update(
    String id, {
    String? name,
    String? goal,
    int? duration,
    String? unit,
    Iterable<int>? days,
    String? timeOfDay,
    String? reminderTime,
    bool? routine,
    String? plant,
  }) async {
    final habit = get(id);
    if (habit == null) return null;
    if (name != null) habit['name'] = _name(name);
    if (goal != null) habit['goal'] = goal.trim();
    if (duration != null) habit['duration'] = duration;
    if (unit != null) habit['unit'] = _unit(unit);
    if (days != null && !sameJson(_days(days), _days(habit['days']))) {
      final before = _weekdaysOf(habit), since = habit['days_from'] as Map? ?? const {};
      habit['days'] = _days(days);
      habit['days_from'] = {
        for (final d in _weekdaysOf(habit))
          if (!before.contains(d)) '$d': dateKey(today) else if (since.containsKey('$d')) '$d': since['$d'],
      };
    }
    if (timeOfDay != null) habit['time_of_day'] = _part(timeOfDay);
    if (reminderTime != null) habit['reminder_time'] = _time(reminderTime);
    if (routine != null) habit['routine'] = routine;
    if (plant != null) habit['plant'] = _plant(plant);
    return _save(habit);
  }

  Future<bool?> toggleCheckin(String id, [DateTime? day]) async {
    final habit = get(id), date = day == null ? today : _utc(day);
    if (habit == null || date.isAfter(today)) return null;
    final checked = !checkinDates(habit).contains(date);
    if (checked) {
      final start = parseDay(habit['start_date']);
      if (start == null || date.isBefore(start)) habit['start_date'] = dateKey(date);
    }
    await _mark(habit, date, checked ? 'checkins' : '');
    return checked;
  }

  Future<bool> skipToday(String id) async {
    final habit = get(id), s = habit == null ? null : habitStats(habit, today);
    if (s == null || !s.openToday || s.skipsLeft == 0) return false;
    await _mark(habit!, today, 'skips');
    return true;
  }

  Future<void> undoSkip(String id) async {
    final habit = get(id);
    if (habit != null && habitStats(habit, today).skippedToday) await _mark(habit, today, '');
  }

  Future<void> delete(String id) => db.habits.delete(id);

  Future<void> undoDelete(String id) async {
    final item = db.trash.all().where((t) => t['type'] == 'habit' && (t['payload'] as Map)['id'] == id).firstOrNull;
    if (item != null) await db.trash.restore('${item['id']}');
  }

  Future<Json> _mark(Json habit, DateTime day, String field) {
    for (final (name, dates) in [('checkins', checkinDates(habit)), ('skips', skipDates(habit))]) {
      name == field ? dates.add(day) : dates.remove(day);
      if (dates.isNotEmpty || habit.containsKey(name)) habit[name] = [for (final d in dates) dateKey(d)]..sort();
    }
    habit['marked_at'] = {
      for (final MapEntry(:key, :value) in (habit['marked_at'] as Map? ?? const {}).entries)
        if (!expired(value)) '$key': value,
      dateKey(day): nowIso(),
    };
    return _save(habit);
  }

  Future<Json> _save(Json habit) => db.habits.save(habit..['streak'] = habitStats(habit, today).currentStreak);
}
