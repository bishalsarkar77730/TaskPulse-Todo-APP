/// Which notifications should ring next. Pure: no plugin, no clock, no storage.
///
/// A phone can't run the PC's every-minute timer in the background, so each
/// notification is handed to the system ahead of time. The phone only reads
/// the timer's fields (`last_triggered`, `last_fired_date`, `done_date`).
library;

import 'dart:convert';

import 'package:timezone/timezone.dart';

import '../controllers/reminders.dart';
import '../core/format.dart';
import '../models/merge.dart';

/// iPhones keep at most 64 waiting notifications per app.
const maxPlanned = 60;

/// Places that reminders repeating every few minutes can't take from tasks and
/// daily reminders.
const reservedForTimes = 20;

const _horizonDays = 60;

enum PlannedKind { task, daily, interval }

class Planned {
  Planned(this.kind, String source, this.at, this.title, this.body)
      : id = _hash('${kind.name}/$source') & 0x7fffffff;

  final PlannedKind kind;

  /// Derived from what rings and when, so it is the same each time.
  final int id;
  final TZDateTime at;
  final String title, body;

  /// Differs whenever the system's copy would have to be replaced.
  late final String signature = '${at.toIso8601String()} ${_hash('$title\n$body')}';

  @override
  String toString() => '$at $title: $body';
}

/// FNV-1a: unlike `hashCode`, the same in every run.
int _hash(String text) => utf8.encode(text).fold(0x811c9dc5, (h, byte) => ((h ^ byte) * 0x01000193) & 0xffffffff);

/// Quiet hours hold back only what repeats every few minutes: a task or a
/// daily reminder has a time somebody chose, so it always rings.
class PlanSettings {
  const PlanSettings({this.enabled = true, this.quiet = true, this.quietStart = (22, 0), this.quietEnd = (7, 0)});
  final bool enabled, quiet;
  final (int, int) quietStart, quietEnd;

  int get _start => quietStart.$1 * 60 + quietStart.$2;
  int get _end => quietEnd.$1 * 60 + quietEnd.$2;

  int get quietMinutes => quiet ? (_end - _start) % (24 * 60) : 0;

  bool isQuiet(DateTime at) => (at.hour * 60 + at.minute - _start) % (24 * 60) < quietMinutes;
}

/// The next notifications after [now], soonest first. [days] are the records
/// of `db.tasks.all()`.
List<Planned> plan(TZDateTime now, List<Json> days, List<Json> reminders, PlanSettings settings) {
  if (!settings.enabled) return [];
  int byTime(Planned a, Planned b) => a.at.compareTo(b.at);
  final on = reminders.where(isEnabled);
  final timed = [
    ..._tasks(now, days),
    for (final r in on)
      if (r['mode'] == daily) ..._daily(now, r),
  ]..sort(byTime);
  final repeating = [
    for (final r in on)
      if (r['mode'] != daily) ..._interval(now, r, settings),
  ];
  final others = [...timed.skip(reservedForTimes), ...repeating]..sort(byTime);
  final first = timed.take(reservedForTimes);
  return [...first, ...others.take(maxPlanned - first.length)]..sort(byTime);
}

Iterable<Planned> _tasks(TZDateTime now, List<Json> days) sync* {
  final today = dateKey(now);
  for (final day in days) {
    final key = '${day['date']}', date = DateTime.tryParse(key);
    if (date == null || key.compareTo(today) < 0) continue;
    for (final task in tasksOf(day)) {
      if (task['completed'] == true || task['notif_enabled'] != true) continue;
      final time = parseTime(task['notif_time']);
      if (time == null) continue;
      final at = TZDateTime(now.location, date.year, date.month, date.day, time.$1, time.$2);
      if (!at.isAfter(now)) continue;
      yield Planned(PlannedKind.task, '$key/${task['id']}', at, 'Task at ${formatTime(task['notif_time'])}',
          _or(task['text'], 'Task'));
    }
  }
}

Iterable<Planned> _daily(TZDateTime now, Json reminder) sync* {
  final time = parseTime(reminder['time'] ?? '09:00'), days = cleanDays(reminder['days']);
  if (time == null) return;
  for (var i = 0; i < _horizonDays; i++) {
    final at = TZDateTime(now.location, now.year, now.month, now.day + i, time.$1, time.$2);
    if (!at.isAfter(now) || days.isNotEmpty && !days.contains(at.weekday - 1)) continue;
    final date = dateKey(at);
    if (reminder['last_fired_date'] == date) continue; // the PC's "Done for today"
    yield Planned(PlannedKind.daily, '${reminder['id']}/$date', at, 'Reminder', _or(reminder['text'], 'Reminder'));
  }
}

Iterable<Planned> _interval(TZDateTime now, Json reminder, PlanSettings settings) sync* {
  final raw = reminder['interval'];
  final minutes = (num.tryParse('$raw') ?? defaultInterval).round().clamp(1, 60 * 24 * 365);
  final step = Duration(minutes: minutes);
  // In step with the PC. Without its clock, count from midnight.
  final last = DateTime.tryParse('${reminder['last_triggered']}') ?? dateOnly(now);
  final from = TZDateTime(now.location, last.year, last.month, last.day, last.hour, last.minute);
  final end = now.add(const Duration(days: _horizonDays));

  var found = 0;
  var slot = from.add(step * (now.difference(from).inMicroseconds / step.inMicroseconds).floor());
  for (; found < maxPlanned && slot.isBefore(end); slot = slot.add(step)) {
    var at = slot;
    if (settings.isQuiet(at)) {
      // Skip the round, unless rounds are so rare that they wait for morning.
      if (minutes <= settings.quietMinutes) continue;
      final (hour, minute) = settings.quietEnd;
      at = TZDateTime(now.location, slot.year, slot.month, slot.day, hour, minute);
      if (at.isBefore(slot)) at = TZDateTime(now.location, slot.year, slot.month, slot.day + 1, hour, minute);
    }
    if (!at.isAfter(now) || reminder['done_date'] == dateKey(at)) continue;
    found++;
    yield Planned(PlannedKind.interval, '${reminder['id']}/${at.toUtc().toIso8601String()}', at, 'Reminder',
        _or(reminder['text'], 'Reminder'));
  }
}

String _or(Object? value, String fallback) => '${value ?? ''}'.isEmpty ? fallback : '$value';
