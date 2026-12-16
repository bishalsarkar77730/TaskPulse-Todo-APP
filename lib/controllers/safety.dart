import '../models/database.dart';

class SafetyController {
  SafetyController(this.db);
  final AppDatabase db;
  static const minRecords = 10;
  String get _key => 'safety_reminder_done:${db.uid}';

  bool get wanted {
    final account = db.userId == null ? null : db.auth.account;
    return account != null &&
        '${account['mongodb_uri'] ?? ''}'.isEmpty &&
        account['safety_reminder_done'] != true &&
        db.setting(_key) != true;
  }

  bool get hasEnough {
    var count = 0;
    for (final repo in [
      db.notes,
      db.tasks,
      db.spends,
      db.passwords,
      db.reminders,
      db.habits,
      db.goals,
      db.wallets,
      db.fixedSpends,
      db.savings,
      db.borrowing,
      db.givenMoney,
    ]) {
      count += repo.count;
      if (count >= minRecords) return true;
    }
    return false;
  }

  Future<void> dismiss() => db.setSetting(_key, true);
}
