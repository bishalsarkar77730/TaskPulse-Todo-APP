/// One kind of record, limited to the signed-in user.
library;

import 'package:uuid/uuid.dart';

import 'database.dart';
import 'merge.dart';

String newId() => const Uuid().v4();

/// Top-level records such as notes and expenses. `all()` and `get()` return
/// copies: change one and pass it to `save()`.
class Repository {
  Repository(this.db, this.name, {this.keyField = 'id', this.trashType, this.label});

  final AppDatabase db;

  /// Collection name, the same here and in the user's database.
  final String name;
  final String keyField;

  /// Set when deleted records go to Recently deleted.
  final String? trashType;
  final String Function(Json record)? label;

  // How the stored document relates to the record callers see.
  String? keyOf(Json doc) => doc[keyField]?.toString();
  Json unwrap(Json doc) => doc;
  Json wrap(Json record) => record;

  List<Json> all() => [for (final d in db.store.all(name, db.uid).values) unwrap(d)];

  Json? get(String key) {
    final doc = db.store.get(name, db.uid, key);
    return doc == null ? null : unwrap(doc);
  }

  List<Json> where(Json fields) =>
      all().where((r) => fields.entries.every((f) => r[f.key] == f.value)).toList();

  /// Stores [record], giving it an id if it has none, and returns it. Fields
  /// it doesn't mention are kept, as the desktop software and the database do.
  Future<Json> save(Json record) async {
    if (keyField == 'id' && '${record['id'] ?? ''}'.isEmpty) record['id'] = newId();
    final doc = wrap(record), key = keyOf(doc)!;
    await db.write(name, {
      key: {...?db.store.get(name, db.uid, key), ...doc, 'user_id': db.uid, 'updated_at': nowIso()}
    });
    return record;
  }

  Future<void> delete(String key) async {
    final record = get(key);
    if (record == null) return;
    if (trashType != null) await db.trash.add(trashType!, record, label?.call(record) ?? '');
    await db.erase(name, [key]);
  }

  Future<void> deleteWhere(Json fields) => db.erase(name, [for (final r in where(fields)) keyOf(wrap(r))!]);
}

/// Habits and goals, stored as `{"data": {...}}`.
class NestedRepository extends Repository {
  NestedRepository(super.db, super.name, {super.trashType, super.label});

  @override
  String? keyOf(Json doc) => (doc['data'] as Map?)?['id']?.toString();
  @override
  Json unwrap(Json doc) => Json.from(doc['data'] as Map? ?? doc);
  @override
  Json wrap(Json record) => {'data': record};
}

/// A single record per user: the budget.
class SingletonRepository extends Repository {
  SingletonRepository(super.db, super.name, this.recordId, this.defaults);
  final String recordId;
  final Json defaults;

  Json load() => get(recordId) ?? {...defaults};
  Future<Json> store(Json record) => save(record..['id'] = recordId);
}

/// What happened to a recurring item in a month (bill paid, EMI paid...).
class MonthlyStatusRepository extends Repository {
  MonthlyStatusRepository(super.db, super.name, this.refField, {this.linksSpend = false});
  final String refField;
  final bool linksSpend;

  Map<String, Json> forMonth(String month) => {for (final r in where({'month': month})) '${r[refField]}': r};
  List<Json> forRecord(String ref) => where({refField: ref});

  Future<Json> setStatus(String ref, String month, String status, {String? linkedSpendId}) => save({
        'id': '${ref}_$month',
        refField: ref,
        'month': month,
        'status': status,
        if (linksSpend) 'linked_spend_id': linkedSpendId,
      });

  Future<void> deleteForRecord(String ref) => deleteWhere({refField: ref});
}

/// One record per day holding that day's tasks. Tasks are stamped one by one
/// so edits made on another device to other tasks of the day survive.
class TaskRepository extends Repository {
  TaskRepository(AppDatabase db) : super(db, 'todos', keyField: 'date');

  List<Json> day(String date) => tasksOf(get(date));

  Future<void> saveDay(String date, List<Json> tasks) => saveDays({date: tasks});

  Future<void> saveDays(Map<String, List<Json>> days) => _store({
        for (final e in days.entries) e.key: {...?get(e.key), 'date': e.key, 'tasks': e.value}
      });

  @override
  Future<Json> save(Json record) async {
    await _store({'${record['date']}': record});
    return record;
  }

  Future<void> _store(Map<String, Json> days) {
    final now = nowIso();
    return db.write(name, {
      for (final e in days.entries)
        e.key: {
          ...e.value,
          ...stampDay(get(e.key), tasksOf(e.value), now),
          'user_id': db.uid,
          'updated_at': now,
          'last_updated': now,
        }
    });
  }

  /// Adds a copy of [task] to each date (repeating tasks).
  Future<void> addToDays(Json task, Iterable<String> dates) => saveDays({
        for (final date in dates)
          date: [...day(date), {...task, 'id': newId()}]
      });

  bool isReplicated(String date) => get(date)?['replicated_to_tomorrow'] == true;
  Future<void> markReplicated(String date) =>
      save({...?get(date), 'date': date, 'replicated_to_tomorrow': true});

  /// Drops every task of a repeating series on [from] and later.
  Future<void> removeSeries(String seriesId, {String from = ''}) => saveDays({
        for (final doc in all())
          if ('${doc['date']}'.compareTo(from) >= 0 && tasksOf(doc).any((t) => t['series_id'] == seriesId))
            '${doc['date']}': tasksOf(doc).where((t) => t['series_id'] != seriesId).toList()
      });
}

/// Recently deleted items. They stay on this phone.
class TrashRepository {
  TrashRepository(this.db);
  static const retentionDays = 30;
  final AppDatabase db;

  Future<void> add(String type, Json payload, String label) {
    final id = newId();
    return db.store.put('trash', db.uid, id, {
      'id': id,
      'user_id': db.uid,
      'type': type,
      'label': label.isEmpty ? type : label,
      'payload': payload,
      'deleted_at': nowIso(),
    });
  }

  /// Newest first; drops what is older than [retentionDays].
  List<Json> all() {
    final cutoff = DateTime.now().subtract(const Duration(days: retentionDays)).toIso8601String();
    final items = db.store.all('trash', db.uid);
    final old = [
      for (final e in items.entries)
        if ('${e.value['deleted_at']}'.compareTo(cutoff) < 0) e.key
    ];
    if (old.isNotEmpty) db.store.remove('trash', db.uid, old);
    old.forEach(items.remove);
    return items.values.toList()..sort((a, b) => '${b['deleted_at']}'.compareTo('${a['deleted_at']}'));
  }

  Future<void> remove(String id) async {
    await db.store.remove('trash', db.uid, [id]);
    db.changed();
  }

  /// Puts an item back where it came from.
  Future<bool> restore(String id) async {
    final item = db.store.get('trash', db.uid, id);
    if (item == null) return false;
    final payload = Json.from(item['payload'] as Map);
    if (item['type'] == 'task') {
      final date = '${payload['date']}', task = Json.from(payload['task'] as Map);
      final tasks = db.tasks.day(date);
      if (!tasks.any((t) => t['id'] == task['id'])) await db.tasks.saveDay(date, [...tasks, task]);
    } else {
      final repo = db.repositories.where((r) => r.trashType == item['type']).firstOrNull;
      if (repo == null) return false;
      await repo.save(payload);
    }
    await remove(id);
    return true;
  }
}
