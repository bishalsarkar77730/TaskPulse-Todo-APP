import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/services/notification_platform.dart';
import 'package:taskpulse/services/notifications.dart';
import 'package:taskpulse/services/planner.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart' as tz;

import 'support.dart';

late tz.Location india, newYork;
tz.TZDateTime at(int hour, [int minute = 0, int day = 16]) => tz.TZDateTime(india, 2026, 12, day, hour, minute);

Json task(String time, {String id = 't', bool completed = false, bool on = true, String text = 'Call Ravi'}) => {
  'id': id,
  'text': text,
  'completed': completed,
  'notif_enabled': on,
  'notif_time': time,
};

Json day(String date, List<Json> tasks) => {'date': date, 'tasks': tasks};

Json dailyAt(String time, {List<int> days = const [], String id = 'd', Json more = const {}}) => {
  'id': id,
  'text': 'Stretch',
  'enabled': true,
  'mode': 'daily',
  'time': time,
  'days': days,
  ...more,
};

Json every(int minutes, {String from = '2026-12-16T09:00:30.5', String id = 'i', Json more = const {}}) => {
  'id': id,
  'text': 'Water',
  'enabled': true,
  'mode': 'interval',
  'interval': minutes,
  'last_triggered': from,
  ...more,
};

List<String> times(Iterable<Planned> planned) => [
  for (final p in planned) '${p.at.day} ${'${p.at.hour}'.padLeft(2, '0')}:${'${p.at.minute}'.padLeft(2, '0')}',
];

const noQuiet = PlanSettings(quiet: false);

class FakePlatform implements NotificationPlatform {
  final waiting = <int, Planned>{};
  final shown = <String>[];
  var allowed = true, answer = true, asked = 0, scheduled = 0, cleared = 0;

  @override
  Future<void> start() async {}
  @override
  Future<tz.Location> location() async => india;
  @override
  Future<bool> isAllowed() async => allowed;
  @override
  Future<bool> ask() async {
    asked++;
    return allowed = answer;
  }

  @override
  Future<void> openSettings() async {}
  @override
  Future<Map<int, String?>> pending() async => {for (final p in waiting.values) p.id: p.signature};
  @override
  Future<void> schedule(Planned notification) async {
    scheduled++;
    waiting[notification.id] = notification;
  }

  @override
  Future<void> cancel(int id) async => waiting.remove(id);
  @override
  Future<void> cancelAll() async {
    cleared++;
    waiting.clear();
  }

