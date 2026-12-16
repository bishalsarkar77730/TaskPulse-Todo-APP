/// Habits: daily check-ins, streaks and completion statistics, ported from
/// soft/taskpulse/controllers/habits.py.
///
/// Records: `{id, name, goal, duration, unit: 'Days' | 'Weeks' | 'Months',
/// start_date, checkins: ['YYYY-MM-DD'], streak, created_at}`. `streak` is kept
/// for older programs; streaks here always come from the check-ins.
library;

import 'dart:math';

import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';

const habitUnits = {'Days': 1, 'Weeks': 7, 'Months': 30};

/// Missed days in a row after which a habit has lapsed.
const lapseAfter = 3;

/// Days are UTC midnights here, so that a day is always 24 hours long.
DateTime _utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);
const _day = Duration(days: 1);

DateTime? parseDay(Object? value) {
  final match = RegExp(r'^(\d{4})-(\d\d)-(\d\d)').firstMatch('$value');
  if (match == null) return null;
  final day = DateTime.utc(int.parse(match[1]!), int.parse(match[2]!), int.parse(match[3]!));
  return dateKey(day) == match[0] ? day : null; // not 31 February
}

Set<DateTime> checkinDates(Json habit) =>
    {for (final raw in habit['checkins'] as List? ?? const []) ?parseDay(raw)};

int targetDays(Json habit) {
  final raw = habit.containsKey('duration') ? habit['duration'] ?? 0 : 30;
  final duration = raw is num ? raw.toInt() : int.tryParse('$raw'.trim()) ?? 30;
  return max(1, duration * (habitUnits[habit['unit'] ?? 'Days'] ?? 1));
}

/// Checked days in a row ending today, or yesterday while today is still open.
int currentStreak(Set<DateTime> days, DateTime today) {
  var day = days.contains(today) ? today : today.subtract(_day), count = 0;
  for (; days.contains(day); day = day.subtract(_day)) {
    count++;
  }
  return count;
}

int bestStreak(Iterable<DateTime> days) {
  var best = 0, run = 0;
  DateTime? previous;
  for (final day in days.toSet().toList()..sort()) {
    run = previous != null && day.difference(previous) == _day ? run + 1 : 1;
    best = max(best, run);
    previous = day;
  }
  return best;
}

/// Days in a row without a check-in, back from yesterday and not before [start].
int missedStreak(Set<DateTime> days, DateTime start, DateTime today) {
  var count = 0;
  for (var day = today.subtract(_day); !day.isBefore(start) && !days.contains(day); day = day.subtract(_day)) {
    count++;
  }
  return count;
}

enum HabitStatus { doneToday, onTrack, missed, lapsed, fresh }

class HabitStats {
  const HabitStats._({
    required this.currentStreak,
    required this.bestStreak,
    required this.total,
    required this.targetDays,
    required this.progress,
    required this.completionRate,
    required this.rate30,
    required this.missed,
    required this.dayNumber,
    required this.status,
    required this.statusLabel,
  });

  final int currentStreak, bestStreak, total, targetDays, missed;

  /// 1 on the start date.
  final int dayNumber;

  /// From 0 to 1: of the target, of the days since the start, of the last 30 days.
  final double progress, completionRate, rate30;
  final HabitStatus status;
  final String statusLabel;

  bool get checkedToday => status == HabitStatus.doneToday;
  bool get lapsed => status == HabitStatus.lapsed;
}

HabitStats habitStats(Json habit, DateTime today) {
  today = _utc(today);
  final days = checkinDates(habit), past = days.where((d) => !d.isAfter(today)).toSet();
  final start = past.fold(parseDay(habit['start_date']) ?? today, (a, b) => b.isBefore(a) ? b : a);
  int daysSince(DateTime from) => max(1, today.difference(from).inDays + 1);
  final month = today.subtract(const Duration(days: 29));
  final window = start.isAfter(month) ? start : month;
  final missed = missedStreak(days, start, today);
  final (status, label) = switch (missed) {
    _ when days.contains(today) => (HabitStatus.doneToday, 'Checked in today'),
    >= lapseAfter => (HabitStatus.lapsed, 'Lapsed, missed $missed days in a row'),
    2 => (HabitStatus.missed, 'Missed the last 2 days'),
    1 => (HabitStatus.missed, 'Missed yesterday'),
    _ when past.isEmpty => (HabitStatus.fresh, 'Not started yet'),
    _ => (HabitStatus.onTrack, 'Not checked in today'),
  };
  final target = targetDays(habit), elapsed = daysSince(start);
  return HabitStats._(
    currentStreak: currentStreak(days, today),
    bestStreak: bestStreak(past),
    total: past.length,
    targetDays: target,
    progress: min(1, past.length / target),
    completionRate: min(1, past.length / elapsed),
    rate30: min(1, past.where((d) => !d.isBefore(window)).length / daysSince(window)),
    missed: missed,
    dayNumber: elapsed,
    status: status,
    statusLabel: label,
  );
}

