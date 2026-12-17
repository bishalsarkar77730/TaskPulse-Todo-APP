import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/natural_dates.dart';
import 'package:taskpulse/controllers/tasks.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/pages/calendar/calendar_page.dart';
import 'package:taskpulse/pages/calendar/month_grid.dart';
import 'package:taskpulse/pages/dashboard/dashboard_page.dart';
import 'package:taskpulse/pages/today/today_page.dart';
import 'package:taskpulse/services/notifications.dart';
import 'package:taskpulse/services/work_mode.dart';

import 'support.dart';

String _day(int offset) => dateKey(addDays(DateTime.now(), offset));

Json _task(String text, {bool done = false, List<String> subtasks = const [], Json more = const {}}) => {
  ...newTask(text),
  'completed': done,
  'subtasks': [for (final s in subtasks) newSubtask(s)],
  ...more,
};

class _Notifications extends NotificationService {
  _Notifications(super.db);
  static var asked = 0;
  @override
  Future<void> askOnce() async => asked++;
}

extension on WidgetTester {
  Future<AppDatabase> phone([Map<String, List<Json>> days = const {}]) async => (await runAsync(() async {
    final db = await signedInPhone();
    await db.tasks.saveDays(days);
    return db;
  }))!;

  Future<void> open(
    AppDatabase db,
    Widget page, {
    Size size = const Size(412, 915),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    _Notifications.asked = 0;
    await pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: db),
          Provider<NotificationService>.value(value: _Notifications(db)),
          ChangeNotifierProvider(create: (_) => WorkMode(db)),
        ],
        child: MaterialApp(
          theme: buildTheme(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: page,
        ),
      ),
    );
    await pumpAndSettle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await pumpAndSettle();
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await pumpAndSettle();
  }

  Future<void> touch(Finder finder) async {
    await pumpAndSettle();
    await ensureVisible(finder);
    await pumpAndSettle();
    await tap(finder);
    await settle();
  }
}

List<String> _texts(AppDatabase db, String date) => [for (final t in db.tasks.day(date)) '${t['text']}'];

