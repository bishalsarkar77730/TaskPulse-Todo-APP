import 'dart:math';

import '../../core/format.dart';
import '../../models/merge.dart';
import '../goals.dart';
import '../habits.dart';
import '../plant.dart';

const longStreak = 7;

const _day = Duration(days: 1);

DateTime utcDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int daysBetween(DateTime from, DateTime to) => utcDay(to).difference(utcDay(from)).inDays;

enum DayKind { done, missed, pending, off }

class GardenDay {
  const GardenDay(this.day, this.kind, this.growth, this.health, this.stage, {this.since = 0});

  final DateTime day;
  final DayKind kind;
  final int growth, health, stage, since;

  bool get done => kind == DayKind.done;
  bool get counts => kind == DayKind.done || kind == DayKind.missed;

  @override
  String toString() => '${dateKey(day)} ${kind.name} g$growth h$health s$stage';
}

List<GardenDay> habitDays(Json habit, DateTime today) {
  final end = utcDay(today), marks = habitMarks(habit, end), hardy = isHardy(habitSpecies(habit));
  final first = end.subtract(Duration(days: marks.length - 1));
  var growth = 0, health = 4, since = 0, previous = DayMark.rest;
  final days = <GardenDay>[];
  for (final (i, mark) in marks.indexed) {
    final day = first.add(Duration(days: i));
    switch (mark) {
      case DayMark.done:
        growth++;
        health = min(4, health + 1);
        since = 0;
      case DayMark.missed:
        since++;
        if (!hardy || previous == DayMark.missed) {
          health = max(0, health - 1);
          if (health == 0) growth = max(0, growth - 2);
        }
      case DayMark.rest:
        break;
    }
    if (mark != DayMark.rest) previous = mark;
    final kind = switch (mark) {
      DayMark.done => DayKind.done,
      DayMark.missed => DayKind.missed,
      DayMark.rest => day == end ? DayKind.pending : DayKind.off,
    };
    days.add(GardenDay(day, kind, growth, health, plantStage(growth), since: since));
  }
  return days;
}

DateTime? goalStart(Json goal) {
  var start = parseDay(goal['created_at']);
  for (final day in goalCheckInDays(goal)) {
    if (start == null || day.isBefore(start)) start = day;
  }
  return start;
}

DateTime? completedOn(Json goal) {
  if (!isComplete(goal)) return null;
  DateTime? latest(Iterable<Object?> values) {
    DateTime? found;
    for (final v in values) {
      final day = parseDay(v);
      if (day != null && (found == null || day.isAfter(found))) found = day;
    }
    return found;
  }

  final fallback = parseDay(goal['progressed_at']) ?? latest([goal['updated_at'], goal['created_at']]);
  if (hasTarget(goal)) {
    final target = toDouble(goal['target']);
    var sum = 0.0;
    final entries = checkInsOf(goal)..sort((a, b) => '${a['at']}'.compareTo('${b['at']}'));
    for (final c in entries) {
      sum += checkInAmount(c);
      if (sum >= target) return parseDay(c['at']);
    }
    return fallback;
  }
  final stamps = goal['step_done_at'] as Map? ?? const {};
  return latest([for (final s in stepsOf(goal)) stamps[s['id']]]) ?? fallback;
}

Map<DateTime, double> _progressSteps(Json goal, DateTime start) {
  final added = <DateTime, double>{};
  void add(DateTime? day, double amount) {
    final at = day == null || day.isBefore(start) ? start : day;
    added[at] = (added[at] ?? 0) + amount;
  }

  if (hasTarget(goal)) {
    final target = toDouble(goal['target']);
    var sum = 0.0;
    for (final c in checkInsOf(goal)) {
      final amount = checkInAmount(c);
      sum += amount;
      if (amount > 0) add(parseDay(c['at']), amount / target);
    }
    final rest = toDouble(goal['current']) - sum;
    if (rest > 0) add(parseDay(goal['progressed_at']), rest / target);
  } else {
    final steps = stepsOf(goal), stamps = goal['step_done_at'] as Map? ?? const {};
    for (final s in steps.where(isDone)) {
      add(parseDay(stamps[s['id']]), 1 / steps.length);
    }
  }
  return added;
}

List<GardenDay> goalDays(Json goal, DateTime today) {
  final end = utcDay(today), start = goalStart(goal);
  if (start == null || start.isAfter(end)) return const [];
  final hardy = isHardy(goalSpecies(goal)), checkIns = goalCheckInDays(goal);
  final measured = hasTarget(goal) || stepsOf(goal).isNotEmpty;
  final deadline = parseDeadline(goal), finished = completedOn(goal), steps = _progressSteps(goal, start);
  var growth = 0, progress = 0.0;
  DateTime? last;
  final days = <GardenDay>[];
  for (var day = start; !day.isAfter(end); day = day.add(_day)) {
    final done = checkIns.contains(day);
    if (done) {
      growth++;
      last = day;
    }
    progress += steps[day] ?? 0;
    final away = daysBetween(last ?? parseDay(goal['created_at']) ?? start, day);
    final kind = done
        ? DayKind.done
        : day == end
        ? DayKind.pending
        : DayKind.off;
    if (finished != null && !day.isBefore(finished)) {
      days.add(GardenDay(day, kind, max(growth, 100), 4, 7, since: away));
      continue;
    }
    final share = day == end ? goalProgress(goal) : min(1.0, progress);
    final stage = measured ? min(6, (share * 7 + 1e-9).floor()) : min(6, plantStage(growth));
    final health = deadline != null && day.isAfter(deadline) ? 0 : goalHealth(max(0, away), hardy: hardy);
    days.add(GardenDay(day, kind, growth, health, stage, since: away));
  }
  return days;
}
