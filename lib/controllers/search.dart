import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import 'ink_notes.dart';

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

typedef SearchHit = ({SearchKind kind, String id, String label, String detail});

Future<List<T>?> gather<T extends Object>(Iterable<T?> scanned, {int? limit, required bool Function() wanted}) async {
  final found = <T>[], watch = Stopwatch()..start();
  var seen = 0;
  for (final item in scanned) {
    if (item != null) found.add(item);
    if (found.length == limit) break;
    if (++seen % 32 != 0 || watch.elapsedMilliseconds < 8) continue;
    await Future<void>.delayed(Duration.zero);
    if (!wanted()) return null;
    watch.reset();
  }
  return found;
}

class RecordSearch {
  RecordSearch(this.db);
  final AppDatabase db;

  static const minLength = 2, limit = 40;
  static final _tags = RegExp('<[^>]+>'), _space = RegExp(r'\s+');

  Iterable<SearchHit?> scan(String query) sync* {
    final wanted = query.trim().toLowerCase();
    if (wanted.length < minLength) return;
    String text(Object? value) => '${value ?? ''}';
    bool has(Iterable<Object?> values) => values.any((v) => text(v).toLowerCase().contains(wanted));
    Iterable<Object?> texts(Object? items) => [
      if (items is List)
        for (final item in items)
          if (item is Map) item['text'],
    ];
    SearchHit hit(SearchKind kind, Object? id, Object? label, Object? detail) =>
        (kind: kind, id: text(id), label: text(label), detail: text(detail));

    for (final day in db.tasks.each()) {
      yield null;
      for (final t in tasksOf(day)) {
        if (has([t['text'], ...texts(t['subtasks'])])) {
          yield hit(SearchKind.task, day['date'], t['text'], _date(day['date']));
        }
      }
    }
    for (final n in db.notes.each()) {
      yield null;
      final plain = n['kind'] == 'ink'
          ? InkNotes.detail(n)
          : text(n['content']).replaceAll(_tags, ' ').replaceAll(_space, ' ').trim();
      if (has([n['title'], plain])) {
        final title = text(n['title']);
        yield hit(
          SearchKind.note,
          n['id'],
          title.isEmpty ? 'Untitled note' : title,
          plain.length > 90 ? plain.substring(0, 90) : plain,
        );
      }
    }
    for (final g in db.goals.each()) {
      if (has([g['title'], g['description'], ...texts(g['steps'])])) {
        yield hit(SearchKind.goal, g['id'], g['title'], _date(g['deadline']));
      }
    }
    for (final h in db.habits.each()) {
      if (has([h['name']])) yield hit(SearchKind.habit, h['id'], h['name'], '');
    }
    for (final r in db.reminders.each()) {
      if (has([r['text']])) {
        yield hit(
          SearchKind.reminder,
          r['id'],
          r['text'],
          r['mode'] == 'daily' ? 'Daily at ${r['time']}' : 'Every ${r['interval'] ?? '?'} min',
        );
      }
    }
    for (final s in db.spends.each()) {
      yield null;
      if (has([
        for (final e in s.entries)
          if (e.key != 'user_id' && e.key != 'id') e.value,
      ])) {
        final label = [s['name'], s['category'], 'Expense'].firstWhere((v) => text(v).isNotEmpty);
        yield hit(
          SearchKind.spend,
          s['id'],
          label,
          _join([_date(s['date']), if (s['amount'] != null) money(s['amount'])]),
        );
      }
    }
    for (final p in db.passwords.each()) {
      if (has([p['service'], p['username']])) yield hit(SearchKind.password, p['id'], p['service'], p['username']);
    }
    for (final b in db.fixedSpends.each()) {
      if (has([b['where']])) yield hit(SearchKind.bill, b['id'], b['where'], money(b['amount']));
    }
    for (final s in db.savings.each()) {
      if (has([s['title'], s['source']])) yield hit(SearchKind.saving, s['id'], s['title'], money(s['amount']));
    }
    for (final w in db.wallets.each()) {
      if (has([w['id']])) yield hit(SearchKind.account, w['id'], w['id'], money(w['balance']));
    }
    for (final e in db.borrowing.each()) {
      if (has([e['where']])) yield hit(SearchKind.emi, e['id'], e['where'], '${money(e['monthly_pay'])} a month');
    }
    for (final g in db.givenMoney.each()) {
      if (has([g['person'], g['purpose']])) yield hit(SearchKind.moneyGiven, g['id'], g['person'], money(g['amount']));
    }
  }

  static String _join(List<String> parts) => parts.where((p) => p.isNotEmpty).join(' · ');

  static String _date(Object? value) {
    final date = DateTime.tryParse('${value ?? ''}');
    return date == null ? '${value ?? ''}' : friendlyDate(date);
  }
}