void main() {
  testWidgets('adds tasks by typing, with the date, time and repeat picked up', (tester) async {
    final db = await tester.phone();
    await tester.open(db, const TodayPage());
    expect(find.text('Nothing planned for today'), findsOneWidget);

    await tester.touch(find.byTooltip('Add task'));
    await tester.enterText(find.byType(TextField), 'Call mom tomorrow 6pm');
    await tester.pumpAndSettle();
    expect(find.text('"Call mom" · Tomorrow · 6:00 PM'), findsOneWidget);
    await tester.touch(find.widgetWithText(FilledButton, 'Add task'));
    expect(find.text('Added to tomorrow'), findsOneWidget);
    final call = db.tasks.day(_day(1)).single;
    expect((call['text'], call['notif_enabled'], call['notif_time']), ('Call mom', true, '18:00'));
    expect(_Notifications.asked, 1);
    await tester.touch(find.byTooltip('Add task'));
    await tester.enterText(find.byType(TextField), 'Stretch every day at 7:00');
    await tester.pumpAndSettle();
    expect(find.text('"Stretch" · Today · 7:00 AM · Every day'), findsOneWidget);
    await tester.touch(find.widgetWithText(InputChip, 'Every day'));
    await tester.touch(find.text('Every weekday'));
    await tester.touch(find.byTooltip('Remove').first);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.settle();
    final first = dateKey(firstOccurrence(repeatRule('weekly', weekdays: [0, 1, 2, 3, 4]), dateOnly(DateTime.now())));
    final stretch = db.tasks.day(first).where((t) => t['text'] == 'Stretch').single;
    expect((stretch['repeat_type'], stretch['notif_enabled']), ('Weekly', false));
    expect(_Notifications.asked, 1);
    expect(stretch['repeat']['weekdays'], [0, 1, 2, 3, 4]);
  });

  testWidgets('adding needs some text and a day that has not passed', (tester) async {
    final db = await tester.phone();
    await tester.open(db, const TodayPage());
    await tester.touch(find.byTooltip('Add task'));
    final button = find.widgetWithText(FilledButton, 'Add task');
    for (final text in ['', 'tomorrow', 'Old 2020-01-01']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(button).onPressed, isNull, reason: text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.settle();
    }
    expect(find.textContaining('has passed'), findsOneWidget);
    expect(db.tasks.all(), isEmpty);
  });

  testWidgets('a custom repeat', (tester) async {
    final db = await tester.phone();
    await tester.open(db, const TodayPage());
    await tester.touch(find.byTooltip('Add task'));
    await tester.enterText(find.byType(TextField), 'Water plants');
    await tester.touch(find.widgetWithText(InputChip, 'Repeat'));
    await tester.touch(find.text('Custom'));
    await tester.enterText(find.widgetWithText(TextField, '1'), '3');
    await tester.touch(find.text('Days'));
    await tester.touch(find.text('After a number of times'));
    await tester.enterText(find.widgetWithText(TextField, '10'), '4');
    await tester.pumpAndSettle();
    expect(find.text('Every 3 days, 4 times'), findsOneWidget);
    await tester.touch(find.text('Done'));
    await tester.touch(find.widgetWithText(FilledButton, 'Add task'));
    expect(
      [
        for (var i = 0; i < 13; i++)
          if (_texts(db, _day(i)).isNotEmpty) i,
      ],
      [0, 3, 6, 9],
    );
  });

  testWidgets('ticks tasks and subtasks', (tester) async {
    final db = await tester.phone({
      today(): [
        _task('Pack', subtasks: ['Shirts', 'Charger']),
        _task('Read'),
      ],
    });
    await tester.open(db, const TodayPage());
    expect(find.text('0 of 4 done'), findsOneWidget);
    Finder box(String label) => find.byWidgetPredicate((w) => w is Checkbox && w.semanticLabel == label);
    await tester.touch(box('Shirts'));
    expect(find.text('1 of 4 done'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    await tester.touch(box('Pack'));
    expect(find.text('3 of 4 done'), findsOneWidget);
    expect(subtasksOf(db.tasks.day(today()).first).every((s) => s['completed'] == true), isTrue);
    expect(find.text('Charger'), findsNothing);
    await tester.touch(find.text('2/2'));
    expect(find.text('Charger'), findsOneWidget);
  });

  testWidgets('edits a task', (tester) async {
    final db = await tester.phone({
      today(): [
        _task('Pack', subtasks: ['Shirts', 'Charger']),
      ],
    });
    await tester.open(db, const TodayPage());
    await tester.touch(find.text('Pack'));
    await tester.enterText(find.widgetWithText(TextField, 'Pack'), 'Pack the bag');
    await tester.touch(find.byTooltip('Remove subtask').first);
    await tester.touch(find.text('Add subtask'));
    await tester.enterText(find.widgetWithText(TextField, 'Subtask').last, 'Book');
    final handle = find.byIcon(Icons.drag_indicator).last;
    await tester.ensureVisible(handle);
    await tester.timedDrag(handle, const Offset(0, -80), const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.touch(find.byType(Switch));
    await tester.touch(find.text('Save'));
    final task = db.tasks.day(today()).single;
    expect((task['text'], task['notif_enabled'], task['notif_time']), ('Pack the bag', true, '09:00'));
    expect(subtasksOf(task).map((s) => s['text']), ['Book', 'Charger']);
    expect(find.text('9:00 AM'), findsOneWidget);
    expect(_Notifications.asked, 1);
  });

  testWidgets('swiping deletes, and Undo brings it back', (tester) async {
    final db = await tester.phone({
      today(): [_task('One'), _task('Two')],
    });
    await tester.open(db, const TodayPage());
    await tester.drag(find.text('One'), const Offset(-400, 0));
    await tester.settle();
    expect(_texts(db, today()), ['Two']);
    expect(db.trash.all().single['label'], 'One');
    await tester.touch(find.text('Undo'));
    expect(_texts(db, today()), ['One', 'Two']);
    expect(find.text('One'), findsOneWidget);
    await tester.runAsync(() => db.tasks.saveDay(today(), [_task('Last')]));
    await tester.pumpAndSettle();
    await tester.touch(find.text('Last'));
    await tester.touch(find.byTooltip('Delete task'));
    expect(find.text('Nothing planned for today'), findsOneWidget);
    await tester.touch(find.text('Undo'));
    expect(find.text('Last'), findsOneWidget);
  });

  testWidgets('a repeating task is deleted or renamed for this day or from this day on', (tester) async {
    final db = await tester.phone();
    await tester.runAsync(() => TaskController(db).add(today(), 'Stretch', repeat: repeatRule('daily', count: 4)));
    await tester.open(db, const TodayPage());
    int left() => db.tasks.all().where((d) => tasksOf(d).isNotEmpty).length;

    await tester.touch(find.text('Stretch'));
    await tester.enterText(find.widgetWithText(TextField, 'Stretch'), 'Yoga');
    await tester.touch(find.text('Save'));
    await tester.touch(find.text('This and following days'));
    expect([for (var i = 0; i < 4; i++) _texts(db, _day(i)).single], everyElement('Yoga'));

    await tester.drag(find.text('Yoga'), const Offset(-400, 0));
    await tester.settle();
    await tester.tapAt(const Offset(10, 10));
    await tester.settle();
    expect((left(), find.text('Yoga').evaluate().length), (4, 1));

    await tester.drag(find.text('Yoga'), const Offset(-400, 0));
    await tester.settle();
    await tester.touch(find.text('This and following days'));
    expect(left(), 0);
    await tester.touch(find.text('Undo'));
    expect(left(), 4);

    await tester.drag(find.text('Yoga'), const Offset(-400, 0));
    await tester.settle();
    await tester.touch(find.text('Only this day'));
    expect(left(), 3);
  });

  testWidgets("yesterday's tasks can be moved to today, and today's copied to tomorrow", (tester) async {
    final db = await tester.phone({
      _day(-1): [_task('Post letter'), _task('Old', done: true)],
    });
    await tester.open(db, const TodayPage());
    expect(find.text('1 task left from yesterday'), findsOneWidget);
    await tester.touch(find.text('Move to today'));
    expect((_texts(db, today()).single, _texts(db, _day(-1)).single), ('Post letter', 'Old'));
    expect(find.text('1 task left from yesterday'), findsNothing);

    await tester.touch(find.byTooltip('More'));
    await tester.touch(find.text('Copy to tomorrow'));
    expect(_texts(db, _day(1)), ['Post letter']);
    await tester.touch(find.byTooltip('More'));
    expect(find.text('Copied to tomorrow'), findsOneWidget);
  });

  testWidgets('the calendar switches days and months', (tester) async {
    final now = dateOnly(DateTime.now());
    final other = now.day == 10 ? 11 : 10, next = DateTime(now.year, now.month + 1, other);
    final db = await tester.phone({
      dateKey(now): [_task('Here')],
      dateKey(next): [_task('Later', done: true)],
    });
    await tester.open(db, const CalendarPage());
    Finder cell(DateTime day) => find.descendant(
      of: find.byWidgetPredicate((w) => w is MonthGrid && w.month == DateTime(day.year, day.month)),
      matching: find.text('${day.day}'),
    );
    expect(find.text('Here'), findsOneWidget);
    await tester.touch(find.byTooltip('Next month'));
    expect(find.text('Here'), findsNothing);
    await tester.tap(cell(next).first);
    await tester.settle();
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('1 of 1 done'), findsOneWidget);

    await tester.touch(find.byTooltip('Add task'));
    await tester.enterText(find.byType(TextField), 'Pay rent');
    await tester.touch(find.widgetWithText(FilledButton, 'Add task'));
    expect(_texts(db, dateKey(next)), ['Later', 'Pay rent']);

    await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await tester.settle();
    expect(find.text('Here'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tester.touch(find.byTooltip('Previous month'));
    }
    expect(find.byTooltip('Add task'), findsNothing);
    await tester.touch(find.byTooltip('Go to today'));
    expect(find.text('Here'), findsOneWidget);
    expect(find.text(friendlyDate(now)), findsOneWidget);
  });

  testWidgets('the calendar can open on a given day', (tester) async {
    final day = DateTime(2025, 3, 14);
    final db = await tester.phone({
      dateKey(day): [_task('Long ago')],
    });
    await tester.open(db, CalendarPage(date: day));
    expect(find.text('Long ago'), findsOneWidget);
    expect(find.text('March 2025'), findsOneWidget);
  });

  testWidgets('the dashboard follows the period', (tester) async {
    final db = await tester.phone({
      today(): [_task('a', done: true), _task('b')],
      _day(-400): [_task('old', done: true)],
    });
    await tester.open(db, const DashboardPage());
    await tester.touch(find.text('Today'));
    expect(find.text('1 done, 1 open'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    await tester.touch(find.text('All time'));
    expect(find.text('2 done, 1 open'), findsOneWidget);
    expect(find.textContaining('over 26 weeks'), findsOneWidget);
    await tester.touch(find.text('Custom'));
    expect(find.byIcon(Icons.date_range_outlined), findsOneWidget);
  });

  for (final (size, scale) in const [(Size(320, 640), 2.0), (Size(1100, 800), 1.0), (Size(800, 500), 2.0)]) {
    testWidgets('everything fits ${size.width.round()}x${size.height.round()} with text x$scale', (tester) async {
      final db = await tester.phone({
        _day(-1): [for (var i = 0; i < 5; i++) _task('Something long that was left over from yesterday $i')],
        today(): [
          _task(
            'A task with quite a long name that needs several lines on a small phone',
            subtasks: ['A subtask that is also far from short', 'Short'],
            more: {
              'notif_enabled': true,
              'notif_time': '18:30',
              'urls': ['https://example.com/a/very/long/address'],
            },
          ),
        ],
      });
      await tester.runAsync(
        () => TaskController(db).add(
          today(),
          'Repeats',
          repeat: repeatRule('weekly', interval: 2, weekdays: [0, 2, 3, 5], count: 12),
          time: '10:00',
        ),
      );
      Future<void> open(Widget page) => tester.open(
        db,
        KeyedSubtree(key: UniqueKey(), child: page),
        size: size,
        textScale: scale,
      );

      await open(const TodayPage());
      await tester.touch(find.byTooltip('Add task'));
      await tester.enterText(find.byType(TextField), 'Review every 2 weeks on mon, thu until 31 mar 6pm');
      await tester.pumpAndSettle();
      await tester.touch(find.byWidgetPredicate((w) => w is InputChip && w.tooltip == 'Repeat'));
      await tester.touch(find.text('Custom'));
      for (final unit in ['Months', 'Years', 'Weeks']) {
        await tester.touch(find.text(unit));
      }
      await tester.touch(find.text('After a number of times'));
      for (var i = 0; i < 3; i++) {
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
      }
      await tester.scrollUntilVisible(
        find.textContaining('A task with quite'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.textContaining('A task with quite'));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getTopLeft(find.textContaining('A task with quite')) + const Offset(5, 5));
      await tester.settle();
      await tester.touch(find.text('Add subtask'));
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      await open(const CalendarPage());
      await tester.touch(find.byTooltip('Next month'));
      await open(const DashboardPage());
      await tester.touch(find.text('All time'));
    });
  }

  testWidgets('turning the phone keeps the calendar where it was', (tester) async {
    final db = await tester.phone();
    await tester.open(db, const CalendarPage());
    await tester.touch(find.byTooltip('Next month'));
    String title() =>
        '${tester.widget<Text>(find.descendant(of: find.byType(AppBar), matching: find.byType(Text)).first).semanticsLabel}';
    final before = title();
    await tester.open(db, const CalendarPage(), size: const Size(915, 412));
    expect(title(), before);
    expect(tester.takeException(), isNull);
    final now = DateTime.now();
    expect(tester.widget<MonthGrid>(find.byType(MonthGrid)).month, DateTime(now.year, now.month + 1));
  });
}
