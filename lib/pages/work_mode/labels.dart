import 'package:intl/intl.dart';

import '../../controllers/reminders.dart' show formatTime, timeKey;
import '../../services/work_mode.dart';

String clock(DateTime at) => formatTime(timeKey(at.hour, at.minute));
String minuteClock(int minute) => formatTime(timeKey(minute ~/ 60, minute % 60));

String minutesLabel(int minutes) =>
    [if (minutes >= 60) '${minutes ~/ 60} h', if (minutes % 60 > 0 || minutes < 60) '${minutes % 60} min'].join(' ');

String leftLabel(Duration left) => minutesLabel((left.inSeconds / 60).ceil().clamp(1, 100000));

String lengthLabel(FocusMode mode) =>
    mode.until == null ? 'for ${minutesLabel(mode.minutes)}' : 'until ${minuteClock(mode.until!)}';

String sentence(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

String count(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';

String heldLabel(Map<String, int> held) => [
  for (final e in held.entries.toList()..sort((a, b) => b.value.compareTo(a.value))) '${e.key} ${e.value}',
].join(', ');

const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String daysLabel(Set<int> days) {
  final list = days.toList()..sort();
  if (list.length == 7) return 'Every day';
  String short(int day) => dayNames[day].substring(0, 3);
  final row = list.length > 2 && list.last - list.first == list.length - 1;
  return row ? '${short(list.first)} to ${short(list.last)}' : list.map(short).join(', ');
}

String timesLabel(Schedule s) =>
    '${minuteClock(s.from)} to ${minuteClock(s.to)}${s.to <= s.from ? ' the next day' : ''}';

String dayAndTime(DateTime at) => '${DateFormat('EEE d MMM').format(at)}, ${clock(at)}';
