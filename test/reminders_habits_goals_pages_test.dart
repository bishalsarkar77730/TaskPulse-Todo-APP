import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/goals.dart';
import 'package:taskpulse/controllers/habits.dart';
import 'package:taskpulse/controllers/reminders.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/pages/goals/goals_page.dart';
import 'package:taskpulse/pages/habits/habits_page.dart';
import 'package:taskpulse/pages/reminders/reminders_page.dart';
import 'package:taskpulse/services/notifications.dart';

import 'notifications_test.dart' show FakePlatform;
import 'support.dart';

Widget host(AppDatabase db, NotificationService service, Widget page,
        {double textScale = 1, Brightness brightness = Brightness.light}) =>
    MultiProvider(
      key: UniqueKey(),
      providers: [ChangeNotifierProvider.value(value: db), Provider.value(value: service)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(brightness),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
        home: page,
      ),
    );

/// Records with long names, as they turn up in real life.
Future<AppDatabase> filledPhone() async {
  final db = await signedInPhone();
  final reminders = RemindersController(db);
  await reminders.add('Drink a glass of water', minutes: 20);
  await reminders.add('Take the evening medicine after dinner and note it down', mode: daily, time: '21:00');
  final off = await reminders.add('Submit the weekly timesheet', mode: daily, time: '16:30', days: [4]);
  await reminders.setEnabled('${off['id']}', false);

  final now = dateOnly(DateTime.now());
  Future<void> habit(String name, String goal, int days, bool Function(int ago) done) => db.habits.save({
        'name': name,
        'goal': goal,
        'duration': 60,
        'unit': 'Days',
        'start_date': dateKey(addDays(now, -days)),
        'checkins': [for (var i = days; i >= 0; i--) if (done(i)) dateKey(addDays(now, -i))],
        'streak': 0,
        'created_at': '2026-01-01T00:00:00.$days',
      });
  await habit('Read for 20 minutes', 'Finish one book a month', 200, (i) => i % 9 != 4);
  await habit('Walk before breakfast', '', 90, (i) => i > 0 && i % 4 != 0);
  await habit('Practise the guitar', 'Play at the family gathering', 40, (i) => i > 5);

  final goals = GoalsController(db);
  final race = await goals.add({
    'title': 'Run a 10 km race',
    'description': 'Finish without walking, at the city run in January.',
    'category': 'Health',
    'deadline': dateKey(addDays(now, 5)),
    'steps': [for (final t in ['Run 3 km without a break', 'Run 5 km twice a week for a month', 'Register']) {'text': t}],
  });
  await goals.setStep('${race['id']}', '${stepsOf(race).first['id']}', done: true);
  await goals.add({
    'title': 'Emergency fund for six months of household expenses',
    'category': 'Finance',
    'deadline': dateKey(addDays(now, -3)),
    'target': 240000,
    'current': 91500,
    'steps': [{'text': 'Open a separate account'}],
  });
  await goals.add({'title': 'Learn basic Spanish', 'category': 'Learning', 'target': 50, 'current': 50});
  return db;
}

