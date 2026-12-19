import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/goals.dart';
import 'package:taskpulse/controllers/habits.dart';
import 'package:taskpulse/controllers/reminders.dart';
import 'package:taskpulse/controllers/stakes.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';

import 'support.dart';

final today = DateTime(2026, 6, 15);
String iso(int offset) => dateKey(addDays(today, offset));

Future<dynamic> runPython(Object data, String code) async {
  final folder = await Directory.systemTemp.createTemp('taskpulse-compare-');
  final input = File('${folder.path}/in.json')..writeAsStringSync(jsonEncode(data));
  final script = File('${folder.path}/compare.py')
    ..writeAsStringSync('''
import json, os, sys
from datetime import date
os.environ["APPDATA"] = sys.argv[1]
sys.path.insert(0, sys.argv[2])
data = json.load(open(sys.argv[1] + "/in.json", encoding="utf-8"))
today = date(2026, 6, 15)
$code
json.dump(out, open(sys.argv[1] + "/out.json", "w", encoding="utf-8"))
sys.stdout.flush()
os._exit(0)
''');
  final result = await Process.run(
    python,
    [script.path, folder.path, Directory('../soft').absolute.path],
    environment: {'PYTHONUTF8': '1', 'QT_QPA_PLATFORM': 'offscreen'},
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  final output = File('${folder.path}/out.json');
  if (!output.existsSync()) throw StateError('The desktop code failed:\n${result.stdout}\n${result.stderr}');
  expect(input.existsSync(), isTrue);
  return jsonDecode(output.readAsStringSync());
}

List<Json> randomHabits(Random random, [int count = 3000]) {
  T pick<T>(List<T> options) => options[random.nextInt(options.length)];
  return [
    for (var i = 0; i < count; i++)
      {
        'id': '$i',
        'name': pick(['Habit $i', 'Habit $i', '', null]),
        'goal': pick(['Because $i', '', null]),
        'start_date': pick([iso(-random.nextInt(60)), iso(-random.nextInt(5)), iso(3), '', 'nonsense', null]),
        if (random.nextInt(9) > 0) 'duration': pick([1, 4, 30, 365, 0, '12', 2.0, null, 'x']),
        if (random.nextInt(9) > 0) 'unit': pick(['Days', 'Weeks', 'Months', 'Years']),
        if (random.nextInt(9) > 0)
          'checkins': [
            for (var d = -random.nextInt(50); d <= 2; d++)
              if (random.nextInt(10) < i % 11) pick([iso(d), iso(d), '${iso(d)}T08:00:00']),
            if (random.nextInt(9) == 0) ...['2026-02-31', '', 'x'],
          ],
        if (i % 3 > 0) ...{
          'days': pick([
            [
              for (var d = 0; d < 7; d++)
                if (random.nextBool()) d,
            ],
            [0, 2, 4],
            [0, 1, 2, 3, 4],
            [5, 6],
            [random.nextInt(7)],
            [],
            [1, 9, 'x', '3'],
            null,
          ]),
          if (random.nextInt(3) == 0)
            'days_from': {
              for (var d = 0; d < 7; d++)
                if (random.nextInt(3) == 0) '$d': iso(-random.nextInt(40)),
            },
          'skips': [
            for (var d = -50; d <= 1; d++)
              if (random.nextInt(i % 7 + 2) == 0) iso(d),
          ],
          'time_of_day': pick(['morning', 'afternoon', 'evening', '', 'noon', null]),
        },
        'created_at': '2026-05-01T00:00:${'${i % 60}'.padLeft(2, '0')}.${'$i'.padLeft(6, '0')}',
      },
  ];
}

List<(Json?, Json?)> randomCopies(Random random) {
  T pick<T>(List<T> options) => options[random.nextInt(options.length)];
  String moment() => '2026-06-${10 + random.nextInt(5)}T0${random.nextInt(10)}:00:00.${random.nextInt(3)}';
  List<String> days(int one) => [
    for (var d = -6; d <= 0; d++)
      if (random.nextInt(one) == 0) iso(d),
  ];
  Json? copy() => random.nextInt(12) == 0
      ? null
      : {
          'user_id': 'u',
          'updated_at': moment(),
          'data': {
            'id': 'h',
            'name': pick(['Read', 'Walk']),
            'checkins': days(2),
            if (random.nextBool()) 'skips': days(4),
            if (random.nextInt(4) > 0) 'marked_at': {for (final d in days(2)) d: moment()},
            if (random.nextInt(4) == 0) 'colour': 'red',
          },
        };
  return [for (var i = 0; i < 2000; i++) (copy(), copy())];
}

List<Json> randomGoals(Random random) {
  T pick<T>(List<T> options) => options[random.nextInt(options.length)];
  return [
    for (var i = 0; i < 3000; i++)
      {
        'id': '$i',
        'title': '${pick(['Learn', 'run', 'Save', 'read'])}$i',
        'description': pick(['', 'for Work', null]),
        'category': pick([...goalCategories, '', null]),
        'deadline': pick([iso(random.nextInt(60) - 20), iso(random.nextInt(9) - 1), '', null, 'soon', '2026-02-31']),
        'target': pick([0, 0.0, null, 100, 12.5, '40', 12400]),
        'current': pick([0, 5, 12.5, 100.0, 20000, null, '7']),
        'steps': [
          for (var s = random.nextInt(i % 5 == 0 ? 12 : 4); s > 0; s--)
            {'id': '$s', 'text': 'Step $s', 'done': random.nextInt(4) > 0},
        ],
        if (random.nextBool()) 'progressed_at': pick(['${iso(-random.nextInt(40))}T10:00:00', '', null]),
        'created_at': '${iso(-random.nextInt(60) - 1)}T00:00:00.${'$i'.padLeft(6, '0')}',
      },
  ];
}

void main() {
  final habitList = randomHabits(Random(5)), goalList = randomGoals(Random(6));
  late AppDatabase db;
  setUp(() async => db = await signedInPhone());

  HabitsController habits() => HabitsController(db, now: () => today.add(const Duration(hours: 15)));
  GoalsController goals() => GoalsController(db, now: () => today.add(const Duration(hours: 15)));

  group('compared with the software', () {
    test(
      'habit statistics',
      () async {
        final theirs = await runPython(habitList, '''
from dataclasses import asdict
from datetime import timedelta
from taskpulse.controllers.habits import *
class Habits:
    def all(self): return data[:500]
    views = all
    def get(self, id): return next(h for h in data if h["id"] == id)
class Db: habits = Habits()
controller = HabitsController(Db(), today=lambda: today)
stakes = lambda s: s and [s.before, s.after, s.whole, s.text]
ids = lambda habits: [h["id"] for h in habits]
board = controller.board()
activity = lambda **k: {d.isoformat(): n for d, n in controller.activity(**k).items()}
out = {"stats": [asdict(habit_stats(h, today)) for h in data],
       "more": [[days_text(h), streak_text(h, 2), skip_limit(h), reminder_text(h), controller.next_day(h).isoformat(), stakes(skip_stakes(h, today)),
                 stakes(delete_stakes(h, today)), stakes(undo_stakes(h, today, today)),
                 stakes(undo_stakes(h, today - timedelta(days=3), today)), habit_stats(h, today).open_today] for h in data],
       "board": [[[part, ids(some)] for part, some in board["left"]], ids(board["done"]), ids(board["other"])], "summary": controller.summary(),
       "order": [h["id"] for h in controller.habits()],
       "activity": activity(weeks=52), "one": activity(habit_id="7", weeks=52)}
''');
        const names = {'done_today': HabitStatus.doneToday, 'new': HabitStatus.fresh, 'on_track': HabitStatus.onTrack};
        for (final (i, habit) in habitList.indexed) {
          final s = habitStats(habit, today), t = theirs['stats'][i] as Json;
          List<Object>? stakes(Stakes? s) => s == null ? null : [s.before, s.after, s.whole, s.text];
          final (title, text) = reminderText(habit);
          expect(
            [
              daysText(habit),
              streakText(habit, 2),
              skipLimit(habit),
              [title, text],
              dateKey(habits().nextDay(habit)),
              stakes(skipStakes(habit, today)),
              stakes(deleteStakes(habit, today)),
              stakes(undoStakes(habit, today, today)),
              stakes(undoStakes(habit, addDays(today, -3), today)),
              s.openToday,
            ],
            theirs['more'][i],
            reason: jsonEncode(habit),
          );
          expect(
            [
              s.currentStreak,
              s.bestStreak,
              s.total,
              s.targetDays,
              s.dayNumber,
              s.checkedToday,
              s.status,
              s.statusLabel,
              s.progress,
              s.completionRate,
              s.rate30,
              s.plannedToday,
              s.skippedToday,
              s.skipsLeft,
              s.note,
            ],
            [
              t['current_streak'],
              t['best_streak'],
              t['total'],
              t['target_days'],
              t['day_number'],
              t['checked_today'],
              names[t['status']] ?? HabitStatus.values.byName(t['status'] as String),
              t['status_label'],
              t['progress'],
              t['completion_rate'],
              t['rate_30'],
              t['planned_today'],
              t['skipped_today'],
              t['skips_left'],
              t['note'],
            ],
            reason: jsonEncode(habit),
          );
        }
        for (final habit in habitList.take(500)) {
          await db.habits.save(Json.from(habit));
        }
        final board = habits().board();
        List<Object?> ids(List<Json> some) => [for (final h in some) h['id']];
        expect([
          [
            for (final (part, some) in board.left) [part, ids(some)],
          ],
          ids(board.done),
          ids(board.other),
        ], theirs['board']);
        final s = habits().summary(), t = theirs['summary'] as Json;
        expect(
          [s.leftToday, s.bestStreak, s.bestName],
          [t['left_today'], t['best_current_streak'], t['best_current_name']],
        );
        expect(s.rate30, closeTo(t['rate_30'] as double, 1e-9));
        expect({for (final e in habits().activity().entries) dateKey(e.key): e.value}, theirs['activity']);
        expect({for (final e in habits().activity(habitId: '7').entries) dateKey(e.key): e.value}, theirs['one']);
      },
      skip: !hasDesktop,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test('two copies of a habit, merged day by day', () async {
      final copies = randomCopies(Random(8));
      final theirs = await runPython(
        [
          for (final (a, b) in copies) [a, b],
        ],
        '''
from taskpulse.models.merge import merge_habit, same_habit
out = [[merge_habit(a, b), same_habit(a, b), same_habit(merge_habit(a, b), b)] for a, b in data]
''',
      );
      for (final (i, (a, b)) in copies.indexed) {
        expect([mergeHabit(a, b), sameHabit(a, b), sameHabit(mergeHabit(a, b), b)], theirs[i], reason: '$a\n$b');
        if (a == null || b == null || stamp(a) == stamp(b)) continue;
        final once = mergeHabit(a, b);
        expect([mergeHabit(b, a), mergeHabit(once, a), mergeHabit(once, b)], everyElement(once), reason: '$a\n$b');
      }
    }, skip: !hasDesktop);

    test('goal progress, deadlines, filters and order', () async {
      final theirs = await runPython(goalList, '''
from dataclasses import asdict
from taskpulse.controllers.goals import *
class Goals:
    def all(self): return list(data)
    views = all
class Db: goals = Goals()
controller = GoalsController(Db(), today=lambda: today)
stakes = lambda s: s and [s.before, s.after, s.whole, s.text]
later = ["2026-06-01", "2026-06-20", "2026-12-01", "", None]
out = {"more": [[percent(g), list(next_step(g)), effort_text(g, today), stakes(give_up_stakes(g, today)),
                 stakes(untick_stakes(g, "1", today)), [stakes(postpone_stakes(g, d, today)) for d in later], list(nudge(g, today)),
                 passed_quarter(data[i - 1], g)] for i, g in enumerate(data)],
       "goals": [[progress(g), is_complete(g), progress_text(g), asdict(deadline_status(g, today))] for g in data],
       "summary": controller.summary(),
       "lists": {f"{f}/{s}": [g["id"] for g in controller.goals(f, sort=s)] for f in FILTERS for s in ("newest", "deadline", "progress", "title")},
       "health": [g["id"] for g in controller.goals(category="Other")]}
''');
      for (final (i, goal) in goalList.indexed) {
        final status = deadlineStatus(goal, today), t = theirs['goals'][i] as List;
        expect(
          [goalProgress(goal), isComplete(goal), progressText(goal), status.kind.name, status.days, status.label],
          [t[0], t[1], t[2], t[3]['kind'], t[3]['days'], t[3]['label']],
          reason: jsonEncode(goal),
        );
        List<Object>? stakes(Stakes? s) => s == null ? null : [s.before, s.after, s.whole, s.text];
        final next = nextStep(goal), gentle = nudge(goal, today);
        expect(
          [
            goalPercent(goal),
            [next.id, next.text],
            effortText(goal, today),
            stakes(giveUpStakes(goal, today)),
            stakes(untickStakes(goal, '1', today)),
            [
              for (final d in ['2026-06-01', '2026-06-20', '2026-12-01', '', ''])
                stakes(postponeStakes(goal, d, today)),
            ],
            [gentle?.kind.name ?? '', gentle?.text ?? ''],
            passedQuarter(goalList[i == 0 ? goalList.length - 1 : i - 1], goal),
          ],
          theirs['more'][i],
          reason: jsonEncode(goal),
        );
        await db.goals.save(Json.from(goal));
      }
      final s = goals().summary(), t = theirs['summary'] as Json;
      expect([s.count, s.completed, s.active, s.overdue], [t['count'], t['completed'], t['active'], t['overdue']]);
      final byId = {for (final g in goalList) '${g['id']}': g};
      Object? sortedBy(GoalSort sort, Json g) => switch (sort) {
        GoalSort.newest => g['id'],
        GoalSort.deadline => (isComplete(g), parseDeadline(g)),
        GoalSort.progress => goalProgress(g),
        GoalSort.title => '${g['title']}'.toLowerCase(),
      };
      for (final filter in GoalFilter.values) {
        for (final sort in GoalSort.values) {
          final ids = [for (final id in theirs['lists']['${filter.name}/${sort.name}'] as List) '$id'];
          final ours = goals().goals(filter: filter, sort: sort);
          expect(ours.map((g) => g['id']).toSet(), ids.toSet());
          expect([for (final g in ours) sortedBy(sort, g)], [for (final id in ids) sortedBy(sort, byId[id]!)]);
        }
      }
      expect(goals().goals(category: 'Other').map((g) => g['id']), theirs['health']);
    }, skip: !hasDesktop);

    test('reminder wording and what gets stored', () async {
      final samples = <Json>[
        for (final n in [1, 2, 20, 45, 60, 90, 120, 1440, '30', 12.0, 'x', null]) {'mode': 'interval', 'interval': n},
        {'mode': 'interval'},
        {},
        for (final time in ['00:05', '9:00', '12:00', '23:59', '25:00', 'x', ''])
          for (final days in [
            null,
            [],
            [0, 1, 2, 3, 4],
            [5, 6],
            [6, 2, 2, 9, 'x'],
            [0, 1, 2, 3, 4, 5, 6],
          ])
            {'mode': 'daily', 'time': time, 'days': days},
      ];
      final theirs = await runPython(samples, '''
from pathlib import Path
from PySide6.QtCore import QCoreApplication
app = QCoreApplication([])
from taskpulse.models import Database
from taskpulse.controllers.reminders import RemindersController, schedule_text
from taskpulse.controllers.habits import HabitsController
from taskpulse.controllers.goals import GoalsController
db = Database(folder=Path(sys.argv[1]), connect=False)
ok, message, _ = db.auth.register("Asha", "asha@example.com", "correct horse 1")
assert ok, message
r = RemindersController(db)
water = r.add(" Drink water ", interval=45)["id"]
walk = r.add("Walk", mode="daily", time="7:5", days=[4, 2, 2])["id"]
changed = r.add("Read")["id"]
r.update(changed, "Read more", mode="daily", time="21:00", days=[])
r.set_enabled(water, False)
h = HabitsController(db, today=lambda: today)
read = h.add(" Read ", " 20 pages ", 4, "Weeks")["id"]
for d in ("2026-06-12", "2026-06-14", "2026-06-15", "2026-06-13", "2026-06-12"):
    h.toggle_checkin(read, d)
h.update(read, "Read more", "", 30, "Days")
again = h.add("Again")["id"]
h.toggle_checkin(again, "2026-06-01")
h.skip_today(again)
h.update(again, "Again", days=[4, 0], time_of_day="evening", reminder_time="7:5")
h.update(again, "Again", days=[0, 1, 4])
g = GoalsController(db, today=lambda: today)
goal = g.add({"title": " Learn ", "category": "Nope", "target": 10, "steps": [{"text": " Book "}, {"text": " "}, {"text": "Course"}]})["id"]
g.set_current(goal, 4)
g.update(goal, {"deadline": "2026-07-01", "category": "Learning"})
g.add_step(goal, " Project ")
g.add_step(goal, "Smaller", first=True)
g.update(goal, {"why": " For work "})
g.toggle_step(goal, g.get(goal)["steps"][0]["id"])
g.move_step(goal, g.get(goal)["steps"][2]["id"], -2)
out = {"text": [schedule_text(s) for s in data], "reminders": db.reminders.all(), "habits": db.habits.all(), "goals": db.goals.all()}
''');
      expect(samples.map(scheduleText), theirs['text']);

      final r = RemindersController(db), h = habits(), g = goals();
      final water = await r.add(' Drink water ', minutes: 45);
      await r.add('Walk', mode: daily, time: '7:5', days: [4, 2, 2]);
      final changed = await r.add('Read');
      await r.update('${changed['id']}', 'Read more', mode: daily, time: '21:00');
      await r.setEnabled('${water['id']}', false);
      final read = '${(await h.add(' Read ', goal: ' 20 pages ', duration: 4, unit: 'Weeks'))['id']}';
      for (final day in [12, 14, 15, 13, 12]) {
        await h.toggleCheckin(read, DateTime(2026, 6, day));
      }
      await h.update(read, name: 'Read more', goal: '', duration: 30, unit: 'Days');
      final again = '${(await h.add('Again'))['id']}';
      await h.toggleCheckin(again, DateTime(2026, 6));
      await h.skipToday(again);
      await h.update(again, days: [4, 0], timeOfDay: 'evening', reminderTime: '7:5');
      await h.update(again, days: [0, 1, 4]);
      final goal = await g.add({
        'title': ' Learn ',
        'category': 'Nope',
        'target': 10,
        'steps': [
          {'text': ' Book '},
          {'text': ' '},
          {'text': 'Course'},
        ],
      });
      final id = '${goal['id']}';
      String step(int i) => '${stepsOf(g.get(id)!)[i]['id']}';
      await g.setCurrent(id, 4);
      await g.update(id, {'deadline': '2026-07-01', 'category': 'Learning'});
      await g.addStep(id, ' Project ');
      await g.addStep(id, 'Smaller', first: true);
      await g.update(id, {'why': ' For work '});
      await g.setStep(id, step(0), done: true);
      await g.moveStep(id, step(2), -2);

      dynamic comparable(dynamic value) => switch (value) {
        Map() => {
          for (final e in value.entries)
            if (e.key != 'user_id' && e.key != 'updated_at')
              e.key: const {'marked_at', 'step_done_at'}.contains(e.key)
                  ? (e.value as Map).length
                  : const {'id', 'created_at', 'last_triggered', 'progressed_at'}.contains(e.key)
                  ? (e.value is String && e.value != '')
                  : comparable(e.value),
        },
        List() => value.map(comparable).toList(),
        _ => value,
      };
      List<dynamic> sorted(dynamic records) =>
          (comparable(records) as List)..sort((a, b) => jsonEncode(a).length.compareTo(jsonEncode(b).length));
      for (final (name, ours) in [
        ('reminders', db.reminders.all()),
        ('habits', db.habits.all()),
        ('goals', db.goals.all()),
      ]) {
        expect(sorted(ours), unorderedEquals(sorted(theirs[name])), reason: name);
      }
    }, skip: !hasDesktop);
  });

  test('checking in: past days yes, future days no, twice is undo', () async {
    final h = habits(), id = '${(await h.add('Walk'))['id']}';
    expect(await h.toggleCheckin(id, addDays(today, 1)), isNull);
    expect(await h.toggleCheckin(id, addDays(today, -3)), isTrue);
    expect(h.get(id)!['start_date'], iso(-3));
    expect(await h.toggleCheckin(id, addDays(today, -3)), isFalse);
    expect(await h.toggleCheckin(id), isTrue);
    expect(h.get(id)!['checkins'], [iso(0)]);
    expect(h.recentDays().map(dateKey), [for (var i = -6; i <= 0; i++) iso(i)]);
  });

  test('skips keep a streak, are limited, and give way to a check-in', () async {
    var now = today;
    final h = HabitsController(db, now: () => now), id = '${(await h.add('Walk', days: [0, 1]))['id']}';
    HabitStats stats() => h.stats(h.get(id)!);
    expect(await h.toggleCheckin(id), isTrue);
    now = addDays(today, 1);
    expect([stats().skipsLeft, await h.skipToday(id), stats().currentStreak, stats().skipsLeft], [2, true, 1, 1]);
    expect(await h.skipToday(id), isFalse, reason: 'already skipped');
    expect(await h.toggleCheckin(id), isTrue);
    expect([h.get(id)!['skips'], stats().currentStreak, stats().skipsLeft], [isEmpty, 2, 2]);
    await h.toggleCheckin(id);
    await h.skipToday(id);
    now = addDays(today, 2);
    expect([stats().status, await h.skipToday(id)], [HabitStatus.off, false], reason: 'Wednesday isn\'t planned');
    now = addDays(today, 7);
    await h.skipToday(id);
    now = addDays(today, 8);
    expect([await h.skipToday(id), stats().currentStreak], [false, 1], reason: 'two a month for two days a week');
    await h.undoSkip(id);
    now = addDays(today, 22);
    expect(stats().skipsLeft, 2);
  });

  test('a weekday added later never turns past days into missed ones', () async {
    var now = today;
    final h = HabitsController(db, now: () => now), id = '${(await h.add('Gym', days: [0, 2, 4]))['id']}';
    for (final day in [15, 17, 19, 22]) {
      now = DateTime(2026, 6, day);
      await h.toggleCheckin(id);
    }
    expect(h.stats(h.get(id)!).currentStreak, 4);
    await h.update(id, days: const []);
    expect(
      [h.get(id)!['days_from'], h.stats(h.get(id)!).currentStreak],
      [
        {'1': '2026-06-22', '3': '2026-06-22', '5': '2026-06-22', '6': '2026-06-22'},
        4,
      ],
    );
    now = DateTime(2026, 6, 24);
    expect(h.stats(h.get(id)!).statusLabel, 'Missed yesterday');
  });

  test('late in the evening a long streak that is still open stands out', () async {
    Json habit(int days) => {
      'checkins': [for (var i = days; i > 0; i--) iso(-i)],
    };
    bool tonight(int days, int hour) {
      final h = HabitsController(db, now: () => today.add(Duration(hours: hour)));
      return h.endsTonight(h.stats(habit(days)));
    }

    expect([tonight(12, 20), tonight(12, 19), tonight(6, 21)], [true, false, false]);
  });

  test('a slip of the finger is undone without a question', () {
    final days = [for (var i = 9; i >= 0; i--) iso(-i)];
    Json marked(Duration ago) => {
      'checkins': days,
      'marked_at': {iso(0): DateTime.now().subtract(ago).toIso8601String()},
    };
    expect(undoStakes(marked(const Duration(seconds: 20)), today, today), isNull);
    expect(undoStakes(marked(const Duration(minutes: 2)), today, today)?.after, 0);
    final goal = {
      'steps': [
        for (var i = 0; i < 10; i++) {'id': '$i', 'done': i < 8},
      ],
      'step_done_at': {'0': nowIso()},
    };
    expect(untickStakes(goal, '0', today), isNull);
    expect(untickStakes(goal, '1', today)?.after, 70);
  });

  test('two phones check in the same habit while offline, and no day is lost', () async {
    final remote = MemoryRemote(), phones = <AppDatabase>[];
    for (var i = 0; i < 2; i++) {
      final phone = await signedInPhone(openRemote: remote.open);
      phone.sync.configure('mongodb://simulated');
      phones.add(phone);
    }
    final [a, b] = phones;
    HabitsController on(AppDatabase phone) => HabitsController(phone, now: () => today);
    final id = '${(await on(a).add('Read'))['id']}';
    await a.sync.syncNow();
    await b.sync.syncNow();
    await on(a).toggleCheckin(id, addDays(today, -1));
    await on(b).toggleCheckin(id);
    await on(b).update(id, name: 'Read more');
    for (final phone in [b, a, b]) {
      expect(await phone.sync.syncNow(), isNull);
    }
    for (final phone in phones) {
      expect(
        [phone.habits.get(id)!['checkins'], phone.habits.get(id)!['name']],
        [
          [iso(-1), iso(0)],
          'Read more',
        ],
      );
      phone.sync.dispose();
    }
  });

  test('wrong input is refused with words for the user', () async {
    Matcher says(String text) => throwsA(isA<FormatException>().having((e) => e.message, 'message', text));
    final r = RemindersController(db);
    await expectLater(r.add('  '), says('Enter what to be reminded about.'));
    await expectLater(r.add('x', minutes: null), says('Enter the interval in minutes.'));
    for (final minutes in [0, 1441]) {
      await expectLater(r.add('x', minutes: minutes), says('The interval must be between 1 and 1440 minutes.'));
    }
    await expectLater(r.add('x', mode: daily, time: '24:00'), says('Enter a time as HH:MM.'));
    await expectLater(habits().add(' '), says('Give the habit a name.'));
    await expectLater(goals().add({}), says('Give the goal a title.'));
    expect([...db.reminders.all(), ...db.habits.all(), ...db.goals.all()], isEmpty);
  });

  test('an edit keeps what another device changed, and fields this app doesn\'t know', () async {
    final h = habits(), id = '${(await h.add('Walk', goal: 'Health'))['id']}';
    await db.habits.save({...h.get(id)!, 'goal': 'From the PC', 'colour': 'red'});
    await h.update(id, name: 'Walk more');
    expect(h.get(id), containsPair('goal', 'From the PC'));
    expect(h.get(id), containsPair('colour', 'red'));
  });

  test('deleted ones go to Recently deleted and come back', () async {
    final r = RemindersController(db), h = habits(), g = goals();
    final reminder = await r.add('Water'), habit = await h.add('Walk'), goal = await g.add({'title': 'Learn'});
    await r.delete('${reminder['id']}');
    await h.delete('${habit['id']}');
    await g.delete('${goal['id']}');
    expect(db.trash.all().map((t) => t['label']), unorderedEquals(['Water', 'Walk', 'Learn']));
    await r.undoDelete('${reminder['id']}');
    await h.undoDelete('${habit['id']}');
    await g.undoDelete('${goal['id']}');
    expect([r.all().single['text'], h.habits().single['name'], g.goals().single['title']], ['Water', 'Walk', 'Learn']);
    expect(db.trash.all(), isEmpty);
  });

  test('removed steps can be put back in their place', () async {
    final g = goals();
    final goal = await g.add({
      'title': 'Learn',
      'steps': [
        for (final t in ['a', 'b', 'c']) {'text': t},
      ],
    });
    final id = '${goal['id']}', b = stepsOf(goal)[1];
    expect(await g.removeStep(id, '${b['id']}'), isTrue);
    expect(await g.insertStep(id, 1, b), isTrue);
    expect(await g.insertStep(id, 1, b), isFalse);
    expect(stepsOf(g.get(id)!).map((s) => s['text']), ['a', 'b', 'c']);
  });

  test('a check-in logs work, adds to a target and can be taken back', () async {
    final now = today.add(const Duration(hours: 15));
    wallClock = () => now;
    addTearDown(() => wallClock = DateTime.now);
    final g = goals(), plain = '${(await g.add({'title': 'Write more'}))['id']}';
    final first = (await g.checkIn(plain, note: '  ', amount: 5))!;
    expect(first, {'id': first['id'], 'at': now.toIso8601String(), 'note': ''});
    expect(g.get(plain)!['progressed_at'], first['at']);
    expect(toDouble(g.get(plain)!['current']), 0);
    expect(g.get(plain)!['check_ins'], [first]);
    expect(await g.checkIn('missing'), isNull);

    final target =
        '${(await g.add({
          'title': 'Run 100 km',
          'target': 100,
          'current': 10,
          'steps': [
            {'text': 'Shoes'},
          ],
        }))['id']}';
    final run = (await g.checkIn(target, note: ' Easy 5 km ', amount: 5))!;
    expect([run['note'], run['amount'], toDouble(g.get(target)!['current'])], ['Easy 5 km', 5, 15]);
    await expectLater(g.checkIn(target, note: 'Rest day'), throwsA(isA<AlreadyCheckedIn>()));
    wallClock = () => now.subtract(const Duration(days: 1));
    final rest = (await g.checkIn(target, note: 'Rest day'))!;
    wallClock = () => now;
    expect([rest.containsKey('amount'), toDouble(g.get(target)!['current'])], [false, 15]);

    await g.update(target, {'title': 'Run 120 km', 'target': 120});
    await g.setCurrent(target, 20);
    final step = '${stepsOf(g.get(target)!).first['id']}';
    await g.setStep(target, step, done: true);
    await g.addStep(target, 'Race');
    expect(g.get(target)!['check_ins'], [run, rest]);

    wallClock = () => now.add(const Duration(hours: 1));
    final before = g.get(target)!['progressed_at'];
    expect(await g.removeCheckIn(target, '${run['id']}'), isTrue);
    expect(
      [toDouble(g.get(target)!['current']), g.get(target)!['check_ins'], g.get(target)!['progressed_at']],
      [
        15,
        [rest],
        before,
      ],
    );
    expect(await g.removeCheckIn(target, '${run['id']}'), isFalse);
    expect(await g.insertCheckIn(target, 0, run), isTrue);
    expect(
      [toDouble(g.get(target)!['current']), g.get(target)!['check_ins']],
      [
        20,
        [run, rest],
      ],
    );

    wallClock = () => now.add(const Duration(days: 2));
    final big = (await g.checkIn(target, amount: 40))!;
    await g.setCurrent(target, 10);
    expect(await g.removeCheckIn(target, '${big['id']}'), isTrue);
    expect(toDouble(g.get(target)!['current']), 0);

    for (var i = 0; i < 205; i++) {
      wallClock = () => now.add(Duration(days: i + 1));
      await g.checkIn(plain, note: 'Day $i');
    }
    final items = checkInsOf(g.get(plain)!);
    expect([items.length, items.first['note'], items.last['note']], [maxCheckIns, 'Day 5', 'Day 204']);
  });

  test('check-ins read as days and a weekly summary', () {
    Json at(int offset) => {'id': '$offset', 'at': '${iso(offset)}T09:30:00.000', 'note': ''};
    Json goal(List<int> offsets) => {'check_ins': offsets.map(at).toList()};
    expect(checkInSummary({}, today), 'No check-ins yet');
    expect(checkInSummary(goal([-9, -6, -2, 0]), today), '3 check-ins this week · last today');
    expect(checkInSummary(goal([-1]), today), '1 check-in this week · last yesterday');
    expect(checkInSummary(goal([-30, -12]), today), '0 check-ins this week · last 3 Jun');
    expect(
      [
        for (final d in [0, -1, -4, -200]) checkInDay(at(d), today),
      ],
      ['Today', 'Yesterday', '11 Jun', '27 Nov 2025'],
    );
    expect(
      [
        checkInAmount({'amount': 2.5}),
        checkInAmount({'note': 'x'}),
      ],
      [2.5, 0],
    );
  });
}