typedef HabitsSummary = ({
  int count,
  int doneToday,
  int bestStreak,
  String bestName,
  int totalCheckins,
  double rate30,
  int lapsed,
});

/// Saving throws a [FormatException] whose message is for the user.
class HabitsController {
  HabitsController(this.db, {this.now = DateTime.now});
  final AppDatabase db;
  final DateTime Function() now;

  DateTime get today => _utc(now());

  /// Oldest first.
  List<Json> habits() {
    String key(Json h) => '${h['start_date'] ?? ''} ${h['created_at'] ?? ''}';
    return db.habits.all()..sort((a, b) => key(a).compareTo(key(b)));
  }

  Json? get(String id) => db.habits.get(id);
  HabitStats stats(Json habit) => habitStats(habit, today);

  /// The last [count] days, oldest first, ending today.
  List<DateTime> recentDays([int count = 7]) =>
      [for (var i = count - 1; i >= 0; i--) today.subtract(Duration(days: i))];

  /// Check-ins per day over the last [weeks] whole weeks (from a Monday),
  /// of one habit or all.
  Map<DateTime, int> activity({String? habitId, int weeks = 52}) {
    final first = today.subtract(Duration(days: today.weekday - 1 + 7 * (weeks - 1)));
    final counts = {for (var d = first; !d.isAfter(today); d = d.add(_day)) d: 0};
    for (final habit in habitId == null ? db.habits.all() : [?get(habitId)]) {
      for (final day in checkinDates(habit)) {
        if (counts.containsKey(day)) counts[day] = counts[day]! + 1;
      }
    }
    return counts;
  }

  HabitsSummary summary() {
    var done = 0, best = 0, total = 0, lapsed = 0, name = '';
    var rates = 0.0;
    final all = habits();
    for (final habit in all) {
      final s = stats(habit);
      if (s.checkedToday) done++;
      if (s.lapsed) lapsed++;
      total += s.total;
      rates += s.rate30;
      if (s.currentStreak > best) (best, name) = (s.currentStreak, '${habit['name'] ?? ''}');
    }
    return (
      count: all.length,
      doneToday: done,
      bestStreak: best,
      bestName: name,
      totalCheckins: total,
      rate30: all.isEmpty ? 0 : rates / all.length,
      lapsed: lapsed,
    );
  }

  static String _name(String name) =>
      name.trim().isEmpty ? throw const FormatException('Give the habit a name.') : name.trim();

  static String _unit(String unit) => habitUnits.containsKey(unit) ? unit : 'Days';

  Future<Json> add(String name, {String goal = '', int duration = 30, String unit = 'Days'}) async => db.habits.save({
        'name': _name(name),
        'goal': goal.trim(),
        'duration': duration,
        'unit': _unit(unit),
        'start_date': dateKey(today),
        'checkins': <String>[],
        'streak': 0,
        'created_at': nowIso(),
      });

  /// Changes only what is given; check-ins are kept.
  Future<Json?> update(String id, {String? name, String? goal, int? duration, String? unit}) async {
    final habit = get(id);
    if (habit == null) return null;
    if (name != null) habit['name'] = _name(name);
    if (goal != null) habit['goal'] = goal.trim();
    if (duration != null) habit['duration'] = duration;
    if (unit != null) habit['unit'] = _unit(unit);
    return _save(habit);
  }

  /// Flips the check-in of [day] (today unless given) and returns the new
  /// state, or null if the habit is gone or the day hasn't come yet.
  Future<bool?> toggleCheckin(String id, [DateTime? day]) async {
    final habit = get(id), date = day == null ? today : _utc(day);
    if (habit == null || date.isAfter(today)) return null;
    final days = checkinDates(habit);
    final checked = !days.remove(date);
    if (checked) {
      days.add(date);
      final start = parseDay(habit['start_date']);
      if (start == null || date.isBefore(start)) habit['start_date'] = dateKey(date);
    }
    habit['checkins'] = [for (final d in days) dateKey(d)]..sort();
    await _save(habit);
    return checked;
  }

  /// Starts over from today with a single check-in.
  Future<Json?> restart(String id) async {
    final habit = get(id);
    if (habit == null) return null;
    return _save(habit
      ..['start_date'] = dateKey(today)
      ..['checkins'] = [dateKey(today)]);
  }

  /// Moves the habit to Recently deleted.
  Future<void> delete(String id) => db.habits.delete(id);

  Future<void> undoDelete(String id) async {
    final item = db.trash.all().where((t) => t['type'] == 'habit' && (t['payload'] as Map)['id'] == id).firstOrNull;
    if (item != null) await db.trash.restore('${item['id']}');
  }

  Future<Json> _save(Json habit) =>
      db.habits.save(habit..['streak'] = currentStreak(checkinDates(habit), today));
}