void main() {
  late AppDatabase db;
  late FakePlatform platform;
  late NotificationService service;

  Future<void> open(WidgetTester tester, Widget page, {bool filled = false}) async {
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(filled ? filledPhone : signedInPhone))!;
    platform = FakePlatform();
    // Its futures belong to the zone it is made in.
    service = (await tester.runAsync(() async => NotificationService(db, platform: platform)))!;
    await tester.pumpWidget(host(db, service, page));
    await tester.pumpAndSettle();
  }

  /// Lets storage finish, then the screen.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    if (finder.hitTestable().evaluate().isEmpty) await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('reminders: add, switch off, edit, delete and undo', (tester) async {
    await open(tester, const RemindersPage());
    platform
      ..allowed = false
      ..answer = false;
    expect(find.text('No reminders yet'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Add reminder'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add reminder').last);
    expect(find.text('Enter what to be reminded about.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Stretch');
    await tap(tester, find.text('30 min'));
    expect(platform.asked, 0);
    await tap(tester, find.widgetWithText(FilledButton, 'Add reminder').last);
    expect(find.text('Every 30 minutes'), findsOneWidget);
    expect(platform.asked, 1, reason: 'the first reminder asks for permission');
    expect(find.text('Open settings'), findsOneWidget);

    await tap(tester, find.byType(Switch));
    expect(find.text('Every 30 minutes · off'), findsOneWidget);
    expect(find.text('Open settings'), findsNothing, reason: 'nothing to show, nothing to fix');

    await tap(tester, find.text('Stretch'));
    await tap(tester, find.text('At a time of day'));
    await tap(tester, find.text('Mon'));
    await tap(tester, find.text('Wed'));
    await tap(tester, find.text('Save'));
    final saved = db.reminders.all().single;
    expect([saved['mode'], saved['time'], saved['days'], saved['enabled']],
        ['daily', '09:00', [0, 2], false]);
    expect(find.text('Mon, Wed at 9:00 AM · off'), findsOneWidget);

    await tap(tester, find.text('Stretch'));
    await tap(tester, find.text('Delete reminder'));
    expect(db.reminders.all(), isEmpty);
    await tap(tester, find.text('Undo'));
    expect(find.text('Stretch'), findsOneWidget);
  });

  testWidgets('habits: add, check in, fill in a past day, edit, restart, delete and undo', (tester) async {
    await open(tester, const HabitsPage());
    await tap(tester, find.widgetWithText(FilledButton, 'Add habit'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add habit').last);
    expect(find.text('Give the habit a name.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Read');
    await tap(tester, find.widgetWithText(FilledButton, 'Add habit').last);
    expect(find.text('0 of 1 done today'), findsOneWidget);

    await tap(tester, find.byTooltip('Check in for today: Read'));
    expect(find.text('1 of 1 done today'), findsOneWidget);
    expect(find.text('1 day in a row'), findsOneWidget);
    await tap(tester, find.byTooltip('Undo today\'s check-in: Read'));
    expect(find.text('0 of 1 done today'), findsOneWidget);

    await tap(tester, find.text('Read'));
    await tap(tester, find.text('Check in for today'));
    expect(find.text('Checked in today'), findsOneWidget);
    final yesterday = addDays(dateOnly(DateTime.now()), -1);
    await tap(tester, find.textContaining('\n${yesterday.day}'));
    expect(db.habits.all().single['checkins'], [dateKey(yesterday), today()]);
    expect(find.text('2 days'), findsNWidgets(2), reason: 'current and best streak');

    await tap(tester, find.byTooltip('Edit habit'));
    await tester.enterText(find.byType(TextField).first, 'Read more');
    await tap(tester, find.text('Save'));
    expect(find.text('Read more'), findsOneWidget);

    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Restart from today'));
    await tap(tester, find.text('Restart'));
    expect(db.habits.all().single['checkins'], [today()]);

    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Delete'));
    expect(find.text('No habits yet'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect(find.text('Read more'), findsOneWidget);
  });

  testWidgets('goals: add, steps, filter, delete and undo', (tester) async {
    await open(tester, const GoalsPage());
    await tap(tester, find.widgetWithText(FilledButton, 'Add goal'));
    await tester.enterText(find.byType(TextField).at(0), 'Learn Rust');
    await tester.enterText(find.byType(TextField).at(2), 'Book\n\nExercises\nProject');
    await tap(tester, find.text('Learning'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add goal').last);
    expect(find.text('Learning · 0 of 3 steps'), findsOneWidget);

    await tap(tester, find.text('Learn Rust'));
    List<String> steps() => [for (final s in stepsOf(db.goals.all().single)) '${s['text']}'];
    await tap(tester, find.text('Book'));
    expect(find.text('33%'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Review');
    await tap(tester, find.byTooltip('Add step'));
    expect(steps(), ['Book', 'Exercises', 'Project', 'Review']);

    final drag = await tester.startGesture(tester.getCenter(find.text('Project')));
    await tester.pump(const Duration(seconds: 1));
    await drag.moveBy(const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.moveBy(const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 500));
    await drag.up();
    await settle(tester);
    expect(steps(), ['Project', 'Book', 'Exercises', 'Review']);

    await tap(tester, find.byTooltip('Step options').first);
    await tap(tester, find.text('Move down'));
    expect(steps(), ['Book', 'Project', 'Exercises', 'Review']);
    await tap(tester, find.byTooltip('Step options').first);
    await tap(tester, find.text('Remove'));
    expect(steps(), ['Project', 'Exercises', 'Review']);
    await tap(tester, find.text('Undo'));
    expect(steps(), ['Book', 'Project', 'Exercises', 'Review']);

    final inSheet = find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField));
    await tap(tester, find.byTooltip('Edit goal'));
    await tester.enterText(inSheet.at(2), '1,200');
    await tester.pump();
    await tester.enterText(inSheet.at(3), '300');
    await tap(tester, find.text('Save'));
    await tester.drag(find.byType(ListView).first, const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(find.text('300 of 1,200'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '1200');
    await tap(tester, find.text('Update'));
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Active 0'));
    expect(find.text('No goals match'), findsOneWidget);
    await tap(tester, find.text('Completed 1'));
    await tap(tester, find.text('Learn Rust'));
    await tap(tester, find.byTooltip('Delete goal'));
    expect(find.text('No goals yet'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect(find.text('Learn Rust'), findsOneWidget);
  });

  testWidgets('everything fits small screens with large text, and tablets', (tester) async {
    await open(tester, const SizedBox(), filled: true);
    platform.allowed = false;
    await tester.runAsync(service.askOnce);

    Future<void> scrollThrough() async {
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -300), warnIfMissed: false);
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    for (final (size, scale) in const [(Size(320, 640), 2.0), (Size(1100, 800), 1.0)]) {
      tester.view.physicalSize = size;
      for (final (page, item, form) in const [
        (RemindersPage(), null, 'Add reminder'),
        (HabitsPage(), 'Practise the guitar', 'Add habit'),
        (GoalsPage(), 'Run a 10 km race', 'Add goal'),
        (GoalsPage(), 'Emergency fund for six months of household expenses', 'Add goal'),
      ]) {
        await tester.pumpWidget(host(db, service, page, textScale: scale));
        await tester.pumpAndSettle();
        await tester.tap(find.text(form));
        await tester.pumpAndSettle();
        await scrollThrough();
        await tester.pumpWidget(host(db, service, page, textScale: scale));
        await tester.pumpAndSettle();
        await scrollThrough();
        if (item == null) {
          await tester.pumpWidget(host(db, service, page, textScale: scale));
          await tester.scrollUntilVisible(find.textContaining('evening medicine'), 100);
          await tester.ensureVisible(find.textContaining('evening medicine'));
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining('evening medicine'));
          await tester.pumpAndSettle();
          await scrollThrough();
          continue;
        }
        await tester.pumpWidget(host(db, service, page, textScale: scale));
        await tester.scrollUntilVisible(find.text(item), 100);
        await tester.ensureVisible(find.text(item));
        await tester.pumpAndSettle();
        await tester.tap(find.text(item));
        await tester.pumpAndSettle();
        await scrollThrough();
      }
    }
  });

  testWidgets('a habit or goal deleted on another device says so', (tester) async {
    await open(tester, const HabitsPage(), filled: true);
    await tap(tester, find.text('Read for 20 minutes'));
    final Json habit = db.habits.where({'name': 'Read for 20 minutes'}).single;
    await tester.runAsync(() => HabitsController(db).delete('${habit['id']}'));
    await tester.pumpAndSettle();
    expect(find.text('Habit deleted'), findsOneWidget);
  });
}
