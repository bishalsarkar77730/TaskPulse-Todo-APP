import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/tasks.dart';
import 'package:taskpulse/controllers/weekly_review.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/sync.dart';
import 'package:taskpulse/pages/today/weekly_review_page.dart';

import 'support.dart';

Json _task(String text, {bool done = false}) => {...newTask(text), 'completed': done};

void main() {
  group('weeks', () {
    test('ISO week keys', () {
      for (final (day, week) in [
        (DateTime(2026, 12, 14), '2026-W51'),
        (DateTime(2026, 12, 20, 23, 59), '2026-W51'),
        (DateTime(2027, 1, 1), '2026-W53'),
        (DateTime(2024, 12, 30), '2025-W01'),
        (DateTime(2021, 1, 3), '2020-W53'),
        (DateTime(2026, 1, 1), '2026-W01'),
      ]) {
        expect(isoWeek(day), week, reason: '$day');
      }
    });

    test('Sunday reviews the week that is ending, other days the week before', () {
      expect(reviewWeekStart(DateTime(2026, 12, 20, 0, 1)), DateTime(2026, 12, 14));
      expect(reviewWeekStart(DateTime(2026, 12, 19, 23, 59)), DateTime(2026, 12, 7));
      expect(reviewWeekStart(DateTime(2026, 12, 21)), DateTime(2026, 12, 14));
      expect(reviewWeekStart(DateTime(2026, 12, 26)), DateTime(2026, 12, 14));
    });
  });

  group('review', () {
    late AppDatabase db;
    var now = DateTime(2026, 12, 20, 10);
    WeeklyReviewController reviews() => WeeklyReviewController(db, now: () => now);

    setUp(() async {
      db = await signedInPhone();
      now = DateTime(2026, 12, 20, 10);
    });

    test('is due once per week and finishing remembers it', () async {
      expect((reviews().week, reviews().isDue), ('2026-W51', true));
      await reviews().finish();
      expect(db.setting(weeklyReviewKey), '2026-W51');
      expect(reviews().isDue, isFalse);
      now = DateTime(2026, 12, 26, 22);
      expect(reviews().isDue, isFalse);
      now = DateTime(2026, 12, 27, 0, 5);
      expect((reviews().week, reviews().isDue), ('2026-W52', true));
      await db.setSetting(weeklyReviewKey, '2026-W53');
      expect(reviews().isDue, isFalse);
      await reviews().finish();
      expect(db.setting(weeklyReviewKey), '2026-W53');
    });

    test('done and slipped tasks of the week, and overdue ones after it', () async {
      await db.tasks.saveDays({
        '2026-12-13': [_task('Before')],
        '2026-12-14': [_task('Pay rent', done: true), _task('Call bank')],
        '2026-12-17': [_task('Gym', done: true)],
        '2026-12-20': [_task('Plan trip')],
        '2026-12-21': [_task('Next week')],
      });
      var review = reviews().review();
      expect([for (final t in review.completed) t.task['text']], ['Pay rent', 'Gym']);
      expect(
        [for (final t in review.slipped) (t.date, t.task['text'])],
        [('2026-12-14', 'Call bank'), ('2026-12-20', 'Plan trip')],
      );
      expect(review.headline, '2 tasks done, 2 slipped.');

      now = DateTime(2026, 12, 23, 9);
      review = reviews().review();
      expect([for (final t in review.slipped) t.task['text']], ['Call bank', 'Plan trip', 'Next week']);
      expect(reviews().planDays().first, DateTime(2026, 12, 23));
    });

    test('the plan offers the seven days of the coming week', () {
      expect(reviews().planDays(), [for (var i = 21; i <= 27; i++) DateTime(2026, 12, i)]);
    });

    test('moving and deleting slipped tasks uses the task operations', () async {
      await db.tasks.saveDays({
        '2026-12-15': [_task('Call bank'), _task('Read')],
      });
      final tasks = TaskController(db), review = reviews().review();
      await tasks.move('2026-12-15', {'${review.slipped.first.task['id']}'}, '2026-12-22');
      await tasks.delete('2026-12-15', '${review.slipped.last.task['id']}');
      expect(reviews().review().slipped, isEmpty);
      expect([for (final t in db.tasks.day('2026-12-22')) t['text']], ['Call bank']);
      expect(db.trash.all().single['label'], 'Read');
    });

    test('habits: days done of planned days and whether the streak held', () async {
      Future<void> habit(String id, List<String> checkins, {List<int> days = const [], Json more = const {}}) => db
          .habits
          .save({'id': id, 'name': id, 'start_date': '2026-11-01', 'days': days, 'checkins': checkins, ...more});
      await habit('Walk', [for (var d = 14; d <= 19; d++) '2026-12-$d']);
      await habit('Read', ['2026-12-14', '2026-12-16']);
      await habit('Gym', ['2026-12-14', '2026-12-16', '2026-12-18'], days: [0, 2, 4]);
      await habit('Swim', ['2026-12-15'], days: [1], more: {'skips': <String>[]});
      await habit(
        'Yoga',
        [],
        days: [0],
        more: {
          'skips': ['2026-12-14'],
        },
      );
      await habit('New', [], more: {'start_date': '2026-12-25'});
      final byName = {for (final h in reviews().review().habits) h.habit['name']: h};
      ({int done, int scheduled, bool kept}) of(String name) =>
          (done: byName[name]!.done, scheduled: byName[name]!.scheduled, kept: byName[name]!.kept);
      expect(of('Walk'), (done: 6, scheduled: 7, kept: true));
      expect(byName['Walk']!.streak, 6);
      expect(of('Read'), (done: 2, scheduled: 7, kept: false));
      expect(of('Gym'), (done: 3, scheduled: 3, kept: true));
      expect(of('Swim'), (done: 1, scheduled: 1, kept: true));
      expect(of('Yoga'), (done: 0, scheduled: 0, kept: true));
      expect(of('New'), (done: 0, scheduled: 0, kept: true));
      final review = reviews().review();
      expect(review.counted.length, 4);
      expect(review.headline, '0 tasks done, 0 slipped, 3 of 4 habits kept.');

      now = DateTime(2026, 12, 22);
      final late = {for (final h in reviews().review().habits) h.habit['name']: h};
      expect((late['Walk']!.done, late['Walk']!.scheduled, late['Walk']!.kept), (6, 7, false));
    });

    test('goals touched this week', () async {
      await db.goals.save({
        'id': 'a',
        'title': 'Run 100 km',
        'target': 100,
        'current': 40,
        'progressed_at': '2026-12-16T08:00:00',
      });
      await db.goals.save({
        'id': 'b',
        'title': 'Old',
        'target': 10,
        'current': 2,
        'progressed_at': '2026-12-01T08:00:00',
      });
      await db.goals.save({'id': 'c', 'title': 'Untouched', 'target': 10, 'current': 0});
      final goals = reviews().review().goals;
      expect([for (final g in goals) (g.goal['title'], g.progress)], [('Run 100 km', '40 of 100')]);
    });

    test('the review setting is synced like other settings', () async {
      expect(syncedSettings, contains(weeklyReviewKey));
      final before = '${db.setting(settingsStamp) ?? ''}';
      await reviews().finish();
      expect('${db.setting(settingsStamp)}'.compareTo(before), greaterThan(0));
    });
  });

  group('page', () {
    Future<AppDatabase> phone(WidgetTester tester, Map<String, List<Json>> days) async =>
        (await tester.runAsync(() async {
          final db = await signedInPhone();
          await db.tasks.saveDays(days);
          return db;
        }))!;

    Future<void> open(WidgetTester tester, AppDatabase db, Widget page) async {
      tester.view
        ..physicalSize = const Size(412, 915)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: db,
          child: MaterialApp(theme: buildTheme(Brightness.light), home: page),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      await tester.pumpAndSettle();
    }

    testWidgets('shows the week, plans slipped tasks and finishes', (tester) async {
      final start = reviewWeekStart(DateTime.now()), monday = dateKey(start);
      final db = await phone(tester, {
        monday: [_task('Pay rent', done: true), _task('Call bank'), _task('Old note')],
      });
      await open(
        tester,
        db,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => openWeeklyReview(context), child: const Text('Open')),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await settle(tester);
      expect(find.text('1 task done, 2 slipped.'), findsOneWidget);
      expect(find.text('Pay rent'), findsOneWidget);

      final plan = WeeklyReviewController(db).planDays();
      await tester.tap(find.byTooltip('Plan').first);
      await settle(tester);
      await tester.tap(find.textContaining('Move to ').first);
      await settle(tester);
      expect(db.tasks.day(dateKey(plan.first)).map((t) => t['text']), ['Call bank']);
      expect(find.text('1 task done, 1 slipped.'), findsOneWidget);

      await tester.tap(find.byTooltip('Plan'));
      await settle(tester);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      expect(find.text('Task deleted'), findsOneWidget);
      expect(find.text('Nothing slipped. The week ahead starts clean.'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Finish review'), 200);
      await tester.tap(find.text('Finish review'));
      await settle(tester);
      expect(db.setting(weeklyReviewKey), isoWeek(start));
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('opens by itself when due, once, and leaving it counts as reviewed', (tester) async {
      final start = reviewWeekStart(DateTime.now());
      final db = await phone(tester, {
        dateKey(start): [_task('Call bank')],
      });
      Future<void> launch() async {
        await open(
          tester,
          db,
          Builder(
            builder: (context) {
              WidgetsBinding.instance.addPostFrameCallback((_) => openWeeklyReviewWhenDue(context));
              return const Scaffold(body: Text('Home'));
            },
          ),
        );
        await settle(tester);
      }

      await launch();
      expect(find.text('Weekly review'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      expect(db.setting(weeklyReviewKey), isoWeek(start));
      await launch();
      expect(find.text('Weekly review'), findsNothing);
    });

    testWidgets('an empty week does not open by itself', (tester) async {
      final db = await phone(tester, {});
      await open(
        tester,
        db,
        Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) => openWeeklyReviewWhenDue(context));
            return const Scaffold(body: Text('Home'));
          },
        ),
      );
      await settle(tester);
      expect(find.text('Weekly review'), findsNothing);
      expect(db.setting(weeklyReviewKey), isNull);
    });
  });
}
