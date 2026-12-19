import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'database.dart';
import 'merge.dart';

String newId() => const Uuid().v4();

class Repository {
  Repository(this.db, this.name, {this.keyField = 'id', this.trashType, this.label});

  final AppDatabase db;
  final String name;
  final String keyField;
  final String? trashType;
  final String Function(Json record)? label;
  String? keyOf(Json doc) => doc[keyField]?.toString();
  Json unwrap(Json doc) => doc;
  Json wrap(Json record) => record;

  Json share(Json doc) => doc;

  List<Json> all() => [...each()];

  Iterable<Json> each() => db.store.each(name, db.uid).map((e) => unwrap(e.value));

  List<Json> views() => [for (final doc in db.store.views(name, db.uid)) share(doc)];

  Iterable<Json> viewsIn(String month) => db.store
      .views(name, db.uid, mentioning: '"$month')
      .map(share)
      .where((record) => '${record['date'] ?? ''}'.startsWith(month));

  Iterable<(String, String)> stamps() => db.store.stamps(name, db.uid);

  int get count => db.store.count(name, db.uid);

  Json? get(String key) {
    final doc = db.store.get(name, db.uid, key);
    return doc == null ? null : unwrap(doc);
  }

  List<Json> where(Json fields) {
    final text = fields.values.whereType<String>().firstOrNull;
    return [
      for (final MapEntry(value: doc) in db.store.each(
        name,
        db.uid,
        mentioning: text == null ? null : jsonEncode(text),
      ))
        if (unwrap(doc) case final record when fields.entries.every((f) => record[f.key] == f.value)) record,
    ];
  }

  Future<Json> save(Json record) async {
    if (keyField == 'id' && '${record['id'] ?? ''}'.isEmpty) record['id'] = newId();
    final doc = wrap(record), key = keyOf(doc)!;
    await db.write(name, {
      key: {...?db.store.get(name, db.uid, key), ...doc, 'user_id': db.uid, 'updated_at': nowIso()},
    });
    return record;
  }

  Future<void> saveAll(Iterable<Json> records) {
    final now = nowIso(), docs = {for (final record in records) keyOf(wrap(record))!: wrap(record)};
    return db.write(name, {
      for (final MapEntry(:key, value: doc) in docs.entries)
        key: {...?db.store.get(name, db.uid, key), ...doc, 'user_id': db.uid, 'updated_at': now},
    });
  }

  Future<void> delete(String key) async {
    final record = get(key);
    if (record == null) return;
    if (trashType != null) await db.trash.add(trashType!, record, label?.call(record) ?? '');
    await db.erase(name, [key]);
  }

  Future<void> deleteWhere(Json fields) => db.erase(name, [for (final r in where(fields)) keyOf(wrap(r))!]);
}

class NestedRepository extends Repository {
  NestedRepository(super.db, super.name, {super.trashType, super.label});

  @override
  String? keyOf(Json doc) => (doc['data'] as Map?)?['id']?.toString();
  @override
  Json unwrap(Json doc) => Json.from(share(doc));
  @override
  Json share(Json doc) => doc['data'] as Json? ?? doc;
  @override
  Json wrap(Json record) => {'data': record};
}

class SingletonRepository extends Repository {
  SingletonRepository(super.db, super.name, this.recordId, this.defaults);
  final String recordId;
  final Json defaults;

  Json load() => get(recordId) ?? {...defaults};
  Future<Json> store(Json record) => save(record..['id'] = recordId);
}

class MonthlyStatusRepository extends Repository {
  MonthlyStatusRepository(super.db, super.name, this.refField, {this.linksSpend = false});
  final String refField;
  final bool linksSpend;

  Map<String, Json> forMonth(String month) => {
    for (final r in where({'month': month})) '${r[refField]}': r,
  };
  List<Json> forRecord(String ref) => where({refField: ref});

  Future<void> deleteForRecord(String ref) => deleteWhere({refField: ref});
}

class TaskRepository extends Repository {
  TaskRepository(AppDatabase db) : super(db, 'todos', keyField: 'date');

  List<Json> day(String date) => tasksOf(get(date));

  List<Json> from(String date) => [
    for (final key in db.store.keys(name, db.uid))
      if (key.compareTo(date) >= 0) ?get(key),
  ];

  Future<void> saveDay(String date, List<Json> tasks) => saveDays({date: tasks});

  Future<void> saveDays(Map<String, List<Json>> days) => _store({
    for (final e in days.entries) e.key: {...?get(e.key), 'date': e.key, 'tasks': e.value},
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
        },
    });
  }

  bool isReplicated(String date) => get(date)?['replicated_to_tomorrow'] == true;
  Future<void> markReplicated(String date) => save({...?get(date), 'date': date, 'replicated_to_tomorrow': true});
}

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

  List<Json> all() {
    final cutoff = DateTime.now().subtract(const Duration(days: retentionDays)).toIso8601String();
    final items = db.store.all('trash', db.uid);
    final old = [
      for (final e in items.entries)
        if ('${e.value['deleted_at']}'.compareTo(cutoff) < 0) e.key,
    ];
    if (old.isNotEmpty) db.store.remove('trash', db.uid, old);
    old.forEach(items.remove);
    return items.values.toList()..sort((a, b) => '${b['deleted_at']}'.compareTo('${a['deleted_at']}'));
  }

  Future<void> renameAccount(String from, String to) => db.store.putAll('trash', db.uid, {
    for (final item in all())
      if (item case {'type': 'spend', 'payload': {'source': final source}} when source == from)
        '${item['id']}': {
          ...item,
          'payload': {...item['payload'] as Map, 'source': to},
        },
  });

  Future<void> remove(String id) async {
    await db.store.remove('trash', db.uid, [id]);
    db.changed();
  }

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
      final pages = repo == db.notes ? payload.remove('ink_pages') : null;
      if (pages is List) await db.inkPages.saveAll([for (final page in pages) Json.from(page as Map)]);
      await repo.save(payload);
    }
    await remove(id);
    return true;
  }
}
