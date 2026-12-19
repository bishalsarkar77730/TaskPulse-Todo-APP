import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/goals.dart';
import 'package:taskpulse/controllers/habits.dart';
import 'package:taskpulse/controllers/plant.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/widgets/plant.dart';

import 'support.dart';

final today = DateTime(2026, 6, 15);
String iso(int offset) => dateKey(addDays(today, offset));

Json habitFrom(String history, {List<int> days = const [], String? plant}) {
  final marks = history.split('');
  final start = -marks.length;
  return {
    'id': 'h',
    'name': 'Walk',
    'days': days,
    'start_date': iso(start),
    'checkins': [
      for (final (i, m) in marks.indexed)
        if (m == 'D') iso(start + i),
    ],
    'skips': [
      for (final (i, m) in marks.indexed)
        if (m == 'S') iso(start + i),
    ],
    'plant': ?plant,
  };
}

String expand(String history) =>
    history.replaceAllMapped(RegExp(r'D×(\d+)'), (m) => 'D' * int.parse(m[1]!)).replaceAll(RegExp(r'[^DSM]'), '');

void main() {
  group('shared test vectors', () {
    for (final (history, g, h, stage) in const [
      ('', 0, 4, 0),
      ('D', 1, 4, 1),
      ('DDD', 3, 4, 2),
      ('D×7', 7, 4, 3),
      ('DDDM', 3, 3, 2),
      ('DDDMMM', 3, 1, 2),
      ('DDDMMMM', 1, 0, 1),
      ('DDDMMMMM', 0, 0, 0),
      ('DDDMMMMMD', 1, 1, 1),
      ('D×30, then S', 30, 4, 5),
      ('D×10, M, D', 11, 4, 3),
    ]) {
      test(history.isEmpty ? '(nothing)' : history, () {
        final plant = habitPlant(habitFrom(expand(history), plant: 'oak'), today);
        expect([plant.growth, plant.health, plant.stage], [g, h, stage]);
      });
    }

    test('goals with no target and no steps', () {
      final quiet = goalPlant({'title': 'Write', 'created_at': '${iso(-20)}T09:00:00'}, today);
      expect(quiet.health, 0);
      final some = goalPlant({
        'title': 'Write',
        'created_at': '${iso(-40)}T09:00:00',
        'check_ins': [
          for (final d in [-20, -12, -12, -9, -5, -3]) {'id': '$d', 'at': '${iso(d)}T10:00:00', 'note': ''},
        ],
      }, today);
      expect([some.stage, some.health], [2, 3]);
    });
  });

  test('stages follow the thresholds', () {
    expect([for (final g in [0, 1, 2, 3, 6, 7, 13, 14, 29, 30, 59, 60, 99, 100, 500]) plantStage(g)], [
      0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, //
    ]);
  });

  test('a pending today is not a miss, and a check-in today is recovery', () {
    final pending = habitPlant(habitFrom('DDDM'), today);
    expect([pending.health, pending.recovering, pending.missed], [3, false, 1]);
    expect(pending.caption, 'Doing fine · check in soon');
    final done = habitPlant({
      ...habitFrom('DDDM'),
      'checkins': [...habitFrom('DDDM')['checkins'] as List, iso(0)],
    }, today);
    expect([done.health, done.recovering, done.growth], [4, true, 4]);
    expect(done.caption, 'Recovering · keep going');
    final low = habitPlant(habitFrom('DDDMMMMMD'), today);
    expect([low.recovering, low.caption], [true, 'Recovering · keep going']);
  });

  test('captions and labels say the state in words', () {
    final thriving = habitPlant(habitFrom('D' * 14, plant: 'oak'), today);
    expect(thriving.caption, 'Growing well · young oak');
    expect(thriving.label, 'Oak: young oak, thriving');
    expect(habitPlant(habitFrom('DDDMM'), today).caption, 'Thirsty · 2 missed days');
    expect(habitPlant(habitFrom('DDDMMM'), today).caption, 'Wilting · 3 missed days');
    expect(habitPlant(habitFrom('DDDMMMM'), today).caption, 'Rotting · one check-in starts the recovery');
    final goal = {'title': 'Write', 'created_at': '${iso(-6)}T09:00:00'};
    expect(goalPlant(goal, today).caption, 'Thirsty · it\'s been 6 days');
    expect(goalPlant({...goal, 'created_at': '${iso(-9)}T09:00:00'}, today).caption, 'Wilting · 9 days without you');
    expect(goalPlant({...goal, 'deadline': iso(-1)}, today).caption, 'Rotting · the date has passed');
    expect(goalPlant({...goal, 'deadline': iso(-1)}, today).stateLabel, 'Rotting');
  });

  test('species defaults', () {
    expect(habitSpecies({'days': <int>[]}), Species.sunflower);
    expect(habitSpecies({'days': [0, 2, 4]}), Species.cactus);
    expect(habitSpecies({'days': [0]}), Species.cactus);
    expect(habitSpecies({'days': [0, 1, 2, 3, 4]}), Species.oak);
    expect(habitSpecies({'days': <int>[], 'plant': 'bonsai'}), Species.bonsai);
    expect(habitSpecies({'days': <int>[], 'plant': 'tulip'}), Species.sunflower);
    expect(goalSpecies({'title': 'Run 10 km', 'category': 'Health'}), Species.oak);
    expect(goalSpecies({'title': 'Anything', 'category': 'Finance'}), Species.mango);
    expect(goalSpecies({'title': 'Emergency fund', 'category': 'Personal'}), Species.mango);
    expect(goalSpecies({'title': 'Save for a bike', 'category': 'Other'}), Species.mango);
    expect(goalSpecies({'title': 'Saving ₹50,000', 'category': 'Other'}), Species.mango);
    expect(goalSpecies({'title': 'Read Fundamentals of physics', 'category': 'Learning'}), Species.oak);
    expect(goalSpecies({'title': 'Save money', 'plant': 'bonsai'}), Species.bonsai);
  });

  test('the hardy cactus loses health only on a second miss in a row', () {
    final normal = habitPlant(habitFrom('DDDMDM', plant: 'oak'), today);
    final hardy = habitPlant(habitFrom('DDDMDM', plant: 'cactus'), today);
    expect([normal.health, hardy.health], [3, 4]);
    final run = habitPlant(habitFrom('DDDMMM', plant: 'cactus'), today);
    expect([run.health, run.growth], [2, 3]);
    final long = habitPlant(habitFrom('DDDMMMMM', plant: 'cactus'), today);
    expect([long.health, long.growth], [0, 1]);
    final skipped = habitPlant(habitFrom('DDDMSM', plant: 'cactus'), today);
    expect(skipped.health, 3, reason: 'a skip is not a scheduled day for the run');
    final weekly = habitFrom('', days: [0]);
    expect(habitPlant(weekly, today).species, Species.cactus);
    expect([for (final d in [0, 3, 4, 6, 7, 11, 12, 20, 21]) goalHealth(d, hardy: true)], [4, 4, 3, 3, 2, 2, 1, 1, 0]);
    expect([for (final d in [0, 2, 3, 4, 5, 7, 8, 13, 14]) goalHealth(d)], [4, 4, 3, 3, 2, 2, 1, 1, 0]);
  });

  test('a comeback is a return to full health after wilting', () {
    final back = habitPlant({
      ...habitFrom('DDDMMMDD'),
      'checkins': [...habitFrom('DDDMMMDD')['checkins'] as List, iso(0)],
    }, today);
    expect([back.health, back.comeback], [4, true]);
    expect(habitPlant(habitFrom('DDDMMMDDDD'), today).comeback, isFalse, reason: 'only on the day it happens');
    final goal = {
      'title': 'Write',
      'created_at': '${iso(-30)}T09:00:00',
      'check_ins': [
        {'id': 'a', 'at': '${iso(-10)}T10:00:00', 'note': ''},
        {'id': 'b', 'at': '${iso(0)}T10:00:00', 'note': ''},
      ],
    };
    final plant = goalPlant(goal, today);
    expect([plant.health, plant.recovering, plant.comeback], [4, true, true]);
    final first = {
      'title': 'Write',
      'created_at': '${iso(-30)}T09:00:00',
      'check_ins': [
        {'id': 'b', 'at': '${iso(0)}T10:00:00', 'note': ''},
      ],
    };
    expect(goalPlant(first, today).comeback, isFalse, reason: 'a first check-in is a start, not a comeback');
  });

  test('a goal grows with its progress and bears fruit when reached', () {
    Json goal(num current, {String? deadline}) => {
      'title': 'Run 100 km',
      'target': 100,
      'current': current,
      'created_at': '${iso(-1)}T09:00:00',
      'deadline': ?deadline,
    };
    expect([for (final c in [0, 14, 15, 42.86, 50, 99]) goalPlant(goal(c), today).stage], [0, 0, 1, 3, 3, 6]);
    final done = goalPlant(goal(100, deadline: iso(-5)), today);
    expect([done.stage, done.health, done.completed, done.caption], [7, 4, true, 'Bearing fruit · goal reached']);
    final steps = goalPlant({
      'title': 'Learn',
      'steps': [
        for (var i = 0; i < 7; i++) {'id': '$i', 'text': '$i', 'done': i < 3},
      ],
    }, today);
    expect(steps.stage, 3);
  });

  group('one check-in a day', () {
    late AppDatabase db;
    setUp(() async => db = await signedInPhone());
    tearDown(() => wallClock = DateTime.now);

    test('a second check-in on the same day is refused', () async {
      final now = today.add(const Duration(hours: 9));
      wallClock = () => now;
      final g = GoalsController(db, now: () => now);
      final id = '${(await g.add({'title': 'Run', 'target': 100, 'current': 0}))['id']}';
      final first = (await g.checkIn(id, note: 'Easy', amount: 5))!;
      wallClock = () => now.add(const Duration(hours: 10));
      await expectLater(g.checkIn(id, amount: 5), throwsA(isA<AlreadyCheckedIn>()));
      expect([checkInsOf(g.get(id)!).length, toDouble(g.get(id)!['current'])], [1, 5]);
      expect(todaysCheckIn(g.get(id)!, today)!['id'], first['id']);
      wallClock = () => now.add(const Duration(days: 1));
      expect(await g.checkIn(id), isNotNull);
      expect(checkInsOf(g.get(id)!).length, 2);
    });

    test('today\'s check-in can be edited and undone', () async {
      final now = today.add(const Duration(hours: 9));
      wallClock = () => now;
      final g = GoalsController(db, now: () => now);
      final id = '${(await g.add({'title': 'Run', 'target': 100, 'current': 10}))['id']}';
      final entry = (await g.checkIn(id, note: 'Easy', amount: 5))!;
      expect(toDouble(g.get(id)!['current']), 15);
      final edited = (await g.editCheckIn(id, '${entry['id']}', note: ' Long run ', amount: 12))!;
      expect([edited['note'], edited['amount'], toDouble(g.get(id)!['current'])], ['Long run', 12, 22]);
      await g.setCurrent(id, 4);
      await g.editCheckIn(id, '${entry['id']}', amount: 0);
      expect([toDouble(g.get(id)!['current']), checkInsOf(g.get(id)!).single.containsKey('amount')], [0, false]);
      expect(await g.removeCheckIn(id, '${entry['id']}'), isTrue);
      expect(todaysCheckIn(g.get(id)!, today), isNull);
      expect(await g.checkIn(id, note: 'Again'), isNotNull);
    });

    test('legacy duplicates stay, and counts are days', () async {
      final g = GoalsController(db, now: () => today);
      final goal = await g.add({'title': 'Write'});
      final id = '${goal['id']}';
      await db.goals.save(
        g.get(id)!
          ..['check_ins'] = [
            for (final (i, d) in [-2, -2, 0, 0].indexed) {'id': '$i', 'at': '${iso(d)}T1$i:00:00', 'note': 'n$i'},
          ],
      );
      expect(checkInSummary(g.get(id)!, today), '2 check-ins this week · last today');
      expect(checkInsOf(g.get(id)!).length, 4);
      expect(todaysCheckIn(g.get(id)!, today)!['id'], '3');
      expect(goalCheckInDays(g.get(id)!).length, 2);
    });

    test('the letter stays sealed until the goal is reached, and is opened once', () async {
      final g = GoalsController(db, now: () => today);
      final id =
          '${(await g.add({'title': 'Run', 'target': 10, 'current': 0, 'letter': ' Dear me ', 'plant': 'bonsai'}))['id']}';
      final goal = g.get(id)!;
      expect([goal['letter'], goal['plant'], letterSealed(goal), letterWaiting(goal)], ['Dear me', 'bonsai', true, false]);
      expect(letterWritten(goal), isNotNull);
      expect(await g.openLetter(id), isFalse);
      await g.setCurrent(id, 10);
      expect([letterSealed(g.get(id)!), letterWaiting(g.get(id)!)], [false, true]);
      expect(await g.openLetter(id), isTrue);
      final opened = g.get(id)!['letter_opened_at'];
      expect(opened, isNotNull);
      expect(await g.openLetter(id), isFalse);
      expect(g.get(id)!['letter_opened_at'], opened);
    });

    test('the new fields round-trip, and unknown fields are kept', () async {
      final g = GoalsController(db, now: () => today), h = HabitsController(db, now: () => today);
      final id = '${(await g.add({'title': 'Run', 'why': 'Health'}))['id']}';
      await db.goals.save(g.get(id)!..['from_the_future'] = {'x': 1});
      await g.update(id, {'plant': 'cactus', 'letter': 'Hi', 'why': 'Strong'});
      await g.update(id, {'plant': 'tulip'});
      final goal = g.get(id)!;
      expect([goal['plant'], goal['letter'], goal['why'], goal['from_the_future']], [
        '',
        'Hi',
        'Strong',
        {'x': 1},
      ]);
      final habit = await h.add('Walk', plant: 'mango');
      await db.habits.save(h.get('${habit['id']}')!..['from_the_future'] = 2);
      await h.update('${habit['id']}', name: 'Walk more');
      expect([h.get('${habit['id']}')!['plant'], h.get('${habit['id']}')!['from_the_future']], ['mango', 2]);
      await h.update('${habit['id']}', plant: '');
      expect(habitSpecies(h.get('${habit['id']}')!), Species.sunflower);
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets('every species, stage and mood paints (${brightness.name})', (tester) async {
      for (final species in Species.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(brightness),
            home: Wrap(
              children: [
                for (var stage = 0; stage < 8; stage++)
                  for (var health = 0; health < 5; health++) ...[
                    SmallPlant(PlantState(species: species, stage: stage, health: health, recovering: health == 2), size: 40),
                    if (stage.isEven) PlantView(PlantState(species: species, stage: stage, health: health), size: 90),
                  ],
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel(RegExp('^${speciesNames[species]}: ')), findsWidgets);
      }
    });
  }

  testWidgets('the big plant waters, grows and settles, and stays still without motion', (tester) async {
    Widget host(PlantState plant, {bool still = false}) => MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Center(child: PlantView(plant, size: 160)),
      ),
    );
    const before = PlantState(species: Species.oak, stage: 2, health: 3, waterings: 3);
    const after = PlantState(species: Species.oak, stage: 3, health: 4, waterings: 4, recovering: true);
    await tester.pumpWidget(host(before));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(after));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(host(after, still: true));
    await tester.pumpWidget(host(before, still: true));
    expect(await tester.pumpAndSettle(), lessThanOrEqualTo(3), reason: 'no motion, nothing keeps running');
    const low = PlantState(species: Species.sunflower, stage: 5, health: 1);
    await tester.pumpWidget(host(low));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Sunflower: bud, wilting'), findsOneWidget);
  });
}
