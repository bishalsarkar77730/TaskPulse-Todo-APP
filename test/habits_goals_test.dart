// Habits, goals and reminders must count, word and store things exactly like
// the desktop software. These tests run its own Python code and compare.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/goals.dart';
import 'package:taskpulse/controllers/habits.dart';
import 'package:taskpulse/controllers/reminders.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';

import 'support.dart';

final today = DateTime(2026, 6, 15);
String iso(int offset) => dateKey(addDays(today, offset));

/// Runs [code] in soft/ with `data` (JSON) and returns what it puts in `out`.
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
  final result = await Process.run(python, [script.path, folder.path, Directory('../soft').absolute.path],
      environment: {'PYTHONUTF8': '1', 'QT_QPA_PLATFORM': 'offscreen'}, stdoutEncoding: utf8, stderrEncoding: utf8);
  final output = File('${folder.path}/out.json');
  if (!output.existsSync()) throw StateError('The desktop code failed:\n${result.stdout}\n${result.stderr}');
  expect(input.existsSync(), isTrue);
  return jsonDecode(output.readAsStringSync());
}

List<Json> randomHabits(Random random) {
  T pick<T>(List<T> options) => options[random.nextInt(options.length)];
  return [
    for (var i = 0; i < 300; i++)
      {
        'id': '$i',
        'name': 'Habit $i',
        'start_date': pick([iso(-random.nextInt(60)), iso(-random.nextInt(5)), iso(3), '', 'nonsense', null]),
        if (random.nextInt(9) > 0) 'duration': pick([1, 4, 30, 365, 0, '12', 2.0, null, 'x']),
        if (random.nextInt(9) > 0) 'unit': pick(['Days', 'Weeks', 'Months', 'Years']),
        if (random.nextInt(9) > 0)
          'checkins': [
            for (var d = -random.nextInt(50); d <= 2; d++)
              if (random.nextInt(10) < i % 11) pick([iso(d), iso(d), '${iso(d)}T08:00:00']),
            if (random.nextInt(9) == 0) ...['2026-02-31', '', 'x'],
          ],
        'created_at': '2026-05-01T00:00:${'${i % 60}'.padLeft(2, '0')}.${'$i'.padLeft(6, '0')}',
      }
  ];
}

List<Json> randomGoals(Random random) {
  T pick<T>(List<T> options) => options[random.nextInt(options.length)];
  return [
    for (var i = 0; i < 300; i++)
      {
        'id': '$i',
        'title': '${pick(['Learn', 'run', 'Save', 'read'])}$i',
        'description': pick(['', 'for Work', null]),
        'category': pick([...goalCategories, '', null]),
        'deadline': pick([iso(random.nextInt(60) - 20), iso(random.nextInt(9) - 1), '', null, 'soon', '2026-02-31']),
        'target': pick([0, 0.0, null, 100, 12.5, '40', 12400]),
        'current': pick([0, 5, 12.5, 100.0, 20000, null, '7']),
        'steps': [
          for (var s = 0; s < random.nextInt(4); s++) {'id': '$s', 'text': 'Step', 'done': random.nextBool()}
        ],
        'created_at': '2026-05-01T00:00:00.${'$i'.padLeft(6, '0')}',
      }
  ];
}

