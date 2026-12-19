import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/garden/rings.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/pages/garden/garden_page.dart';
import 'package:taskpulse/pages/garden/rings.dart';
import 'package:taskpulse/pages/habits/habit_detail_page.dart';
import 'package:taskpulse/pages/settings/notifications_section.dart';
import 'package:taskpulse/services/notifications.dart';

import 'notifications_test.dart' show FakePlatform;
import 'reminders_habits_goals_pages_test.dart' show host;
import 'support.dart';

final gardenDay = DateTime(2026, 12, 19, 19, 30);

Future<AppDatabase> gardenPhone() async {
  final db = await signedInPhone();
  final today = DateTime.utc(2026, 12, 19);
  String key(int ago) => dateKey(today.subtract(Duration(days: ago)));
  Future<void> habit(String name, int days, bool Function(int ago) done, {List<int> weekdays = const [], String? plant}) =>
      db.habits.save({
        'name': name,
        'goal': '',
        'duration': 90,
        'unit': 'Days',
        'days': weekdays,
        'start_date': key(days),
        'checkins': [
          for (var i = days; i >= 1; i--)
            if (done(i)) key(i),
        ],
        'created_at': '2026-01-01T00:00:00.$days',
        'plant': ?plant,
      });
  await habit('Morning run', 150, (i) => i % 23 != 5, plant: 'oak');
  await habit('Read 20 pages', 40, (i) => i > 2);
  await habit('Meditate', 60, (i) => i > 16, weekdays: [0, 2, 4]);
  await habit('Guitar', 5, (i) => true);
  await habit('Journal', 50, (i) => i > 14 || i < 4, plant: 'bonsai');
  Json checkIns(List<int> days, [List<String> notes = const []]) => {
    'check_ins': [
      for (final (i, d) in days.indexed)
        {'id': 'c$d', 'at': '${key(d)}T20:00:00.000', 'note': i < notes.length ? notes[i] : ''},
    ],
  };
  await db.goals.save({
    'title': 'Save \u20b950,000 for Goa',
    'category': 'Finance',
    'target': 50000,
    'current': 21000,
    'created_at': '${key(70)}T09:00:00.000',
    ...checkIns([60, 40, 20, 1]),
  });
  await db.goals.save({
    'title': 'Learn Spanish',
    'category': 'Learning',
    'created_at': '${key(80)}T09:00:00.000',
    ...checkIns([70, 60, 50, 40, 35, 30, 20, 16, 10]),
  });
  await db.goals.save({
    'title': 'Run a half marathon',
    'category': 'Health',
    'why': 'To feel strong at forty.',
    'letter': 'You did it. Remember the cold mornings in October? They were worth it.',
    'letter_at': '${key(120)}T09:00:00.000',
    'letter_opened_at': '${key(6)}T09:00:00.000',
    'created_at': '${key(120)}T09:00:00.000',
    'steps': [
      {'id': 'a', 'text': 'Run 5 km', 'done': true},
      {'id': 'b', 'text': 'Run 15 km', 'done': true},
    ],
    'step_done_at': {'a': '${key(80)}T09:00:00.000', 'b': '${key(6)}T09:00:00.000'},
    ...checkIns([110, 100, 80, 60, 40, 30, 20, 6]),
  });
  await db.goals.save({
    'title': 'Emergency fund',
    'category': 'Finance',
    'target': 1000,
    'current': 1000,
    'created_at': '${key(200)}T09:00:00.000',
    ...checkIns([150, 30]),
  });
  return db;
}

