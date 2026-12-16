/// Recurring reminders, ported from soft/taskpulse/controllers/reminders.py.
///
/// Records: `{id, text, enabled, mode: 'interval' | 'daily', interval: minutes,
/// time: 'HH:MM', days: [0..6] (0 = Monday, [] = every day), last_triggered,
/// last_fired_date, done_date}`. The last three are the PC timer's clock. The
/// phone writes them only where the software does on an edit, never when a
/// notification shows: that would sync a change every few minutes.
library;

import '../models/database.dart';
import '../models/merge.dart';

const interval = 'interval', daily = 'daily';
const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const defaultInterval = 20, maxInterval = 1440;

/// `'9:05'` -> `(9, 5)`, or null when it isn't a time of day.
(int, int)? parseTime(Object? value) {
  final parts = '$value'.split(':').take(2).map((p) => int.tryParse(p.trim())).toList();
  if (parts.length != 2) return null;
  final (hour, minute) = (parts[0], parts[1]);
  if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return (hour, minute);
}

List<int> cleanDays(Object? days) => {
      for (final day in days is Iterable ? days : const [])
        if (_int(day) case final d? when d >= 0 && d < 7) d
    }.toList()
      ..sort();

int? _int(Object? value) => value is num ? value.toInt() : int.tryParse('$value'.trim());

String timeKey(int hour, int minute) => '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')}';

/// `'09:00'` -> `'9:00 AM'`.
String formatTime(Object? value) {
  final parsed = parseTime(value);
  if (parsed == null) return '${value ?? ''}';
  final (hour, minute) = parsed;
  return '${hour % 12 == 0 ? 12 : hour % 12}:${'$minute'.padLeft(2, '0')} ${hour < 12 ? 'AM' : 'PM'}';
}

/// "Every 20 minutes", "Daily at 9:00 AM" or "Mon, Wed at 9:00 AM".
String scheduleText(Json reminder) {
  if (reminder['mode'] == daily) {
    final days = cleanDays(reminder['days']), at = formatTime(reminder['time'] ?? '09:00');
    if (days.isEmpty || days.length == 7) return 'Daily at $at';
    return switch (days.join()) {
      '01234' => 'Weekdays at $at',
      '56' => 'Weekends at $at',
      _ => '${days.map((d) => weekdays[d]).join(', ')} at $at',
    };
  }
  final minutes = _int(reminder.containsKey('interval') ? reminder['interval'] : defaultInterval);
  if (minutes == null) return 'Every few minutes';
  if (minutes == 1) return 'Every minute';
  if (minutes % 60 == 0) return minutes == 60 ? 'Every hour' : 'Every ${minutes ~/ 60} hours';
  return 'Every $minutes minutes';
}

bool isEnabled(Json reminder) => reminder['enabled'] as bool? ?? true;

/// Saving throws a [FormatException] whose message is for the user.
class RemindersController {
  RemindersController(this.db);
  final AppDatabase db;

  /// By name: ids are random, so the stored order means nothing.
  List<Json> all() => db.reminders.all()
    ..sort((a, b) => '${a['text']}'.toLowerCase().compareTo('${b['text']}'.toLowerCase()));

  Json? get(String id) => db.reminders.get(id);

  static String _text(String text) =>
      text.trim().isEmpty ? throw const FormatException('Enter what to be reminded about.') : text.trim();

  static Json _schedule(String mode, int? minutes, String time, Iterable<int> days) {
    if (mode == daily) {
      final parsed = parseTime(time);
      if (parsed == null) throw const FormatException('Enter a time as HH:MM.');
      return {'mode': daily, 'time': timeKey(parsed.$1, parsed.$2), 'days': cleanDays(days)};
    }
    if (mode != interval) throw FormatException('Unknown reminder mode: $mode');
    if (minutes == null) throw const FormatException('Enter the interval in minutes.');
    if (minutes < 1 || minutes > maxInterval) {
      throw const FormatException('The interval must be between 1 and $maxInterval minutes.');
    }
    return {'mode': interval, 'interval': minutes};
  }

  Future<Json> add(String text,
          {String mode = interval,
          int? minutes = defaultInterval,
          String time = '09:00',
          Iterable<int> days = const []}) async =>
      db.reminders.save({
        'text': _text(text),
        'enabled': true,
        'last_triggered': nowIso(),
        ..._schedule(mode, minutes, time, days),
      });

  Future<Json?> update(String id, String text,
      {String mode = interval,
      int? minutes = defaultInterval,
      String time = '09:00',
      Iterable<int> days = const []}) async {
    final reminder = get(id);
    if (reminder == null) return null;
    final name = _text(text), schedule = _schedule(mode, minutes, time, days);
    reminder
      ..removeWhere((key, _) => const ['interval', 'time', 'days', 'mode'].contains(key))
      ..addAll(schedule)
      ..['text'] = name
      ..['last_fired_date'] = null; // a daily reminder may ring today if due
    return db.reminders.save(reminder);
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final reminder = get(id);
    if (reminder == null) return;
    reminder['enabled'] = enabled;
    if (enabled) reminder['last_triggered'] = nowIso(); // restart the clock
    await db.reminders.save(reminder);
  }

  /// Moves the reminder to Recently deleted.
  Future<void> delete(String id) => db.reminders.delete(id);

  Future<void> undoDelete(String id) async {
    final item = db.trash.all().where((t) => t['type'] == 'reminder' && (t['payload'] as Map)['id'] == id).firstOrNull;
    if (item != null) await db.trash.restore('${item['id']}');
  }
}
