/// "Your data is only on this phone": when to say so. The same rule as
/// soft/taskpulse/controllers/shell.py.
library;

import '../models/database.dart';

class SafetyController {
  SafetyController(this.db);
  final AppDatabase db;

  /// Records worth losing sleep over; a brand-new account isn't nagged.
  static const minRecords = 10;

  // The account has no such field here, so it is kept per account on the phone.
  String get _key => 'safety_reminder_done:${db.uid}';

  /// The account has no database, was never exported and wasn't told to stop.
  bool get wanted {
    final account = db.userId == null ? null : db.auth.account;
    return account != null &&
        '${account['mongodb_uri'] ?? ''}'.isEmpty &&
        account['safety_reminder_done'] != true &&
        db.setting(_key) != true;
  }

  /// Whether there is enough here to be worth a warning.
  bool get hasEnough {
    var count = 0;
    for (final repo in [
      db.notes, db.tasks, db.spends, db.passwords, db.reminders, db.habits, db.goals, //
      db.wallets, db.fixedSpends, db.savings, db.borrowing, db.givenMoney,
    ]) {
      count += repo.all().length;
      if (count >= minRecords) return true;
    }
    return false;
  }

  bool get due => wanted && hasEnough;

  /// The user has a copy elsewhere, or doesn't want to be asked again.
  Future<void> dismiss() => db.setSetting(_key, true);
}
