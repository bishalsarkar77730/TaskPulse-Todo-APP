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
import 'package:taskpulse/widgets/moments.dart';

import 'notifications_test.dart' show FakePlatform;
import 'support.dart';

Widget host(
  AppDatabase db,
  NotificationService service,
  Widget page, {
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool still = false,
}) => MultiProvider(
  key: UniqueKey(),
  providers: [
    ChangeNotifierProvider.value(value: db),
    Provider.value(value: service),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(brightness),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: still),
      child: child!,
    ),
    home: page,
  ),
);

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
    'checkins': [
      for (var i = days; i >= 0; i--)
        if (done(i)) dateKey(addDays(now, -i)),
    ],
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
    'steps': [
      for (final t in ['Run 3 km without a break', 'Run 5 km twice a week for a month', 'Register']) {'text': t},
    ],
  });
  await goals.setStep('${race['id']}', '${stepsOf(race).first['id']}', done: true);
  await goals.add({
    'title': 'Emergency fund for six months of household expenses',
    'category': 'Finance',
    'deadline': dateKey(addDays(now, -3)),
    'target': 240000,
    'current': 91500,
    'steps': [
      {'text': 'Open a separate account'},
    ],
  });
  await goals.add({'title': 'Learn basic Spanish', 'category': 'Learning', 'target': 50, 'current': 50});
  return db;
}

