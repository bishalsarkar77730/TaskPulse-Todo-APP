import 'dart:convert';

import '../models/database.dart';

const accountDigitsKey = 'finance_account_digits';

final _fourDigits = RegExp(r'^\d{4}$');

bool validDigits(String text) => text.isEmpty || _fourDigits.hasMatch(text);

Map<String, String> readAccountDigits(Object? value) {
  if (value is String) {
    try {
      value = jsonDecode(value);
    } on FormatException {
      return const {};
    }
  }
  if (value is! Map) return const {};
  return {
    for (final e in value.entries)
      if (e.key is String && '${e.value ?? ''}'.trim().isNotEmpty) e.key as String: '${e.value}'.trim(),
  };
}

String? accountForDigits(Map<String, String> digits, String? found, Iterable<String> accounts) {
  if (found == null || found.length < 3) return null;
  final names = accounts.toSet();
  final matches = [
    for (final e in digits.entries)
      if (names.contains(e.key) && e.value.length >= found.length && e.value.endsWith(found)) e.key,
  ];
  return matches.length == 1 ? matches.single : null;
}

class AccountDigits {
  const AccountDigits(this.db);
  final AppDatabase db;

  Map<String, String> get all => readAccountDigits(db.setting(accountDigitsKey));

  String digitsOf(String? account) => account == null ? '' : all[account] ?? '';

  Future<void> set(String? original, String name, String digits) async {
    final before = all, after = {...before};
    if (original != name) after.remove(original);
    final text = digits.trim();
    if (text.isEmpty) {
      after.remove(name);
    } else {
      after[name] = text;
    }
    if (jsonEncode(before) != jsonEncode(after)) await db.setSetting(accountDigitsKey, after);
  }

  Future<void> forget(String name) async {
    final before = all;
    if (!before.containsKey(name)) return;
    await db.setSetting(accountDigitsKey, {...before}..remove(name));
  }
}