  @override
  Future<void> show(int id, String title, String body) async => shown.add(body);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    initializeTimeZones();
    india = tz.getLocation('Asia/Kolkata');
    newYork = tz.getLocation('America/New_York');
  });

  group('tasks', () {
    test('ring at their date and time, unless done, off, past or without a valid time', () {
      final planned = plan(
        at(9),
        [
          day('2026-12-15', [task('10:00', id: 'yesterday')]),
          day('2026-12-16', [
            task('08:59', id: 'past'),
            task('09:00', id: 'this minute'),
            task('10:30'),
            task('11:00', id: 'done', completed: true),
            task('12:00', id: 'off', on: false),
            task('nonsense', id: 'broken'),
            {'id': 'plain', 'text': 'No reminder'},
          ]),
          day('2027-01-02', [task('07:15', text: '')]),
        ],
        [],
        const PlanSettings(),
      );
      expect(times(planned), ['16 10:30', '2 07:15']);
      expect(planned.map((p) => '${p.title}: ${p.body}'), ['Task at 10:30 AM: Call Ravi', 'Task at 7:15 AM: Task']);
    });

    test('ring in quiet hours too: somebody chose that time', () {
      final planned = plan(
        at(21),
        [
          day('2026-12-17', [task('05:30')]),
        ],
        [dailyAt('23:00')],
        const PlanSettings(),
      );
      expect(times(planned).take(2), ['16 23:00', '17 05:30']);
    });
  });

  group('daily reminders', () {
    test('roll over midnight and month ends', () {
      final planned = plan(at(23, 59, 30), [], [dailyAt('00:00'), dailyAt('23:59', id: 'now')], noQuiet);
      expect(times(planned).take(4), ['31 00:00', '31 23:59', '1 00:00', '1 23:59']);
    });

    test('keep to their weekdays', () {
      final planned = plan(at(10), [], [
        dailyAt('09:00', days: [2, 4]),
      ], noQuiet);
      expect(times(planned).take(4), ['18 09:00', '23 09:00', '25 09:00', '30 09:00']);
      expect(planned.every((p) => p.at.weekday == DateTime.wednesday || p.at.weekday == DateTime.friday), isTrue);
    });

    test('skip a day already done on the PC', () {
      final planned = plan(at(8), [], [
        dailyAt('09:00', more: {'last_fired_date': '2026-12-16'}),
      ], noQuiet);
      expect(times(planned).first, '17 09:00');
    });

    test('a broken time never rings, a missing one means 9:00', () {
      expect(plan(at(8), [], [dailyAt('25:00')], noQuiet), isEmpty);
      expect(times(plan(at(8), [], [dailyAt('09:00')..remove('time')], noQuiet)).first, '16 09:00');
    });

    test('keep their clock time when daylight saving starts and ends', () {
      tz.TZDateTime local(int month, int day, int hour) => tz.TZDateTime(newYork, 2026, month, day, hour);
      final spring = plan(local(3, 7, 12), [], [dailyAt('09:00')], noQuiet);
      expect(times(spring).take(2), ['8 09:00', '9 09:00']);
      expect(spring.first.at.difference(local(3, 7, 9)).inHours, 23);
      final autumn = plan(local(10, 31, 12), [], [dailyAt('09:00')], noQuiet);
      expect(autumn.first.at.difference(local(10, 31, 9)).inHours, 25);
      final gap = plan(local(3, 7, 12), [], [dailyAt('02:30')], noQuiet);
      expect(times(gap).take(2), ['8 03:30', '9 02:30']);
      final twice = plan(local(10, 31, 12), [], [dailyAt('01:30')], noQuiet);
      expect(times(twice).take(2), ['1 01:30', '2 01:30']);
    });
  });

  group('habits', () {
    Json habit(String time, {List<int> days = const [], Json more = const {}}) => {
      'id': 'h',
      'name': 'Read',
      'goal': 'Finish one book a month',
      'reminder_time': time,
      'days': days,
      ...more,
    };
    List<Planned> ring(tz.TZDateTime now, Json habit) => plan(now, [], [], const PlanSettings(), habits: [habit]);

    test('ring on planned days with the reason, in quiet hours too', () {
      final planned = ring(at(8), habit('23:00', days: [2, 4]));
      expect(times(planned).take(3), ['16 23:00', '18 23:00', '23 23:00']);
      expect('${planned.first.title}: ${planned.first.body}', 'Read: Finish one book a month');
      expect(ring(at(8), habit('09:00', more: {'goal': ''})).first.body, 'Not checked in yet today.');
    });

    test('rest today when checked in or skipped, and go on tomorrow', () {
      for (final field in ['checkins', 'skips']) {
        expect(
          times(
            ring(
              at(8),
              habit(
                '09:00',
                more: {
                  field: ['2026-12-16'],
                },
              ),
            ),
          ).first,
          '17 09:00',
        );
      }
      expect(
        times(
          ring(
            at(8),
            habit(
              '09:00',
              more: {
                'checkins': ['2026-12-15'],
              },
            ),
          ),
        ).first,
        '16 09:00',
      );
    });

    test('stay silent without a time', () {
      for (final time in ['', 'x', '25:00']) {
        expect(ring(at(8), habit(time)), isEmpty);
      }
      expect(ring(at(8), habit('09:00')..remove('reminder_time')), isEmpty);
    });
  });

  group('interval reminders', () {
    test('keep in step with the PC', () {
      expect(times(plan(at(10, 5), [], [every(20)], noQuiet)).take(3), ['16 10:20', '16 10:40', '16 11:00']);
      expect(times(plan(at(10, 5), [], [every(20, from: '2026-12-16T12:10:00')], noQuiet)).first, '16 10:10');
      expect(times(plan(at(10, 5), [], [every(45, from: 'nonsense')], noQuiet)).first, '16 10:30');
      expect(
        times(
          plan(at(10, 5), [], [
            every(20, more: {'interval': 'x'}),
          ], noQuiet),
        ).first,
        '16 10:20',
      );
    });

    test('pause in quiet hours across midnight', () {
      final planned = plan(at(21, 5), [], [every(20)], const PlanSettings());
      expect(times(planned).take(4), ['16 21:20', '16 21:40', '17 07:00', '17 07:20']);
    });

    test('quiet hours within a day, and none when both ends are equal', () {
      const lunch = PlanSettings(quietStart: (12, 0), quietEnd: (13, 0));
      expect(times(plan(at(11, 35), [], [every(30)], lunch)).take(2), ['16 13:00', '16 13:30']);
      const none = PlanSettings(quietStart: (12, 0), quietEnd: (12, 0));
      expect(times(plan(at(11, 35), [], [every(30)], none)).first, '16 12:00');
    });

    test('a rare one that falls in quiet hours waits for morning instead of never ringing', () {
      final late = every(1440, from: '2026-12-15T23:00:00');
      expect(times(plan(at(20), [], [late], const PlanSettings())).take(2), ['17 07:00', '18 07:00']);
      expect(times(plan(at(23, 30), [], [late], const PlanSettings())).first, '17 07:00');
      expect(times(plan(at(6), [], [late], const PlanSettings())).first, '16 07:00');
    });

    test('rest for the day when done for today on the PC', () {
      final planned = plan(at(10), [], [
        every(60, more: {'done_date': '2026-12-16'}),
      ], const PlanSettings());
      expect(times(planned).first, '17 07:00');
    });

    test('count real minutes through a daylight saving change', () {
      final now = tz.TZDateTime(newYork, 2026, 3, 8, 1, 10);
      final planned = plan(now, [], [every(60, from: '2026-03-08T00:30:00')], noQuiet);
      expect(times(planned).take(2), ['8 01:30', '8 03:30']);
    });
  });

  group('the list', () {
    test('is empty when off, and leaves out reminders that are off', () {
      final tasks = [
        day('2026-12-16', [task('10:30')]),
      ];
      expect(plan(at(9), tasks, [every(20)], const PlanSettings(enabled: false)), isEmpty);
      expect(
        plan(at(9), [], [
          every(20, more: {'enabled': false}),
          dailyAt('10:00', more: {'enabled': false}),
        ], noQuiet),
        isEmpty,
      );
    });

    test('holds the soonest 60, and frequent ones never push out what has a time', () {
      final later = [
        for (var i = 1; i <= 5; i++) day('2027-02-0$i', [task('08:00', id: '$i')]),
      ];
      final planned = plan(at(9), later, [every(1), every(2, id: 'j')], noQuiet);
      expect(planned, hasLength(maxPlanned));
      expect(planned.where((p) => p.kind == PlannedKind.task), hasLength(5));
      expect(planned.map((p) => p.at), orderedEquals(planned.map((p) => p.at).toList()..sort()));

      final many = [
        day('2026-12-17', [
          for (var h = 0; h < 24; h++)
            for (var m = 0; m < 60; m += 5) task('$h:$m', id: '$h$m'),
        ]),
      ];
      final soonest = plan(at(9), many, [], noQuiet);
      expect(soonest, hasLength(maxPlanned));
      expect(times(soonest).last, '17 04:55');
    });

    test('ids are stable, different and positive 32-bit numbers', () {
      List<Planned> make(int minute) => plan(
        at(9, minute),
        [
          day('2026-12-16', [task('12:00'), task('12:00', id: 'u')]),
        ],
        [every(20), dailyAt('13:00')],
        const PlanSettings(),
      );
      final first = make(1), second = make(2);
      expect(first.map((p) => (p.id, p.signature)), second.map((p) => (p.id, p.signature)));
      expect(first.map((p) => p.id).toSet(), hasLength(first.length));
      expect(first.every((p) => p.id > 0 && p.id < 1 << 31), isTrue);
    });
  });

  group('the service', () {
    late AppDatabase db;
    late FakePlatform platform;
    late NotificationService service;

    setUp(() async {
      db = await signedInPhone();
      platform = FakePlatform();
      service = NotificationService(db, platform: platform, now: () => at(9));
    });
    tearDown(() => service.dispose());

    test('follows changes, and hands over only what is new', () async {
      await db.tasks.saveDay('2026-12-16', [task('10:30')]);
      await service.start();
      await service.sync();
      expect(times(platform.waiting.values), ['16 10:30']);

      await db.tasks.saveDay('2026-12-16', [task('10:30'), task('11:00', id: 'u')]);
      await service.sync();
      expect(platform.scheduled, 2);

      await db.tasks.saveDay('2026-12-16', [
        task('10:30', text: 'Call Meera'),
        task('11:00', id: 'u', completed: true),
      ]);
      await service.sync();
      expect(platform.waiting.values.map((p) => p.body), ['Call Meera']);

      await service.setEnabled(false);
      await service.sync();
      expect(platform.waiting, isEmpty);
    });

    test('works by itself a moment after a change', () async {
      await service.start();
      await db.reminders.save(dailyAt('10:00'));
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      expect(platform.waiting, isNotEmpty);
    });

    test('a habit checked in on another device doesn\'t ring', () async {
      final habit = await db.habits.save({'name': 'Read', 'reminder_time': '10:00', 'checkins': <String>[]});
      await service.start();
      await service.sync();
      expect(times(platform.waiting.values).first, '16 10:00');
      await db.habits.save({
        ...habit,
        'checkins': ['2026-12-16'],
      });
      await service.sync();
      expect(times(platform.waiting.values).first, '17 10:00');
    });

    test('clears everything when signed out', () async {
      await db.reminders.save(dailyAt('10:00'));
      await service.start();
      await service.sync();
      expect(platform.waiting, isNotEmpty);
      db.userId = null;
      await service.sync();
      expect(platform.waiting, isEmpty);
      expect(platform.cleared, 1);
    });

    test('never writes to reminders', () async {
      await db.reminders.save(every(20));
      final before = db.reminders.all();
      await service.start();
      await service.sync();
      expect(platform.waiting, isNotEmpty);
      expect(db.reminders.all(), before);
    });

    test('asks once, in context, and remembers a no', () async {
      platform
        ..allowed = false
        ..answer = false;
      await db.reminders.save(dailyAt('10:00'));
      await service.start();
      await service.sync();
      expect(platform.asked, 0, reason: 'not at launch');
      expect(service.permission.value, NotificationPermission.notAsked);
      expect(platform.waiting, isEmpty);

      await service.askOnce();
      await service.askOnce();
      expect(platform.asked, 1);
      expect(service.permission.value, NotificationPermission.denied);
      expect(await service.sendTest(), isFalse);

      platform.answer = true;
      expect(await service.requestPermission(), isTrue);
      expect(platform.waiting, isNotEmpty);
      expect(await service.sendTest(), isTrue);
      expect(platform.shown, hasLength(1));
    });

    test('says until when frequent reminders are lined up', () async {
      await service.start();
      await db.reminders.save(dailyAt('10:00'));
      await service.sync();
      expect(service.repeatsUntil.value, isNull);
      await db.reminders.save(every(20));
      await service.sync();
      final until = service.repeatsUntil.value!;
      expect(dateKey(until), '2026-12-17');
    });

    test('quiet hours are kept on the phone', () async {
      expect(service.quietHours, (on: true, start: '22:00', end: '07:00'));
      await service.setQuietHours(on: false, start: '21:30', end: '06:00');
      expect(service.quietHours, (on: false, start: '21:30', end: '06:00'));
      await db.reminders.save(every(60));
      await service.start();
      await service.sync();
      expect(times(platform.waiting.values), contains('17 03:00'));
    });
  });
}