void main() {
  late AppDatabase db;
  late FakePlatform platform;
  late NotificationService service;

  Future<void> open(WidgetTester tester, Widget page, {bool filled = false, bool still = false}) async {
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(filled ? filledPhone : signedInPhone))!;
    platform = FakePlatform();
    service = (await tester.runAsync(() async => NotificationService(db, platform: platform)))!;
    await tester.pumpWidget(host(db, service, page, still: still));
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) await settle(tester);
    if (finder.evaluate().isEmpty) {
      final list = find.byType(Scrollable).first;
      try {
        await tester.scrollUntilVisible(finder, -200, scrollable: list, maxScrolls: 10);
      } on StateError {
        await tester.pumpAndSettle();
      }
      await tester.pumpAndSettle();
    }
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    }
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
    expect(
      [saved['mode'], saved['time'], saved['days'], saved['enabled']],
      [
        'daily',
        '09:00',
        [0, 2],
        false,
      ],
    );
    expect(find.text('Mon, Wed at 9:00 AM · off'), findsOneWidget);

    await tap(tester, find.text('Stretch'));
    await tap(tester, find.text('Delete reminder'));
    expect(db.reminders.all(), isEmpty);
    await tap(tester, find.text('Undo'));
    expect(find.text('Stretch'), findsOneWidget);
  });

  Future<void> moved(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
  }

  testWidgets('habits: add, check in, skip, fill in a past day, edit, delete and undo', (tester) async {
    await open(tester, const HabitsPage());
    await tap(tester, find.widgetWithText(FilledButton, 'Add habit'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add habit').last);
    expect(find.text('Give the habit a name.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Read');
    await tap(tester, find.text('Evening'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add habit').last);
    expect(find.text('1 left today'), findsOneWidget);
    expect(find.text('Evening'), findsOneWidget);

    await tester.tap(find.byTooltip('Check in for today: Read'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('All done for today'), findsOneWidget);
    expect(find.text('Done today'), findsNothing, reason: 'it stays where it was until the check is drawn');
    await moved(tester);
    expect(find.text('Done today'), findsOneWidget);
    expect(find.text('1 day in a row'), findsOneWidget);
    await tap(tester, find.byTooltip('Undo today\'s check-in: Read'));
    expect(find.text('1 left today'), findsOneWidget, reason: 'a slip is undone without a question');

    await tap(tester, find.text('Read'));
    await tap(tester, find.text('Skip today'));
    expect(find.text('Skip today?'), findsOneWidget);
    await tap(tester, find.text('Keep it'));
    expect(db.habits.all().single['skips'] ?? [], isEmpty);
    await tap(tester, find.text('Skip today'));
    await tap(tester, find.text('Skip today').last);
    expect(db.habits.all().single['skips'], [today()]);
    await tap(tester, find.text('Undo skip'));

    await tap(tester, find.byTooltip('Check in for today: Read'));
    final yesterday = addDays(dateOnly(DateTime.now()), -1);
    await tap(tester, find.textContaining('\n${yesterday.day}'));
    expect(db.habits.all().single['checkins'], [dateKey(yesterday), today()]);
    expect(find.text('2 days'), findsNWidgets(2), reason: 'current and best streak');

    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 600));
    await tap(tester, find.byTooltip('Edit habit'));
    await tester.enterText(find.byType(TextField).first, 'Read more');
    await tap(tester, find.text('Mon'));
    await tap(tester, find.text('Sat'));
    await tap(tester, find.text('Choose a time'));
    await tap(tester, find.text('OK'));
    await tap(tester, find.text('Save'));
    expect(find.text('Read more'), findsOneWidget);
    expect(find.text('Mon, Sat, evening, reminder at 8:00 PM'), findsOneWidget);
    final saved = db.habits.all().single;
    expect(
      [saved['days'], saved['time_of_day'], saved['reminder_time']],
      [
        [0, 5],
        'evening',
        '20:00',
      ],
    );

    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Delete'));
    expect(find.text('No habits yet'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect(find.text('Read more'), findsOneWidget);
  });

  Future<void> addHabit(WidgetTester tester, int days, {bool checkedToday = false}) async {
    final now = dateOnly(DateTime.now());
    await tester.runAsync(
      () => db.habits.save({
        'name': 'Read',
        'goal': 'Finish one book a month',
        'start_date': dateKey(addDays(now, -days)),
        'checkins': [for (var i = days; i > 0; i--) dateKey(addDays(now, -i)), if (checkedToday) dateKey(now)],
        'created_at': '2026-01-01T00:00:00',
      }),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('what is at stake is shown before a streak is broken', (tester) async {
    await open(tester, const HabitsPage());
    await addHabit(tester, 11, checkedToday: true);
    final button = find.byTooltip('Undo today\'s check-in: Read');
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Undo today\'s check-in?'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('Why it matters: Finish one book a month'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Keep it'));
    expect(db.habits.all().single['checkins'], hasLength(12));

    await tap(tester, button);
    await tap(tester, find.text('Undo check-in'));
    expect(db.habits.all().single['checkins'], hasLength(11));

    await tap(tester, find.text('Read'));
    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Delete'));
    expect(find.text('Delete Read?'), findsOneWidget);
    await tap(tester, find.text('Keep it'));
    expect(db.habits.all(), hasLength(1));
  });

  testWidgets('a milestone is celebrated once, also without motion', (tester) async {
    await open(tester, const HabitsPage(), still: true);
    await addHabit(tester, 6);
    await tester.tap(find.byTooltip('Check in for today: Read'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(find.text('That is 7 days in a row, and 7 check-ins in all.'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(NumberRing), matching: find.text('7')),
      findsOneWidget,
      reason: 'the end is shown at once',
    );
    await tap(tester, find.text('Carry on'));
    await moved(tester);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('goals: the next step, quarters, what is at stake and completion', (tester) async {
    await open(tester, const GoalsPage());
    final now = dateOnly(DateTime.now());
    await tester.runAsync(
      () => db.goals.save({
        'title': 'Learn Rust',
        'why': 'Build my own tools',
        'category': 'Learning',
        'deadline': dateKey(addDays(now, 1)),
        'steps': [
          for (final (i, t) in ['Book', 'Exercises', 'Project', 'Review'].indexed)
            {'id': '$i', 'text': t, 'done': i < 2},
        ],
        'target': 0,
        'current': 0,
        'created_at': '${dateKey(addDays(now, -34))}T09:00:00',
      }),
    );
    await tester.pumpAndSettle();
    Json goal() => db.goals.all().single;
    expect(find.text('Next: Project'), findsOneWidget);
    await tap(tester, find.text('Learn Rust'));
    expect(find.text('Build my own tools'), findsOneWidget);
    expect(find.textContaining('2 of 4 steps done, and 34 of 35 days have passed.'), findsOneWidget);

    await tap(tester, find.text('Add a smaller step'));
    await tester.enterText(find.byType(TextField).last, 'Pick a project');
    await tap(tester, find.text('Save'));
    expect(nextStep(goal()).text, 'Pick a project');
    await tap(tester, find.byTooltip('Tick step: Pick a project'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Tick step: Project'));
    expect(find.text('80% of the way. 4 of 5 steps done in 34 days.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tap(tester, find.text('Book'));
    expect(find.text('Untick this step?'), findsOneWidget);
    expect(find.text('Why it matters: Build my own tools'), findsOneWidget);
    await tap(tester, find.text('Keep it'));
    expect(goalPercent(goal()), 80);

    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 900));
    await tap(tester, find.byTooltip('Edit goal'));
    await tap(tester, find.byTooltip('Remove deadline'));
    await tap(tester, find.text('Save'));
    expect(find.text('Remove the date?'), findsOneWidget);
    await tap(tester, find.text('Keep it'));
    await tap(tester, find.text('Save'));
    expect(goal()['deadline'], dateKey(addDays(now, 1)));

    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 900));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Delete goal'));
    expect(find.text('Give up Learn Rust?'), findsOneWidget);
    await tap(tester, find.text('Keep it'));

    await tap(tester, find.byTooltip('Tick step: Review'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('5 of 5 steps done in 34 days.'), findsOneWidget);
    await tap(tester, find.text('Carry on'));
    expect(isComplete(goal()), isTrue);
  });

  testWidgets('goals: add, steps, filter, delete and undo', (tester) async {
    await open(tester, const GoalsPage());
    await tap(tester, find.widgetWithText(FilledButton, 'Add goal'));
    await tester.enterText(find.byType(TextField).at(0), 'Learn Rust');
    await tester.enterText(find.byType(TextField).at(3), 'Book\n\nExercises\nProject');
    await tap(tester, find.text('Learning'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add goal').last);
    expect(find.text('Learning · 0 of 3 steps'), findsOneWidget);

    await tap(tester, find.text('Learn Rust'));
    List<String> steps() => [for (final s in stepsOf(db.goals.all().single)) '${s['text']}'];
    await tap(tester, find.widgetWithText(CheckboxListTile, 'Book'));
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
    await tester.enterText(inSheet.at(3), '1,200');
    await tester.pump();
    await tester.enterText(inSheet.at(4), '300');
    await tap(tester, find.text('Save'));
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(find.text('300 of 1,200'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '1200');
    await tap(tester, find.text('Update'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Carry on'));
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

  testWidgets('goals: check in from the list and the detail page, then take it back', (tester) async {
    await open(tester, const GoalsPage());
    await tester.runAsync(() => GoalsController(db).add({'title': 'Run 100 km', 'target': 100, 'current': 10}));
    await settle(tester);
    Json goal() => db.goals.all().single;

    await tap(tester, find.byTooltip('Check in'));
    expect(find.text('Now 10 of 100'), findsOneWidget);
    final inSheet = find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField));
    await tester.enterText(inSheet.at(0), 'x');
    await tap(tester, find.text('Save'));
    expect(find.text('Enter a number.'), findsOneWidget);
    await tester.enterText(inSheet.at(0), '5');
    await tester.enterText(inSheet.at(1), 'Easy run');
    await tap(tester, find.text('Save'));
    expect(find.text('Checked in'), findsOneWidget);
    expect([toDouble(goal()['current']), checkInsOf(goal()).single['note']], [15, 'Easy run']);

    expect(find.byTooltip('Checked in today'), findsOneWidget, reason: 'one check-in a day');

    await tap(tester, find.text('Run 100 km'));
    expect(find.text('1 check-in this week · last today'), findsOneWidget);
    expect(find.text('+5'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Check in'), findsNothing);
    await tap(tester, find.widgetWithText(OutlinedButton, 'Checked in today'));
    expect(find.text('One check-in a day. You can change today\'s or take it back.'), findsOneWidget);
    await tester.enterText(inSheet.at(0), '8');
    await tester.enterText(inSheet.at(1), 'Long run');
    await tap(tester, find.text('Save changes'));
    expect([toDouble(goal()['current']), checkInsOf(goal()).single['note']], [18, 'Long run']);
    expect(find.text('+8'), findsOneWidget);
    expect(find.text('1 check-in this week · last today'), findsOneWidget);

    await tap(tester, find.widgetWithText(OutlinedButton, 'Checked in today'));
    await tap(tester, find.text('Undo check-in'));
    expect([toDouble(goal()['current']), checkInsOf(goal()).length], [10, 0]);
    expect(find.widgetWithText(FilledButton, 'Check in'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect([toDouble(goal()['current']), checkInsOf(goal()).length], [18, 1]);
    await tap(tester, find.byTooltip('Remove check-in').last);
    expect([toDouble(goal()['current']), checkInsOf(goal()).length], [10, 0]);
  });

  testWidgets('goals: check-ins from before the one-a-day rule still show', (tester) async {
    await open(tester, const GoalsPage());
    final now = dateOnly(DateTime.now());
    await tester.runAsync(
      () => db.goals.save({
        'title': 'Write a book',
        'target': 0,
        'current': 0,
        'created_at': '${dateKey(addDays(now, -3))}T09:00:00',
        'check_ins': [
          for (final (i, note) in ['Morning pages', 'Evening pages'].indexed)
            {'id': '$i', 'at': '${dateKey(now)}T0${i + 7}:00:00', 'note': note},
        ],
      }),
    );
    await settle(tester);
    await tap(tester, find.text('Write a book'));
    expect(find.text('Morning pages'), findsOneWidget);
    expect(find.text('Evening pages'), findsOneWidget);
    expect(find.text('1 check-in this week · last today'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Checked in today'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Oak: ')), findsWidgets);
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
