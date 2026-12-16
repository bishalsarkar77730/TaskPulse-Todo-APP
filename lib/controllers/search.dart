/// Text search over the signed-in user's records: the same sources and rules
/// as soft/taskpulse/models/search.py.
library;

import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';

/// What a result is, in the order the sources are searched.
enum SearchKind {
  task('Tasks'),
  note('Notes'),
  goal('Goals'),
  habit('Habits'),
  reminder('Reminders'),
  spend('Expenses'),
  password('Passwords'),
  bill('Bills'),
  saving('Savings'),
  account('Accounts'),
  emi('EMIs'),
  moneyGiven('Money given');

  const SearchKind(this.title);
  final String title;
}

/// [id] is the record's key; for a task, its day.
typedef SearchHit = ({SearchKind kind, String id, String label, String detail});

class RecordSearch {
  RecordSearch(this.db);
  final AppDatabase db;

  static const minLength = 2, limit = 40;
  static final _tags = RegExp('<[^>]+>'), _space = RegExp(r'\s+');

  /// Up to [limit] results. Vault entries match on their service and username
  /// only and are never decrypted.
  List<SearchHit> search(String query) {
    final wanted = query.trim().toLowerCase();
    if (wanted.length < minLength) return const [];
    return _hits(wanted).take(limit).toList();
  }

  Iterable<SearchHit> _hits(String wanted) sync* {
    String text(Object? value) => '${value ?? ''}';
    bool has(Iterable<Object?> values) => values.any((v) => text(v).toLowerCase().contains(wanted));
    Iterable<Object?> texts(Object? items) => [
          if (items is List)
            for (final item in items)
              if (item is Map) item['text']
        ];
    SearchHit hit(SearchKind kind, Object? id, Object? label, Object? detail) =>
        (kind: kind, id: text(id), label: text(label), detail: text(detail));

    for (final day in db.tasks.all()) {
      for (final t in tasksOf(day)) {
        if (has([t['text'], ...texts(t['subtasks'])])) {
          yield hit(SearchKind.task, day['date'], t['text'], _date(day['date']));
        }
      }
    }
    for (final n in db.notes.all()) {
      final plain = text(n['content']).replaceAll(_tags, ' ').replaceAll(_space, ' ').trim();
      if (has([n['title'], plain])) {
        final title = text(n['title']);
        yield hit(SearchKind.note, n['id'], title.isEmpty ? 'Untitled note' : title,
            plain.length > 90 ? plain.substring(0, 90) : plain);
      }
    }
    for (final g in db.goals.all()) {
      if (has([g['title'], g['description'], ...texts(g['steps'])])) {
        yield hit(SearchKind.goal, g['id'], g['title'], _date(g['deadline']));
      }
    }
    for (final h in db.habits.all()) {
      if (has([h['name']])) yield hit(SearchKind.habit, h['id'], h['name'], '');
    }
    for (final r in db.reminders.all()) {
      if (has([r['text']])) {
        yield hit(SearchKind.reminder, r['id'], r['text'],
            r['mode'] == 'daily' ? 'Daily at ${r['time']}' : 'Every ${r['interval'] ?? '?'} min');
      }
    }
    for (final s in db.spends.all()) {
      if (has([
        for (final e in s.entries)
          if (e.key != 'user_id' && e.key != 'id') e.value
      ])) {
        final label = [s['name'], s['category'], 'Expense'].firstWhere((v) => text(v).isNotEmpty);
        yield hit(SearchKind.spend, s['id'], label, _join([_date(s['date']), if (s['amount'] != null) money(s['amount'])]));
      }
    }
    for (final p in db.passwords.all()) {
      if (has([p['service'], p['username']])) yield hit(SearchKind.password, p['id'], p['service'], p['username']);
    }
    for (final b in db.fixedSpends.all()) {
      if (has([b['where']])) yield hit(SearchKind.bill, b['id'], b['where'], money(b['amount']));
    }
    for (final s in db.savings.all()) {
      if (has([s['title'], s['source']])) yield hit(SearchKind.saving, s['id'], s['title'], money(s['amount']));
    }
    for (final w in db.wallets.all()) {
      if (has([w['id']])) yield hit(SearchKind.account, w['id'], w['id'], money(w['balance']));
    }
    for (final e in db.borrowing.all()) {
      if (has([e['where']])) yield hit(SearchKind.emi, e['id'], e['where'], '${money(e['monthly_pay'])} a month');
    }
    for (final g in db.givenMoney.all()) {
      if (has([g['person'], g['purpose']])) yield hit(SearchKind.moneyGiven, g['id'], g['person'], money(g['amount']));
    }
  }

  static String _join(List<String> parts) => parts.where((p) => p.isNotEmpty).join(' · ');

  static String _date(Object? value) {
    final date = DateTime.tryParse('${value ?? ''}');
    return date == null ? '${value ?? ''}' : friendlyDate(date);
  }
}