Future<void> showGarden(WidgetTester tester, AppDatabase db, {Brightness brightness = Brightness.light, double textScale = 1}) async {
  final service = NotificationService(db, platform: FakePlatform());
  await tester.pumpWidget(
    host(db, service, GardenPage(now: () => gardenDay), brightness: brightness, textScale: textScale),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the garden shows every living thing, its summary and the harvest', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final db = (await tester.runAsync(gardenPhone))!;
    await showGarden(tester, db);
    expect(find.text('Asha\u2019s garden'), findsOneWidget);
    expect(find.textContaining('thriving'), findsWidgets);
    for (final name in ['Morning run', 'Read 20 pages', 'Meditate', 'Guitar', 'Journal', 'Learn Spanish']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.bySemanticsLabel(RegExp(r'^Habit Morning run\. Oak')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Harvest \u00b7 2 goals reached'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Harvest \u00b7 2 goals reached'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits a small phone at twice the text size (${brightness.name})', (tester) async {
      tester.view.physicalSize = const Size(640, 1280);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final db = (await tester.runAsync(gardenPhone))!;
      await showGarden(tester, db, brightness: brightness, textScale: 2);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Emergency fund'), 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Harvest \u00b7'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tapping a plant opens it, tapping a fruit opens its story', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final db = (await tester.runAsync(gardenPhone))!;
    await showGarden(tester, db);
    await tester.ensureVisible(find.text('Guitar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guitar'));
    await tester.pumpAndSettle();
    expect(find.byType(HabitDetailPage), findsOneWidget);
    Navigator.of(tester.element(find.byType(HabitDetailPage))).pop();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Run a half marathon'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Run a half marathon'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run a half marathon'));
    await tester.pumpAndSettle();
    expect(find.text('HARVEST'), findsOneWidget);
    expect(find.textContaining('Remember the cold mornings'), findsOneWidget);
    expect(find.text('8 days'), findsOneWidget);
    expect(find.byType(GrowthRings), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty garden says what will grow there', (tester) async {
    final db = (await tester.runAsync(signedInPhone))!;
    await showGarden(tester, db);
    expect(find.text('Nothing planted yet'), findsWidgets);
    expect(find.text('Harvest'), findsOneWidget);
  });

  testWidgets('growth rings name the month you tap', (tester) async {
    final db = (await tester.runAsync(gardenPhone))!;
    final service = NotificationService(db, platform: FakePlatform());
    final habit = db.habits.views().firstWhere((h) => h['name'] == 'Morning run');
    await tester.pumpWidget(
      host(db, service, Scaffold(body: Center(child: GardenRingsProbe(habit)))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tap a ring to see its month'), findsOneWidget);
    final disc = tester.getCenter(find.descendant(of: find.byType(GrowthRings), matching: find.byType(CustomPaint)).first);
    await tester.tapAt(disc + const Offset(36, 0));
    await tester.pump();
    expect(find.textContaining(RegExp(r'^December: \d+ of \d+ days$')), findsOneWidget);
  });

  testWidgets('garden nudges have their own switch and time, kept on this phone', (tester) async {
    final db = (await tester.runAsync(signedInPhone))!;
    final service = NotificationService(db, platform: FakePlatform());
    await tester.pumpWidget(host(db, service, const Scaffold(body: SingleChildScrollView(child: NotificationsSection()))));
    await tester.pumpAndSettle();
    expect(service.gardenNudges, (on: true, time: '19:00'));
    expect(find.text('Garden nudges'), findsOneWidget);
    expect(find.text('Nudge time'), findsOneWidget);
    await tester.tap(find.text('Garden nudges'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
    expect(service.gardenNudges.on, isFalse);
    expect(db.setting('phone_garden_nudges'), isFalse);
    expect(find.text('Nudge time'), findsNothing);
    await tester.runAsync(() => service.setGardenNudges(on: true, time: '23:00'));
    await tester.pumpAndSettle();
    expect(find.textContaining('quiet hours, so nudges stay silent'), findsOneWidget);
  });
}

class GardenRingsProbe extends StatelessWidget {
  const GardenRingsProbe(this.habit, {super.key});
  final Json habit;

  @override
  Widget build(BuildContext context) => GrowthRings(habitRings(habit, DateTime.utc(2026, 12, 19)));
}
