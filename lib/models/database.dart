/// The model layer's entry point: local records, the account and sync.
library;

import 'package:flutter/foundation.dart';

import 'auth.dart';
import 'merge.dart';
import 'remote.dart';
import 'repository.dart';
import 'store.dart';
import 'sync.dart';

/// Notifies its listeners whenever any data changes, here or through sync, so
/// screens can simply watch it and rebuild.
class AppDatabase extends ChangeNotifier {
  AppDatabase(this.store, {OpenRemote openRemote = MongoRemote.open}) {
    auth = AuthService(this, openRemote);
    sync = SyncService(this, openRemote);
  }

  final LocalStore store;
  late final AuthService auth;
  late final SyncService sync;

  /// The signed-in user; records can only be used while there is one.
  String? userId;
  String get uid => userId ?? (throw StateError('Nobody is signed in'));

  late final tasks = TaskRepository(this);
  late final notes =
      Repository(this, 'notes', trashType: 'note', label: (r) => _first([r['title'], 'Untitled note']));
  late final reminders =
      Repository(this, 'reminders', trashType: 'reminder', label: (r) => _first([r['text'], 'Reminder']));
  late final vault = Repository(this, 'vault', keyField: 'key');
  late final passwords =
      Repository(this, 'passwords', trashType: 'password', label: (r) => _first([r['service'], 'Vault entry']));
  late final habits =
      NestedRepository(this, 'habits', trashType: 'habit', label: (r) => _first([r['name'], 'Habit']));
  late final goals =
      NestedRepository(this, 'goals', trashType: 'goal', label: (r) => _first([r['title'], 'Untitled goal']));

  late final spends = Repository(this, 'spends',
      trashType: 'spend', label: (r) => _first([r['name'], r['where'], r['category'], 'Expense']));
  late final fixedSpends = Repository(this, 'fixed_spends');
  late final savings = Repository(this, 'savings');
  late final wallets = Repository(this, 'wallets');
  late final transfers = Repository(this, 'transfers');
  late final borrowing = Repository(this, 'borrowing');
  late final givenMoney = Repository(this, 'given_money');
  late final budget =
      SingletonRepository(this, 'budget_config', 'main_config', {'monthly_salary': 0, 'salary_date': 1});
  late final monthlyBills = MonthlyStatusRepository(this, 'monthly_bill_status', 'bill_id', linksSpend: true);
  late final monthlySavings = MonthlyStatusRepository(this, 'monthly_saving_status', 'saving_id', linksSpend: true);
  late final monthlyTransfers = MonthlyStatusRepository(this, 'monthly_transfer_status', 'transfer_id');
  late final monthlyEmis = MonthlyStatusRepository(this, 'monthly_emi_status', 'emi_id');
  late final initializedMonths = Repository(this, 'initialized_months');
  late final trash = TrashRepository(this);

  /// Everything that syncs.
  late final List<Repository> repositories = [
    tasks, notes, passwords, reminders, spends, fixedSpends, savings, wallets, borrowing, givenMoney, //
    transfers, budget, monthlyBills, monthlySavings, monthlyTransfers, monthlyEmis, initializedMonths, //
    vault, habits, goals,
  ];

  static String _first(List<Object?> options) => '${options.firstWhere((o) => o != null && '$o'.isNotEmpty)}';

  bool isMonthInitialized(String month) => initializedMonths.where({'month': month}).isNotEmpty;
  Future<void> markMonthInitialized(String month) =>
      initializedMonths.save({'id': '${month}_$uid', 'month': month});

  // ── used by the repositories ─────────────────────────────────────────

  Future<void> write(String collection, Map<String, Json> docs) async {
    if (docs.isEmpty) return;
    final saved = store.putAll(collection, uid, docs);
    sync.localChange(collection, docs.keys);
    notifyListeners();
    await saved;
  }

  Future<void> erase(String collection, List<String> keys) async {
    if (keys.isEmpty) return;
    final now = nowIso();
    final entries = {
      for (final key in keys)
        '$collection/$key': <String, dynamic>{
          'id': '$collection/$key',
          'collection': collection,
          'key': key,
          'user_id': uid,
          'deleted_at': now,
        }
    };
    final done = [store.putAll(deletedCollection, uid, entries), store.remove(collection, uid, keys)];
    sync.localChange(collection, keys);
    notifyListeners();
    await Future.wait(done);
  }

  void changed() => notifyListeners();

  // ── settings ─────────────────────────────────────────────────────────

  dynamic setting(String key) => store.setting(key);

  Future<void> setSetting(String key, Object? value) async {
    final saved = [store.setSetting(key, value)];
    if (syncedSettings.contains(key)) {
      saved.add(store.setSetting(settingsStamp, nowIso()));
      sync.requestFullSync();
    }
    notifyListeners();
    await Future.wait(saved);
  }
}
