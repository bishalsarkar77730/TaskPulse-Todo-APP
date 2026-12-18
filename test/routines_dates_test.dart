import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/habits.dart';
import 'package:taskpulse/controllers/special_dates.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/sync.dart';
import 'package:taskpulse/pages/habits/routines_card.dart';
import 'package:taskpulse/pages/reminders/special_dates.dart';
import 'package:taskpulse/services/notifications.dart';
import 'package:taskpulse/services/special_reminders.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'support.dart';

void main() {
  group('routines', () {
    late AppDatabase db;
    var now = DateTime(2026, 12, 20, 8);
    HabitsController habits() => HabitsController(db, now: () => now);

    setUp(() async {
      db = await signedInPhone();
      now = DateTime(2026, 12, 20, 8);
    });

    test('routine items are kept apart from habits and grouped by part of day', () async {
      final walk = await habits().add('Walk', timeOfDay: 'morning', routine: true);
      await habits().add('Stretch', timeOfDay: 'morning', routine: true);
      await habits().add('Journal', timeOfDay: 'evening', routine: true);
      await habits().add('Vitamins', routine: true);
      await habits().add('Gym days', routine: true, days: [0]);
      await habits().add('Read');
      expect(habits().get('${walk['id']}')!['routine'], isTrue);
      final board = habits().board();
      expect([...board.left.expand((p) => p.$2), ...board.done, ...board.other].map((h) => h['name']), ['Read']);
      await habits().toggleCheckin('${walk['id']}');
      final groups = habits().routineGroups();
      expect(
        [
          for (final g in groups) (g.title, [for (final h in g.items) '${h['name']}'].join(', '), g.done),
        ],
        [('Morning routine', 'Walk, Stretch', 1), ('Evening routine', 'Journal', 0), ('Routine', 'Vitamins', 0)],
      );
      expect(habits().stats(habits().get('${walk['id']}')!).currentStreak, 1);
    });

    test('editing keeps the routine flag and can switch it off', () async {
      final walk = await habits().add('Walk', routine: true);
      await habits().update('${walk['id']}', name: 'Long walk');
      expect(habits().get('${walk['id']}')!['routine'], isTrue);
      await db.habits.save({...habits().get('${walk['id']}')!, 'from_pc': 1});
      await habits().update('${walk['id']}', routine: false);
      final saved = habits().get('${walk['id']}')!;
      expect((saved['routine'], saved['from_pc'], isRoutine(saved)), (false, 1, false));
    });

    test('part of day', () {
      expect(
        [
          for (final h in [6, 11, 12, 16, 17, 23]) partOfDay(DateTime(2026, 1, 1, h)),
        ],
        ['morning', 'morning', 'afternoon', 'afternoon', 'evening', 'evening'],
      );
    });

    testWidgets('the Today card opens the current part of day and checks items in', (tester) async {
      final db = (await tester.runAsync(() async {
        final db = await signedInPhone();
        final h = HabitsController(db);
        await h.add('Walk', timeOfDay: 'morning', routine: true);
        await h.add('Journal', timeOfDay: 'evening', routine: true);
        return db;
      }))!;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: db),
            Provider<NotificationService>.value(value: NotificationService(db)),
          ],
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(body: RoutinesCard(now: () => DateTime.now().copyWith(hour: 20))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('0 of 2 done'), findsOneWidget);
      expect(find.text('Journal'), findsOneWidget);
      expect(find.text('Walk'), findsNothing);
      await tester.tap(find.text('Morning routine'));
      await tester.pumpAndSettle();
      expect(find.text('Walk'), findsOneWidget);
      await tester.tap(find.byWidgetPredicate((w) => w is Checkbox && w.semanticLabel == 'Journal'));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pumpAndSettle();
      }
      expect(find.text('1 of 2 done'), findsOneWidget);
    });
  });

  group('birthdays and anniversaries', () {
    late AppDatabase db;
    var now = DateTime(2026, 12, 18, 10);
    SpecialDatesController dates() => SpecialDatesController(db, now: () => now);

    setUp(() async {
      db = await signedInPhone();
      now = DateTime(2026, 12, 18, 10);
    });

    test('saved as a synced setting, keeping unknown entries and fields', () async {
      expect(syncedSettings, containsAll([specialDatesKey, specialRemindersKey]));
      await db.setSetting(specialDatesKey, [
        {'id': 'pc', 'name': 'Asha', 'kind': 'anniversary', 'month': 3, 'day': 4, 'year': null, 'note': 'from pc'},
        {'weird': true},
      ]);
      final riya = await dates().save(name: ' Riya ', kind: 'birthday', month: 12, day: 22, year: 1996);
      await dates().save(id: 'pc', name: 'Asha & Ravi', kind: 'anniversary', month: 3, day: 5);
      final stored = db.setting(specialDatesKey) as List;
      expect(stored, hasLength(3));
      expect(stored[0], {
        'id': 'pc',
        'name': 'Asha & Ravi',
        'kind': 'anniversary',
        'month': 3,
        'day': 5,
        'year': null,
        'note': 'from pc',
      });
      expect(stored[1], {'weird': true});
      expect(stored[2], {'id': riya['id'], 'name': 'Riya', 'kind': 'birthday', 'month': 12, 'day': 22, 'year': 1996});
      expect(dates().all().map((e) => e['name']), ['Riya', 'Asha & Ravi']);
      final gone = await dates().delete('pc');
      expect((db.setting(specialDatesKey) as List).length, 2);
      await dates().restore(gone!);
      expect((db.setting(specialDatesKey) as List).length, 3);
    });

    test('coming up: the next three within 30 days, with ages and anniversaries', () async {
      await dates().save(name: 'Riya', kind: 'birthday', month: 12, day: 22, year: 1996);
      await dates().save(name: 'Mom and Dad', kind: 'anniversary', month: 1, day: 2, year: 2001);
      await dates().save(name: 'James', kind: 'birthday', month: 12, day: 18);
      await dates().save(name: 'Sam', kind: 'birthday', month: 12, day: 19);
      await dates().save(name: 'Far', kind: 'birthday', month: 3, day: 1);
      expect(dates().comingUp().map(comingUpText), [
        "James' birthday · Today",
        "Sam's birthday · Tomorrow",
        "Riya's birthday · in 4 days · turns 30",
      ]);
      expect(
        dates().comingUp(limit: 9).map(comingUpText).last,
        "Mom and Dad's anniversary · in 15 days · 26th anniversary",
      );
      expect(dates().on(DateTime(2027, 12, 22)).single['name'], 'Riya');
    });

    test('Feb 29 falls on Feb 28 in other years', () {
      final leap = {'id': 'x', 'name': 'Leap', 'kind': 'birthday', 'month': 2, 'day': 29, 'year': 2000};
      expect(occurrenceIn(leap, 2027), DateTime(2027, 2, 28));
      expect(occurrenceIn(leap, 2028), DateTime(2028, 2, 29));
      expect(nextOccurrence(leap, DateTime(2027, 3, 1)), DateTime(2028, 2, 29));
    });

    test('reminders the day before and on the day, once, behind a switch', () async {
      tzdata.initializeTimeZones();
      final utc = tz.getLocation('Asia/Kolkata');
      await dates().save(name: 'Riya', kind: 'birthday', month: 12, day: 22, year: 1996);
      await dates().save(name: 'Sam', kind: 'anniversary', month: 12, day: 18);
      var plan = SpecialDatesPlan(db, tz.TZDateTime(utc, 2026, 12, 18, 10));
      expect(
        [for (final p in plan.due) (p.title, p.body)],
        [("Sam's anniversary is today", 'Wish them a happy anniversary.')],
      );
      expect(
        [for (final p in plan.later) (p.at.day, p.title, p.body)],
        [(21, "Riya's birthday is tomorrow", 'Turns 30.'), (22, "Riya's birthday is today", 'Turns 30.')],
      );
      await plan.remember(DateTime(2026, 12, 18, 10));
      plan = SpecialDatesPlan(db, tz.TZDateTime(utc, 2026, 12, 18, 11));
      expect(plan.due, isEmpty);
      await dates().setReminders(false);
      plan = SpecialDatesPlan(db, tz.TZDateTime(utc, 2026, 12, 18, 11));
      expect([...plan.due, ...plan.later], isEmpty);
    });

    testWidgets('add one from Reminders, see it, edit and delete it', (tester) async {
      final db = (await tester.runAsync(signedInPhone))!;
      tester.view
        ..physicalSize = const Size(412, 915)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: db,
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(child: Column(children: [SpecialDatesSection(), ComingUpCard()])),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> settle() async {
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pumpAndSettle();
        }
      }

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Riya'), 'Riya');
      await tester.enterText(find.widgetWithText(TextField, '1995'), '1996');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await settle();
      final saved = (db.setting(specialDatesKey) as List).single as Map;
      final today = DateTime.now();
      expect((saved['month'], saved['day'], saved['year']), (today.month, today.day, 1996));
      expect(find.text("Riya's birthday · Today · turns ${today.year - 1996}"), findsOneWidget);

      await tester.tap(find.text("Riya's birthday").first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anniversary'));
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await settle();
      expect((db.setting(specialDatesKey) as List).single['kind'], 'anniversary');

      await tester.tap(find.text("Riya's anniversary").first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await settle();
      expect(db.setting(specialDatesKey), isEmpty);
      expect(find.text('Coming up'), findsNothing);
      expect(dateKey(today), isNotEmpty);
    });
  });
}
