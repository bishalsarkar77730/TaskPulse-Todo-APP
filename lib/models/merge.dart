import 'package:collection/collection.dart';

typedef Json = Map<String, dynamic>;

const keepDeletions = Duration(days: 180);
String nowIso() => wallClock().toIso8601String();

DateTime Function() wallClock = DateTime.now;

String stamp(Json? doc) => '${doc?['updated_at'] ?? doc?['last_updated'] ?? ''}';

bool expired(Object? deletedAt) => '$deletedAt'.compareTo(wallClock().subtract(keepDeletions).toIso8601String()) < 0;

dynamic plain(dynamic value) => switch (value) {
  Map() => <String, dynamic>{
    for (final e in value.entries)
      if (e.key != '_id') '${e.key}': plain(e.value),
  },
  List() => [for (final v in value) plain(v)],
  DateTime() => value.toIso8601String(),
  null || num() || bool() || String() => value,
  _ => _number(value),
};

dynamic _number(dynamic value) => num.tryParse('$value') ?? '$value';

bool sameJson(Object? a, Object? b) => const DeepCollectionEquality().equals(a, b);

List<Json> tasksOf(Json? day) => [for (final t in (day?['tasks'] as List? ?? const [])) Json.from(t as Map)];

Map<String, dynamic> _removedOf(Json? day) => Json.from(day?['removed'] as Map? ?? const {});

Map<String, Json> _byId(List<Json> tasks) => {
  for (final t in tasks)
    if (t['id'] != null && t['id'] != '') '${t['id']}': t,
};

Json _content(Json task) => {...task}..remove('updated_at');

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
  tasks.removeWhere(
    (t) => removed.containsKey('${t['id']}') && '${t['updated_at'] ?? ''}'.compareTo('${removed['${t['id']}']}') <= 0,
  );

  return {
    ...earlier,
    ...later,
    'tasks': tasks,
    'removed': removed,
    if (ours['replicated_to_tomorrow'] == true || theirs['replicated_to_tomorrow'] == true)
      'replicated_to_tomorrow': true,
  };
}

bool sameDay(Json? a, Json? b) =>
    a != null &&
    b != null &&
    sameJson(tasksOf(a), tasksOf(b)) &&
    sameJson(_removedOf(a), _removedOf(b)) &&
    (a['replicated_to_tomorrow'] == true) == (b['replicated_to_tomorrow'] == true);

Json? mergeHabit(Json? ours, Json? theirs) {
  if (ours == null || theirs == null) return ours ?? theirs;
  final oursLater = stamp(ours).compareTo(stamp(theirs)) > 0;
  final later = oursLater ? ours : theirs, earlier = oursLater ? theirs : ours;
  Json part(Json doc, String field) => Json.from(doc[field] as Map? ?? const {});
  final base = part(later, 'data'), other = part(earlier, 'data');
  final data = {...other, ...base}, marks = part(base, 'marked_at');
  part(other, 'marked_at').forEach((day, when) {
    if ('$when'.compareTo('${marks[day] ?? ''}') <= 0) return;
    marks[day] = when;
    bool isDay(Object? d) => '$d'.startsWith(day);
    for (final field in const ['checkins', 'skips']) {
      var days = (data[field] as List? ?? const []).where((d) => !isDay(d)).toList();
      if ((other[field] as List? ?? const []).any(isDay)) days = [for (final d in days) '$d', day]..sort();
      if (days.isNotEmpty || data.containsKey(field)) data[field] = days;
    }
  });
  if (marks.isNotEmpty) data['marked_at'] = marks;
  return {...earlier, ...later, 'data': data};
}

bool sameHabit(Json? a, Json? b) => a != null && b != null && sameJson(a['data'], b['data']) && stamp(a) == stamp(b);
