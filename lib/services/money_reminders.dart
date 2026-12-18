import 'package:timezone/timezone.dart';

import '../controllers/finance.dart';
import '../controllers/money_insights.dart';
import '../core/format.dart';
import '../models/database.dart';
import 'planner.dart';

const moneyRemindersSentKey = 'money_reminders_sent';
const moneyReminderHour = 9;

final _datePattern = RegExp(r'\d{4}-\d\d-\d\d');

class MoneyPlan {
  MoneyPlan(this.db, TZDateTime now) {
    final fin = FinanceController(db, clock: () => now);
    if (!fin.moneyReminders) return;
    final today = dateKey(now);
    for (final r in fin.upcomingReminders()) {
      final at = TZDateTime(now.location, r.day.year, r.day.month, r.day.day, moneyReminderHour);
      final planned = Planned(PlannedKind.money, r.key, at, r.title, r.body);
      if (at.isAfter(now)) {
        later.add(planned);
        _keys.add(r.key);
      } else if (dateKey(at) == today && !sent.contains(r.key)) {
        due.add(planned);
        _keys.add(r.key);
      }
    }
  }

  final AppDatabase db;
  final later = <Planned>[], due = <Planned>[];
  final _keys = <String>{};

  late final Set<String> sent = {...?(db.setting(moneyRemindersSentKey) as List?)?.map((k) => '$k')};

  Future<void> remember(DateTime now) async {
    final oldest = dateKey(addDays(now, -7));
    final kept = {
      for (final key in {...sent, ..._keys})
        if ((_datePattern.firstMatch(key)?[0] ?? '').compareTo(oldest) >= 0) key,
    };
    if (kept.length == sent.length && kept.containsAll(sent)) return;
    await db.store.setSetting(moneyRemindersSentKey, kept.toList()..sort());
  }
}