void main() {
  final habitList = randomHabits(Random(5)), goalList = randomGoals(Random(6));
  late AppDatabase db;
  setUp(() async => db = await signedInPhone());

  HabitsController habits() => HabitsController(db, now: () => today.add(const Duration(hours: 15)));
  GoalsController goals() => GoalsController(db, now: () => today.add(const Duration(hours: 15)));

  group('compared with the software', () {
    test('habit statistics', () async {
      final theirs = await runPython(habitList, '''
from dataclasses import asdict
from taskpulse.controllers.habits import HabitsController, habit_stats
class Habits:
    def all(self): return data
    def get(self, id): return next(h for h in data if h["id"] == id)
class Db: habits = Habits()
controller = HabitsController(Db(), today=lambda: today)
activity = lambda **k: {d.isoformat(): n for d, n in controller.activity(**k).items()}
out = {"stats": [asdict(habit_stats(h, today)) for h in data], "summary": controller.summary(),
       "order": [h["id"] for h in controller.habits()],
       "activity": activity(weeks=52), "one": activity(habit_id="7", weeks=20)}
''');
      const names = {'done_today': HabitStatus.doneToday, 'new': HabitStatus.fresh, 'on_track': HabitStatus.onTrack};
      for (final (i, habit) in habitList.indexed) {
        final s = habitStats(habit, today), t = theirs['stats'][i] as Json;
        expect([
          s.currentStreak, s.bestStreak, s.total, s.targetDays, s.missed, s.dayNumber, s.checkedToday, //
          s.status, s.statusLabel, s.progress, s.completionRate, s.rate30,
        ], [
          t['current_streak'], t['best_streak'], t['total'], t['target_days'], t['missed'], t['day_number'],
          t['checked_today'], names[t['status']] ?? HabitStatus.values.byName(t['status'] as String), //
          t['status_label'], t['progress'], t['completion_rate'], t['rate_30'],
        ], reason: jsonEncode(habit));
      }
      for (final habit in habitList) {
        await db.habits.save(Json.from(habit));
      }
      final s = habits().summary(), t = theirs['summary'] as Json;
      expect([s.count, s.doneToday, s.bestStreak, s.totalCheckins, s.lapsed],
          [t['count'], t['done_today'], t['best_current_streak'], t['total_checkins'], t['lapsed']]);
      expect(s.rate30, closeTo(t['rate_30'] as double, 1e-9));
      expect({for (final e in habits().activity().entries) dateKey(e.key): e.value}, theirs['activity']);
      expect({for (final e in habits().activity(habitId: '7', weeks: 20).entries) dateKey(e.key): e.value}, theirs['one']);
    }, skip: !hasDesktop);

    test('goal progress, deadlines, filters and order', () async {
      final theirs = await runPython(goalList, '''
from dataclasses import asdict
from taskpulse.controllers.goals import *
class Goals:
    def all(self): return list(data)
class Db: goals = Goals()
controller = GoalsController(Db(), today=lambda: today)
out = {"goals": [[progress(g), is_complete(g), progress_text(g), asdict(deadline_status(g, today))] for g in data],
       "summary": controller.summary(),
       "lists": {f"{f}/{s}": [g["id"] for g in controller.goals(f, sort=s)] for f in FILTERS for s in SORTS},
       "health": [g["id"] for g in controller.goals(category="Other", query="WORK")]}
''');
      for (final (i, goal) in goalList.indexed) {
        final status = deadlineStatus(goal, today), t = theirs['goals'][i] as List;
        expect([goalProgress(goal), isComplete(goal), progressText(goal), status.kind.name, status.days, status.label],
            [t[0], t[1], t[2], t[3]['kind'], t[3]['days'], t[3]['label']],
            reason: jsonEncode(goal));
        await db.goals.save(Json.from(goal));
      }
      final s = goals().summary(), t = theirs['summary'] as Json;
      expect([s.count, s.completed, s.active, s.overdue], [t['count'], t['completed'], t['active'], t['overdue']]);
      expect(s.averageProgress, closeTo(t['average_progress'] as double, 1e-9));

      // Equal goals have no agreed order, so compare what they are ordered by.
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
      expect(goals().goals(category: 'Other', query: 'WORK').map((g) => g['id']), theirs['health']);
    }, skip: !hasDesktop);

    test('reminder wording and what gets stored', () async {
      final samples = <Json>[
        for (final n in [1, 2, 20, 45, 60, 90, 120, 1440, '30', 12.0, 'x', null]) {'mode': 'interval', 'interval': n},
        {'mode': 'interval'},
        {},
        for (final time in ['00:05', '9:00', '12:00', '23:59', '25:00', 'x', ''])
          for (final days in [null, [], [0, 1, 2, 3, 4], [5, 6], [6, 2, 2, 9, 'x'], [0, 1, 2, 3, 4, 5, 6]])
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
h.restart(again)
g = GoalsController(db, today=lambda: today)
goal = g.add({"title": " Learn ", "category": "Nope", "target": 10, "steps": [{"text": " Book "}, {"text": " "}, {"text": "Course"}]})["id"]
g.set_current(goal, 4)
g.update(goal, {"deadline": "2026-07-01", "category": "Learning"})
g.add_step(goal, " Project ")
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
      await h.restart(again);
      final goal = await g.add({
        'title': ' Learn ',
        'category': 'Nope',
        'target': 10,
        'steps': [{'text': ' Book '}, {'text': ' '}, {'text': 'Course'}],
      });
      final id = '${goal['id']}';
      String step(int i) => '${stepsOf(g.get(id)!)[i]['id']}';
      await g.setCurrent(id, 4);
      await g.update(id, {'deadline': '2026-07-01', 'category': 'Learning'});
      await g.addStep(id, ' Project ');
      await g.setStep(id, step(0), done: true);
      await g.moveStep(id, step(2), -2);

      // Everything but ids and moments, which must exist and have the same type.
      dynamic comparable(dynamic value) => switch (value) {
            Map() => {
                for (final e in value.entries)
                  if (e.key != 'user_id' && e.key != 'updated_at')
                    e.key: const {'id', 'created_at', 'last_triggered'}.contains(e.key)
                        ? (e.value is String && e.value != '')
                        : comparable(e.value)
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
    final goal = await g.add({'title': 'Learn', 'steps': [for (final t in ['a', 'b', 'c']) {'text': t}]});
    final id = '${goal['id']}', b = stepsOf(goal)[1];
    expect(await g.removeStep(id, '${b['id']}'), isTrue);
    expect(await g.insertStep(id, 1, b), isTrue);
    expect(await g.insertStep(id, 1, b), isFalse);
    expect(stepsOf(g.get(id)!).map((s) => s['text']), ['a', 'b', 'c']);
  });
}
