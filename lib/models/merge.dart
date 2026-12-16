/// The merge rules of soft/SYNC.md, as plain functions. The desktop software
/// has the same ones in taskpulse/models/merge.py; change both together.
library;

import 'package:collection/collection.dart';

typedef Json = Map<String, dynamic>;

const keepDeletions = Duration(days: 180);

/// Local time without a zone, like Python's `datetime.now().isoformat()`.
String nowIso() => DateTime.now().toIso8601String();

String stamp(Json? doc) => '${doc?['updated_at'] ?? doc?['last_updated'] ?? ''}';

bool expired(Object? deletedAt) =>
    '$deletedAt'.compareTo(DateTime.now().subtract(keepDeletions).toIso8601String()) < 0;

/// Deep copies JSON-like data and turns database types into plain ones.
dynamic plain(dynamic value) => switch (value) {
      Map() => <String, dynamic>{
          for (final e in value.entries)
            if (e.key != '_id') '${e.key}': plain(e.value)
        },
      List() => [for (final v in value) plain(v)],
      DateTime() => value.toIso8601String(),
      null || num() || bool() || String() => value,
      _ => _number(value),
    };

dynamic _number(dynamic value) => num.tryParse('$value') ?? '$value'; // e.g. BSON Int64

bool sameJson(Object? a, Object? b) => const DeepCollectionEquality().equals(a, b);

List<Json> tasksOf(Json? day) => [for (final t in (day?['tasks'] as List? ?? const [])) Json.from(t as Map)];

Map<String, dynamic> _removedOf(Json? day) => Json.from(day?['removed'] as Map? ?? const {});

Map<String, Json> _byId(List<Json> tasks) => {
      for (final t in tasks)
        if (t['id'] != null && t['id'] != '') '${t['id']}': t
    };

Json _content(Json task) => {...task}..remove('updated_at');

/// The `tasks` and `removed` fields for saving a day: changed tasks get [now],
/// tasks that are gone are remembered as removed.
Json stampDay(Json? previous, List<Json> tasks, String now) {
  final before = _byId(tasksOf(previous)), after = _byId(tasks);
  final stamped = <Json>[];
  for (final task in tasks) {
    final old = before['${task['id']}'];
    final copy = _content(task);
    if (old == null || !sameJson(_content(old), copy)) {
      copy['updated_at'] = now;
    } else if (old['updated_at'] != null) {
      copy['updated_at'] = old['updated_at'];
    }
    stamped.add(copy);
  }
  return {
    'tasks': stamped,
    'removed': {
      for (final e in _removedOf(previous).entries)
        if (!expired(e.value)) e.key: e.value,
      for (final id in before.keys)
        if (!after.containsKey(id)) id: now,
    },
  };
}

/// Combines two copies of a day task by task.
Json? mergeDay(Json? ours, Json? theirs) {
  if (ours == null || theirs == null) return ours ?? theirs;
  final oursLater = stamp(ours).compareTo(stamp(theirs)) > 0;
  final later = oursLater ? ours : theirs, earlier = oursLater ? theirs : ours;

  final removed = _removedOf(earlier);
  _removedOf(later).forEach((id, when) {
    if ('$when'.compareTo('${removed[id] ?? ''}') > 0) removed[id] = when;
  });

  String taskStamp(Json task, Json day) => '${task['updated_at'] ?? stamp(day)}';
  final other = _byId(tasksOf(earlier));
  final tasks = <Json>[];
  for (final task in tasksOf(later)) {
    final rival = other.remove('${task['id']}');
    final rivalWins = rival != null && taskStamp(rival, earlier).compareTo(taskStamp(task, later)) > 0;
    tasks.add(rivalWins ? rival : task);
  }
  tasks.addAll(other.values);
  tasks.removeWhere((t) =>
      removed.containsKey('${t['id']}') && '${t['updated_at'] ?? ''}'.compareTo('${removed['${t['id']}']}') <= 0);

  return {
    ...earlier,
    ...later,
    'tasks': tasks,
    'removed': removed,
    if (ours['replicated_to_tomorrow'] == true || theirs['replicated_to_tomorrow'] == true)
      'replicated_to_tomorrow': true,
  };
}

/// Nothing worth writing differs between two copies of a day.
bool sameDay(Json? a, Json? b) =>
    a != null &&
    b != null &&
    sameJson(tasksOf(a), tasksOf(b)) &&
    sameJson(_removedOf(a), _removedOf(b)) &&
    (a['replicated_to_tomorrow'] == true) == (b['replicated_to_tomorrow'] == true);
