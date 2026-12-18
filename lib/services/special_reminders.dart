import 'package:timezone/timezone.dart';

import '../controllers/special_dates.dart';
import '../core/format.dart';
import '../models/database.dart';
import 'planner.dart';

const specialRemindersSentKey = 'special_dates_sent';
const specialReminderHour = 9;

final _datePattern = RegExp(r'\d{4}-\d\d-\d\d');

String _sentence(String text) => '${text[0].toUpperCase()}${text.substring(1)}.';

class SpecialDatesPlan {
  SpecialDatesPlan(this.db, TZDateTime now) {
    final dates = SpecialDatesController(db, now: () => now);
    if (!dates.reminders) return;
    final today = dateKey(now);
    for (final entry in dates.all()) {
      final date = nextOccurrence(entry, now);
      if (date == null || date.difference(now).inDays > 30) continue;
      for (final before in const [1, 0]) {
        final day = addDays(date, -before);
        final at = TZDateTime(now.location, day.year, day.month, day.day, specialReminderHour);
        final key = 'date:${entry['id']}:${dateKey(date)}:$before';
        final title = '${specialTitle(entry)} is ${before == 1 ? 'tomorrow' : 'today'}';
        final planned = Planned(PlannedKind.special, key, at, title, switch (milestone(entry, date)) {
          final text? => _sentence(text),
          null => specialKind(entry) == 'birthday' ? 'Wish them a happy birthday.' : 'Wish them a happy anniversary.',
        });
        if (at.isAfter(now)) {
          later.add(planned);
          _keys.add(key);
        } else if (dateKey(at) == today && !sent.contains(key)) {
          due.add(planned);
          _keys.add(key);
        }
      }
    }
  }

  final AppDatabase db;
  final later = <Planned>[], due = <Planned>[];
  final _keys = <String>{};

  late final Set<String> sent = {...?(db.setting(specialRemindersSentKey) as List?)?.map((k) => '$k')};

  Future<void> remember(DateTime now) async {
    final oldest = dateKey(addDays(now, -7));
    final kept = {
      for (final key in {...sent, ..._keys})
        if ((_datePattern.firstMatch(key)?[0] ?? '').compareTo(oldest) >= 0) key,
    };
    if (kept.length == sent.length && kept.containsAll(sent)) return;
    await db.store.setSetting(specialRemindersSentKey, kept.toList()..sort());
  }
}
