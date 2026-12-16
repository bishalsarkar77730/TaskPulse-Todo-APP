import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/natural_dates.dart';
import 'package:taskpulse/controllers/tasks.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';

import 'support.dart';

Future<dynamic> _python(String script, Object? input) async {
  final folder = Directory.systemTemp.createTempSync('taskpulse-tasks-');
  try {
    final file = File('${folder.path}/data.json')..writeAsStringSync(jsonEncode(input));
    final run = await Process.run(
      python,
      [
        '-c',
        'import json, sys, pathlib, tempfile, os\n'
            'os.environ["APPDATA"] = sys.argv[2]\n'
            'sys.path.insert(0, "../soft")\n'
            'import taskpulse.controllers.tasks as T\n'
            'data = json.load(open(sys.argv[1], encoding="utf-8"))\n'
            '$script\n'
            'json.dump(out, open(sys.argv[1], "w", encoding="utf-8"), default=list)',
        file.path,
        folder.path,
      ],
      environment: {'PYTHONUTF8': '1', 'QT_QPA_PLATFORM': 'offscreen'},
    );
    if (run.exitCode != 0) throw StateError('${run.stderr}');
    return jsonDecode(file.readAsStringSync());
  } finally {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {}
  }
}

String _day(int offset) => dateKey(addDays(DateTime.now(), offset));

