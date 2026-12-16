/// Work mode's modes and the block that is on now, as the pages read them.
/// The decisions about notifications, calls and apps are made on the Android
/// side (WorkRules.kt); breaks are computed there and here by the same rule.
library;

import '../models/merge.dart';

int? _int(Object? value) => (value as num?)?.toInt();
List<String> _texts(Object? value) => [for (final v in value as List? ?? const []) '$v'];

/// Someone who still gets through. Their phones only while the mode silences calls.
typedef Person = ({String name, List<String> phones});

/// Minutes of the day; an end at or before the start is on the next day.
/// Days: 0 is Monday.
typedef Schedule = ({Set<int> days, int from, int to});

class FocusMode {
  const FocusMode({
    required this.id,
    required this.name,
    this.minutes = 60,
    this.until,
    this.apps = const {},
    this.people = const [],
    this.schedules = const [],
    this.urgentWords = const [],
    this.repeated = false,
    this.quietCalls = false,
    this.blocks = false,
    this.blockApps,
    this.breaks = false,
    this.work = 25,
    this.rest = 5,
  });

  final String id, name;
  final int minutes;

  /// A minute of the day to end at, instead of after [minutes].
  final int? until;

  /// Android package names.
  final Set<String> apps;
  final List<Person> people;
  final List<Schedule> schedules;
  final List<String> urgentWords;

  /// Whoever writes or calls again and again gets through.
  final bool repeated;
  final bool quietCalls;
  final bool blocks;

  /// Null: the silenced [apps].
  final Set<String>? blockApps;
  final bool breaks;
  final int work, rest;

  Set<String> get paused => blocks ? blockApps ?? apps : const {};

  factory FocusMode.fromMap(Json m) {
    final urgent = m['urgent'] as Map? ?? const {}, block = m['block'] as Map? ?? const {};
    final breaks = m['breaks'] as Map? ?? const {};
    return FocusMode(
      id: '${m['id']}',
      name: '${m['name']}',
      minutes: _int(m['minutes']) ?? 60,
      until: _int(m['until']),
      apps: _texts(m['apps']).toSet(),
      people: [
        for (final p in m['people'] as List? ?? const [])
          (name: '${(p as Map)['name']}', phones: _texts(p['phones'])),
      ],
      schedules: [
        for (final s in m['schedules'] as List? ?? const [])
          (
            days: {for (final d in (s as Map)['days'] as List) (d as num).toInt()},
            from: _int(s['from'])!,
            to: _int(s['to'])!,
          ),
      ],
      urgentWords: _texts(urgent['words']),
      repeated: urgent['repeated'] == true,
      quietCalls: m['quietCalls'] == true,
      blocks: block['on'] == true,
      blockApps: block['apps'] == null ? null : _texts(block['apps']).toSet(),
      breaks: breaks['on'] == true,
      work: _int(breaks['work']) ?? 25,
      rest: _int(breaks['rest']) ?? 5,
    );
  }

  Json toMap() => {
        'id': id,
        'name': name,
        'minutes': minutes,
        'until': until,
        'apps': [...apps],
        'people': [
          for (final p in people) {'name': p.name, 'phones': p.phones},
        ],
        'schedules': [
          for (final s in schedules) {'days': s.days.toList()..sort(), 'from': s.from, 'to': s.to},
        ],
        'urgent': {'words': urgentWords, 'repeated': repeated},
        'quietCalls': quietCalls,
        'block': {'on': blocks, 'apps': blockApps?.toList()},
        'breaks': {'on': breaks, 'work': work, 'rest': rest},
      };

  FocusMode copyWith({
    String? id,
    String? name,
    int? minutes,
    int? Function()? until,
    Set<String>? apps,
    List<Person>? people,
    List<Schedule>? schedules,
    List<String>? urgentWords,
    bool? repeated,
    bool? quietCalls,
    bool? blocks,
    Set<String>? Function()? blockApps,
    bool? breaks,
    int? work,
    int? rest,
  }) =>
      FocusMode(
        id: id ?? this.id,
        name: name ?? this.name,
        minutes: minutes ?? this.minutes,
        until: until == null ? this.until : until(),
        apps: apps ?? this.apps,
        people: people ?? this.people,
        schedules: schedules ?? this.schedules,
        urgentWords: urgentWords ?? this.urgentWords,
        repeated: repeated ?? this.repeated,
        quietCalls: quietCalls ?? this.quietCalls,
        blocks: blocks ?? this.blocks,
        blockApps: blockApps == null ? this.blockApps : blockApps(),
        breaks: breaks ?? this.breaks,
        work: work ?? this.work,
        rest: rest ?? this.rest,
      );

