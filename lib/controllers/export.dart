import 'dart:convert';

import 'package:intl/intl.dart';

import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';

class ImportException implements Exception {
  const ImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef ImportResult = ({Map<String, int> added, bool vaultSkipped});

class ExportController {
  ExportController(this.db);
  final AppDatabase db;

  Map<String, Repository> get _collections => {
    'tasks': db.tasks,
    'notes': db.notes,
    'reminders': db.reminders,
    'spends': db.spends,
    'fixed_spends': db.fixedSpends,
    'savings': db.savings,
    'wallets': db.wallets,
    'borrowing': db.borrowing,
    'given_money': db.givenMoney,
    'transfers': db.transfers,
    'habits': db.habits,
    'goals': db.goals,
    'budget': db.budget,
    'monthly_bills': db.monthlyBills,
    'monthly_savings': db.monthlySavings,
    'monthly_transfers': db.monthlyTransfers,
    'monthly_emis': db.monthlyEmis,
    'initialized_months': db.initializedMonths,
    'vault': db.vault,
    'passwords_encrypted': db.passwords,
  };

  static const _names = {
    'tasks': ('day of tasks', 'days of tasks'),
    'notes': ('note', 'notes'),
    'reminders': ('reminder', 'reminders'),
    'spends': ('expense', 'expenses'),
    'fixed_spends': ('bill', 'bills'),
    'savings': ('saving', 'savings'),
    'wallets': ('account', 'accounts'),
    'borrowing': ('EMI', 'EMIs'),
    'given_money': ('record of money given', 'records of money given'),
    'transfers': ('transfer', 'transfers'),
    'habits': ('habit', 'habits'),
    'goals': ('goal', 'goals'),
    'passwords_encrypted': ('saved password', 'saved passwords'),
  };

  static String fileName() => 'taskpulse_export_${DateFormat('yyyy-MM-dd_HHmmss').format(DateTime.now())}.json';

  String export() => const JsonEncoder.withIndent(
    '  ',
  ).convert({'exported_at': nowIso(), 'app': 'TaskPulse', for (final e in _collections.entries) e.key: e.value.all()});

  Future<ImportResult> import(List<int> bytes) async {
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const ImportException('That file can\'t be read. Choose a TaskPulse export: a file ending in .json.');
    }
    final collections = _collections;
    if (data is! Json || data['app'] != 'TaskPulse' || !collections.keys.any(data.containsKey)) {
      throw const ImportException('That file isn\'t a TaskPulse export.');
    }
    final vaultSkipped = !_sameVault(data);
    final added = <String, int>{}, saves = <Future<void>>[];
    for (final MapEntry(:key, value: repo) in collections.entries) {
      final rows = data[key];
      if (rows is! List || vaultSkipped && (repo == db.vault || repo == db.passwords)) continue;
      for (final row in rows) {
        if (row is! Json || !_usable(repo, row)) continue;
        final id = row[repo.keyField];
        if (id == null || id == '' || repo.get('$id') != null) continue;
        saves.add(
          repo.save(
            {...row}
              ..remove('user_id')
              ..remove('_id'),
          ),
        );
        added[key] = (added[key] ?? 0) + 1;
      }
    }
    await Future.wait(saves);
    return (
      added: {
        for (final MapEntry(:key, :value) in added.entries)
          if (_names[key] case (final one, final many)) value == 1 ? one : many: value,
      },
      vaultSkipped: vaultSkipped,
    );
  }

  bool _usable(Repository repo, Json row) =>
      repo != db.tasks ||
      DateTime.tryParse('${row['date']}') != null &&
          row['tasks'] is List &&
          (row['tasks'] as List).every((t) => t is Map) &&
          row['removed'] is Map?;

  bool _sameVault(Json data) {
    final ours = db.vault.get('vault'), passwords = data['passwords_encrypted'], vaults = data['vault'];
    if (ours == null || passwords is! List || passwords.isEmpty) return true;
    final theirs = vaults is List ? vaults.firstOrNull : null;
    return theirs is Map && theirs['salt'] == ours['salt'];
  }
}