void main() {
  late AppDatabase db;
  late TaskController tasks;
  setUp(() async {
    db = await signedInPhone();
    tasks = TaskController(db);
  });

  List<String> texts(String date) => [for (final t in tasks.day(date)) '${t['text']}'];
  final now = today();
  Json task(String id, {bool done = false, List<Json> subtasks = const [], Json more = const {}}) => {
    'id': id,
    'text': id,
    'completed': done,
    'subtasks': subtasks,
    ...more,
  };

  test('ticking a task ticks its subtasks, unticking leaves them', () async {
    await db.tasks.saveDay(now, [
      task('a', subtasks: [task('s1'), task('s2')]),
    ]);
    await tasks.toggleSubtask(now, 'a', 's1', true);
    expect(tasks.day(now).single['completed'], isFalse);
    await tasks.toggle(now, 'a', true);
    expect(subtasksOf(tasks.day(now).single).map((s) => s['completed']), [true, true]);
    await tasks.toggle(now, 'a', false);
    expect(subtasksOf(tasks.day(now).single).map((s) => s['completed']), [true, true]);
    expect(await tasks.toggle(now, 'gone', true), isFalse);
  });

  test('a new task has the same fields as on the desktop', () async {
    await tasks.add(now, '  Buy milk ');
    final stored = tasks.day(now).single;
    expect(
      {...stored}
        ..remove('id')
        ..remove('updated_at'),
      {
        'text': 'Buy milk',
        'completed': false,
        'series_id': null,
        'repeat_type': null,
        'notif_enabled': false,
        'notif_time': '09:00',
        'urls': [],
        'subtasks': [],
      },
    );
    expect(await tasks.add(now, '   '), isNull);
  });

  test('a repeating task is added to its later days', () async {
    await db.tasks.saveDay(_day(1), [task('other')]);
    await tasks.add(now, 'Stretch', repeat: repeatRule('daily'), time: '07:30');
    expect(db.tasks.all().length, 61);
    expect(texts(_day(1)), ['other', 'Stretch']);
    final first = tasks.day(now).single, later = tasks.day(_day(60)).single;
    expect(first['series_generated'], isTrue);
    expect(
      {...later}
        ..remove('id')
        ..remove('updated_at'),
      {...first}
        ..remove('id')
        ..remove('updated_at'),
    );
    expect(later['id'], isNot(first['id']));
  });

  test('renaming and deleting reach this day, or following days too', () async {
    await tasks.add(now, 'Stretch', repeat: repeatRule('daily', count: 5));
    String id(int day) => '${tasks.day(_day(day)).single['id']}';
    await tasks.update(_day(1), id(1), text: 'Yoga');
    expect([for (var i = 0; i < 5; i++) ...texts(_day(i))], ['Stretch', 'Yoga', 'Stretch', 'Stretch', 'Stretch']);
    await tasks.update(_day(2), id(2), text: 'Run', following: true, time: '08:00', reminder: true);
    expect([for (var i = 0; i < 5; i++) ...texts(_day(i))], ['Stretch', 'Yoga', 'Run', 'Run', 'Run']);
    expect([for (var i = 2; i < 5; i++) tasks.day(_day(i)).single['notif_time']], ['08:00', '09:00', '09:00']);

    final undoDay = await tasks.delete(_day(0), id(0));
    expect(texts(now), isEmpty);
    expect(texts(_day(1)), ['Yoga']);
    expect(db.trash.all().single['type'], 'task');
    expect(db.trash.all().single['payload']['date'], now);
    await undoDay!();
    expect(texts(now), ['Stretch']);
    expect(db.trash.all(), isEmpty);

    final undoSeries = await tasks.delete(_day(3), id(3), following: true);
    expect([for (var i = 0; i < 5; i++) texts(_day(i)).length], [1, 1, 1, 0, 0]);
    expect(db.trash.all().length, 1);
    await undoSeries!();
    expect([for (var i = 0; i < 5; i++) texts(_day(i)).length], [1, 1, 1, 1, 1]);
    expect(await tasks.delete(now, 'gone'), isNull);
  });

  test('undo puts a task back in its place, and keeps what happened since', () async {
    await db.tasks.saveDay(now, [task('a'), task('b'), task('c')]);
    final undo = await tasks.delete(now, 'b');
    await tasks.toggle(now, 'c', true);
    await undo!();
    expect(texts(now), ['a', 'b', 'c']);
    expect(tasks.day(now).last['completed'], isTrue);
  });

  test('editing subtasks keeps what another device did meanwhile', () async {
    await db.tasks.saveDay(now, [
      task('a', subtasks: [task('s1'), task('s2'), task('s3')]),
    ]);
    final before = subtasksOf(tasks.day(now).single);
    await db.tasks.saveDay(now, [
      task('a', subtasks: [task('s1', done: true), task('s2'), task('new')]),
    ]);
    await tasks.update(
      now,
      'a',
      subtasks: (
        before: before,
        after: [
          task('s3'),
          {...task('s1'), 'text': 'renamed'},
          newSubtask('mine'),
          newSubtask('  '),
        ],
      ),
    );
    final result = subtasksOf(tasks.day(now).single);
    expect(result.map((s) => s['text']), ['renamed', 'mine', 'new']);
    expect(result.first['completed'], isTrue);
  });

  test("yesterday's unfinished tasks move to today, and back", () async {
    final yesterday = _day(-1);
    await db.tasks.saveDay(yesterday, [
      task('daily', more: {'series_id': 'x', 'repeat_type': 'Daily'}),
      task('left', more: {'series_id': 'y', 'repeat_type': 'Weekly', 'notif_time': '10:00'}),
      task('done', done: true),
    ]);
    await db.tasks.saveDay(now, [
      task('daily2', more: {'series_id': 'x'}),
    ]);
    expect(tasks.leftFromDayBefore(now).map((t) => t['id']), ['left']);
    final undo = await tasks.move(yesterday, {'left'}, now);
    expect(
      [texts(yesterday), texts(now)],
      [
        ['daily', 'done'],
        ['daily2', 'left'],
      ],
    );
    expect(tasks.day(now).last.containsKey('series_id'), isFalse);
    expect(tasks.day(now).last['notif_time'], '10:00');
    await undo();
    expect(
      [texts(yesterday), texts(now)],
      [
        ['daily', 'left', 'done'],
        ['daily2'],
      ],
    );
    expect(tasks.day(yesterday)[1]['series_id'], 'y');
  });

  test('copying to tomorrow happens once and starts afresh', () async {
    await db.tasks.saveDay(now, [
      task('a', done: true, subtasks: [task('s', done: true)], more: {'series_id': 'x', 'repeat_type': 'Daily'}),
    ]);
    expect(await tasks.copyToTomorrow(now), 1);
    expect(await tasks.copyToTomorrow(now), 0);
    final copy = tasks.day(_day(1)).single;
    expect(
      (copy['completed'], subtasksOf(copy).single['completed'], copy.containsKey('series_id')),
      (false, false, false),
    );
    expect(texts(now), ['a']);
  });

  test('percentages round like the desktop', () {
    expect([percent(0), percent(.125), percent(.375), percent(2 / 3), percent(1)], ['0%', '12%', '38%', '67%', '100%']);
  });

  group('matches the desktop', () {
    test('when days repeat, and how that reads', () async {
      final random = Random(11);
      T pick<T>(List<T> list) => list[random.nextInt(list.length)];
      final cases = [
        for (var i = 0; i < 1500; i++)
          [
            dateKey(DateTime(2026, 1 + random.nextInt(30), 1 + random.nextInt(31))),
            repeatRule(
              pick(['daily', 'weekly', 'monthly', 'yearly']),
              interval: pick([1, 1, 1, 2, 3, 5, 13]),
              weekdays: random.nextBool()
                  ? []
                  : ([
                      for (var d = 0; d < 7; d++)
                        if (random.nextBool()) d,
                    ]),
              monthDay: pick([null, null, 1, 15, 29, 30, 31, 'last']),
              until: random.nextDouble() < .3 ? dateKey(DateTime(2026, 6 + random.nextInt(40), 10)) : null,
              count: random.nextDouble() < .3 ? pick([1, 2, 5, 12]) : null,
            ),
          ],
        for (final rule in [
          {'freq': 'weekly'},
          {
            'freq': 'weekly',
            'weekdays': ['1', 9, -1],
          },
          {'freq': 'monthly', 'month_day': 40},
          {'freq': 'daily', 'interval': '2', 'count': '4'},
          {'freq': 'daily', 'interval': 0, 'until': 'soon'},
          {'freq': 'hourly'},
          {
            'freq': 'weekly',
            'weekdays': [0, 1, 2, 3, 4, 5, 6],
          },
        ])
          ['2026-12-16', rule],
      ];
      final expected =
          await _python(
                'out = [[T.generate_occurrences(s, r), T.describe_repeat(r, s), T.normalize_repeat(r)] for s, r in data]',
                cases,
              )
              as List;
      for (final (i, c) in cases.indexed) {
        final start = c[0] as String, rule = Json.from(c[1] as Map);
        expect(
          [generateOccurrences(start, rule), describeRepeat(rule, start), normalizeRepeat(rule)],
          expected[i],
          reason: '$c',
        );
      }
    });

    test('what a repeating task stores on every day', () async {
      final start = dateKey(DateTime(2027, 1, 31));
      final rules = [
        repeatRule('monthly', monthDay: 31),
        repeatRule('weekly', weekdays: [0, 3], count: 9),
        repeatRule('yearly', interval: 2),
        repeatRule('daily', weekdays: [5, 6]),
      ];
      final legacy = [
        for (final type in ['Daily', 'Weekly', 'Monthly'])
          {...task(type), 'repeat_type': type, 'notif_enabled': true, 'notif_time': '08:00'},
      ];
      final expected =
          await _python(
                '''
from PySide6.QtCore import QCoreApplication
app = QCoreApplication([])
from taskpulse.models import Database
db = Database(folder=pathlib.Path(sys.argv[2]), connect=False)
assert db.auth.register("Asha", "asha@example.com", "correct horse 1")[0]
c = T.TaskController(db)
db.tasks.save_day(data["start"], data["legacy"])
for i, rule in enumerate(data["rules"]):
    c.add_task(data["start"], f"r{i}", rule, "07:30")
out = {d["date"]: d["tasks"] for d in db.tasks.all()}
db.close()
''',
                {'start': start, 'rules': rules, 'legacy': legacy},
              )
              as Json;

      await db.tasks.saveDay(start, legacy);
      for (final (i, rule) in rules.indexed) {
        await tasks.add(start, 'r$i', repeat: rule, time: '07:30');
      }
      Json comparable(Map<String, dynamic> days) => {
        for (final e in days.entries)
          e.key: [
            for (final t in e.value as List)
              {...t as Map}
                ..remove('updated_at')
                ..update('id', (id) => e.key == start && '${t['repeat_type']}' == id ? id : 'id')
                ..update('series_id', (_) => t['text']),
          ],
      };
      expect(comparable({for (final d in db.tasks.all()) '${d['date']}': tasksOf(d)}), comparable(expected));
    });

    test('the numbers of the calendar and dashboard', () async {
      final random = Random(3);
      for (var i = -200; i < 20; i++) {
        if (random.nextDouble() < .25 && i != 0) continue;
        final good = i > -5 || random.nextDouble() < .5;
        bool done() => good || random.nextDouble() < .6;
        await db.tasks.saveDay(_day(i), [
          for (var k = random.nextInt(5); k > 0; k--)
            task(
              '$k',
              done: done(),
              subtasks: [for (var s = random.nextInt(3); s > 0; s--) task('s$s', done: done())],
            ),
        ]);
      }
      final month = DateTime.now();
      final ranges = [
        for (final p in periods.keys) periodRange(p, custom: (_day(-3), _day(-60))),
        (null, _day(-100)),
        (_day(-31), _day(0)),
        (_day(-30), _day(0)),
      ];
      final expected =
          await _python(
                '''
from taskpulse.models.tasks import TaskRepository, progress
class C(T.TaskController):
    def __init__(self): pass
class R(TaskRepository):
    def __init__(self): pass
    def all(self): return data["days"]
    def _day_progress(self): return [(d["date"], bool(d["tasks"]), progress(d["tasks"])) for d in data["days"]]
st, c = R().statuses(), C()
out = {"month": c.month_summary(data["year"], data["month"], st), "streak": T.compute_streak(st),
       "periods": [T.period_range(p, data["custom"]) for p in data["periods"]],
       "ranges": [[c.summary(a, b, st), c.activity(a, b, st)] for a, b in data["ranges"]]}
''',
                {
                  'days': db.tasks.all(),
                  'year': month.year,
                  'month': month.month,
                  'periods': periods.keys.toList(),
                  'custom': [_day(-3), _day(-60)],
                  'ranges': [
                    for (final (a, b) in ranges) [a, b],
                  ],
                },
              )
              as Json;

      final statuses = tasks.statuses(), m = tasks.monthSummary(month, statuses);
      expect({
        'total': m.total,
        'completed': m.done,
        'rate': m.total == 0 ? 0.0 : m.done / m.total,
        'planned_days': m.days,
        'perfect_days': m.daysDone,
        'missed_days': m.daysMissed,
      }, expected['month']);
      expect(computeStreak((date) => statuses[date]), expected['streak']);
      expect([
        for (final (a, b) in ranges.take(periods.length)) [a, b],
      ], expected['periods']);
      for (final (i, (a, b)) in ranges.indexed) {
        final s = tasks.summary(a, b, statuses),
            theirs = Json.from(expected['ranges'][i][0] as Map)..remove('peak_day');
        expect(
          {
            'days': s.days,
            'total_main': s.tasks,
            'completed_main': s.tasksDone,
            'total_sub': s.subtasks,
            'completed_sub': s.subtasksDone,
            'rate': s.rate,
            'sub_rate': s.subtaskRate,
            'done_days': s.daysDone,
            'missed_days': s.daysMissed,
            'open_days': s.daysOpen,
            'by_weekday': s.byWeekday,
            'streak': expected['streak'],
            'left_today': (statuses[now]?.tasks ?? 0) - (statuses[now]?.tasksDone ?? 0),
          },
          theirs,
          reason: '$a to $b',
        );
        expect(
          [
            for (final p in tasks.activity(a, b, statuses)) [p.label, p.total, p.done],
          ],
          expected['ranges'][i][1],
          reason: '$a to $b',
        );
      }
    });
  }, skip: hasDesktop ? false : 'needs the desktop code');
}
