import 'dart:math';

import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import '../models/repository.dart';
import 'natural_dates.dart' show daysInMonth;
import 'tasks.dart' show ordinal;

const specialDatesKey = 'special_dates';
const specialRemindersKey = 'special_dates_reminders';
const specialKinds = {'birthday': 'Birthday', 'anniversary': 'Anniversary'};

int? _int(Object? value) => value is num ? value.toInt() : int.tryParse('${value ?? ''}'.trim());

bool _valid(Json entry) {
  final month = _int(entry['month']), day = _int(entry['day']);
  return month != null && month >= 1 && month <= 12 && day != null && day >= 1 && day <= 31;
}

DateTime? occurrenceIn(Json entry, int year) {
  if (!_valid(entry)) return null;
  final month = _int(entry['month'])!;
  return DateTime(year, month, min(_int(entry['day'])!, daysInMonth(year, month)));
}

DateTime? nextOccurrence(Json entry, DateTime from) {
  final day = dateOnly(from), thisYear = occurrenceIn(entry, day.year);
  if (thisYear == null) return null;
  return thisYear.isBefore(day) ? occurrenceIn(entry, day.year + 1) : thisYear;
}

String specialKind(Json entry) => specialKinds.containsKey(entry['kind']) ? entry['kind'] as String : 'birthday';

String specialTitle(Json entry) {
  final name = '${entry['name'] ?? ''}'.trim();
  final kind = specialKind(entry);
  return name.isEmpty ? specialKinds[kind]! : '${name.endsWith('s') ? "$name'" : "$name's"} $kind';
}

String? milestone(Json entry, DateTime on) {
  final year = _int(entry['year']);
  if (year == null) return null;
  final count = on.year - year;
  if (count <= 0) return null;
  return specialKind(entry) == 'birthday' ? 'turns $count' : '${ordinal(count)} anniversary';
}

String daysLeftText(int days) => switch (days) {
  0 => 'Today',
  1 => 'Tomorrow',
  _ => 'in $days days',
};

typedef ComingUp = ({Json entry, DateTime date, int days});

String comingUpText(ComingUp item) =>
    [specialTitle(item.entry), daysLeftText(item.days), ?milestone(item.entry, item.date)].join(' · ');

class SpecialDatesController {
  SpecialDatesController(this.db, {this.now = DateTime.now});
  final AppDatabase db;
  final DateTime Function() now;

  List<Json> _stored() => [
    for (final e in db.setting(specialDatesKey) as List? ?? const [])
      if (e is Map) Json.from(e),
  ];

  List<Json> all() {
    final today = dateOnly(now());
    final list = [
      for (final e in _stored())
        if (_valid(e) && e['id'] != null) e,
    ];
    return list..sort((a, b) => nextOccurrence(a, today)!.compareTo(nextOccurrence(b, today)!));
  }

  bool get reminders => db.setting(specialRemindersKey) != false;
  Future<void> setReminders(bool on) => db.setSetting(specialRemindersKey, on);

  Future<Json> save({
    String? id,
    required String name,
    required String kind,
    required int month,
    required int day,
    int? year,
  }) async {
    if (name.trim().isEmpty) throw const FormatException('Give it a name.');
    final stored = _stored(), at = stored.indexWhere((e) => id != null && e['id'] == id);
    final entry = <String, dynamic>{
      if (at >= 0) ...stored[at],
      'id': id ?? newId(),
      'name': name.trim(),
      'kind': specialKinds.containsKey(kind) ? kind : 'birthday',
      'month': month.clamp(1, 12),
      'day': day.clamp(1, 31),
      'year': year,
    };
    at >= 0 ? stored[at] = entry : stored.add(entry);
    await db.setSetting(specialDatesKey, stored);
    return entry;
  }

  Future<Json?> delete(String id) async {
    final stored = _stored(), gone = stored.where((e) => e['id'] == id).firstOrNull;
    if (gone == null) return null;
    await db.setSetting(specialDatesKey, [
      for (final e in stored)
        if (e['id'] != id) e,
    ]);
    return gone;
  }

  Future<void> restore(Json entry) async {
    final stored = _stored();
    if (stored.any((e) => e['id'] == entry['id'])) return;
    await db.setSetting(specialDatesKey, [...stored, entry]);
  }

  List<ComingUp> comingUp({int within = 30, int limit = 3}) {
    final today = dateOnly(now());
    final items = <ComingUp>[];
    for (final entry in all()) {
      final date = nextOccurrence(entry, today)!, days = (date.difference(today).inHours / 24).round();
      if (days <= within) items.add((entry: entry, date: date, days: days));
    }
    items.sort((a, b) => a.days.compareTo(b.days));
    return items.take(limit).toList();
  }

  List<Json> on(DateTime day) => [
    for (final entry in all())
      if (occurrenceIn(entry, day.year) == dateOnly(day)) entry,
  ];
}