  /// When a session started [now] ends. Null if [until] has passed: the next
  /// one counts only if it is less than half a day away (sleep until 7:00).
  DateTime? endFrom(DateTime now) {
    final until = this.until;
    if (until == null) return now.add(Duration(minutes: minutes));
    var end = DateTime(now.year, now.month, now.day, 0, until);
    if (!end.isAfter(now)) end = DateTime(now.year, now.month, now.day + 1, 0, until);
    return end.difference(now) > const Duration(hours: 12) ? null : end;
  }
}

const presets = [
  FocusMode(id: 'work', name: 'Work'),
  FocusMode(id: 'study', name: 'Study', minutes: 120),
  FocusMode(id: 'sleep', name: 'Sleep', minutes: 480),
];

typedef Phase = ({bool resting, DateTime until});

/// The task chosen for a session.
typedef FocusTask = ({String date, String id, String text});

FocusTask? taskFrom(Object? value) =>
    value is Map ? (date: '${value['date']}', id: '${value['id']}', text: '${value['text']}') : null;

Json taskMap(FocusTask task) => {'date': task.date, 'id': task.id, 'text': task.text};

DateTime _time(Object? value) => DateTime.fromMillisecondsSinceEpoch(_int(value)!);

/// A mode that is on.
class ActiveBlock {
  const ActiveBlock({
    required this.mode,
    required this.start,
    required this.end,
    required this.scheduled,
    required this.cycleFrom,
    this.workedBefore = Duration.zero,
    this.task,
  });

  final FocusMode mode;
  final DateTime start, end;
  final bool scheduled;

  /// When a work period begins, after [workedBefore] of work.
  final DateTime cycleFrom;
  final Duration workedBefore;
  final FocusTask? task;

  factory ActiveBlock.fromMap(Json m, FocusMode mode) => ActiveBlock(
        mode: mode,
        start: _time(m['start']),
        end: _time(m['end']),
        scheduled: m['scheduled'] == true,
        cycleFrom: _time(m['cycleFrom']),
        workedBefore: Duration(milliseconds: _int(m['worked']) ?? 0),
        task: taskFrom(m['task']),
      );

  Duration get _work => Duration(minutes: mode.work);
  Duration get _round => Duration(minutes: mode.work + mode.rest);
  int _rounds(Duration passed) => passed.inMilliseconds ~/ _round.inMilliseconds;
  DateTime _orEnd(DateTime at) => at.isBefore(end) ? at : end;

  Phase phase(DateTime t) {
    if (!mode.breaks) return (resting: false, until: end);
    if (t.isBefore(cycleFrom)) return (resting: true, until: _orEnd(cycleFrom));
    final began = cycleFrom.add(_round * _rounds(t.difference(cycleFrom)));
    final resting = !t.isBefore(began.add(_work));
    return (resting: resting, until: _orEnd(began.add(resting ? _round : _work)));
  }

  /// Time worked until [t], breaks left out.
  Duration worked(DateTime t) {
    if (!mode.breaks) return t.difference(start);
    final passed = t.isBefore(cycleFrom) ? Duration.zero : t.difference(cycleFrom);
    final rounds = _rounds(passed), last = passed - _round * rounds;
    return workedBefore + _work * rounds + (last < _work ? last : _work);
  }
}

/// A session that is over: only times and numbers.
class WorkRecord {
  WorkRecord.fromMap(Json m)
      : mode = '${m['mode']}',
        start = _time(m['start']),
        end = _time(m['end']),
        minutes = _int(m['minutes']) ?? 0,
        held = _int(m['held']) ?? 0,
        apps = {for (final e in (m['apps'] as Map? ?? const {}).entries) '${e.key}': _int(e.value)!},
        early = m['early'] == true,
        task = taskFrom(m['task']);

  final String mode;
  final DateTime start, end;

  /// Focused time, without breaks.
  final int minutes;
  final int held;

  /// Turned off before its time.
  final bool early;

  /// Held notifications per app and the task: only for the one just over.
  final Map<String, int> apps;
  final FocusTask? task;
}
