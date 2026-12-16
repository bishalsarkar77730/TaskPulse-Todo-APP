// The home screen widgets' data, ticks made there, forms opened from there,
// and the app working without a screen.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/tasks.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/main.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/store.dart';
import 'package:taskpulse/models/sync.dart';
import 'package:taskpulse/pages/notes/note_editor.dart';
import 'package:taskpulse/pages/work_mode/work_mode_page.dart';
import 'package:taskpulse/services/app_host.dart';
import 'package:taskpulse/services/app_services.dart';
import 'package:taskpulse/services/home_widgets.dart';
import 'package:taskpulse/services/work_mode.dart';
import 'package:taskpulse/services/work_platform.dart';

import 'app_test.dart' show QuietNotifications;
import 'support.dart';

class FakeWidgets implements WidgetPlatform {
  final saved = <Json?>[]; // null: cleared
  var waiting = <Json>[];
  final checks = <bool>[];
  String? action;
  void Function()? launched;

  /// The app ended before the phone forgot the ticks.
  bool forgetful = false;

  Json? get shown => saved.last;

  @override
  set onLaunch(void Function()? listener) => launched = listener;
  @override
  Future<bool> save(Json days) async {
    saved.add(days);
    return true;
  }

  @override
  Future<bool> clear() async {
    saved.add(null);
    waiting = [];
    return true;
  }

  @override
  Future<List<Json>> ticks() async => [...waiting];
  @override
  Future<void> taken(List<Json> ticks) async {
    if (!forgetful) waiting = [...waiting.where((t) => !ticks.any((o) => sameJson(o, t)))];
  }

  @override
  Future<String?> takeLaunchAction() async {
    final taken = action;
    action = null;
    return taken;
  }

  @override
  Future<void> checkRegularly(bool on) async => checks.add(on);
}

/// An Android phone with notification access.
class FakeWork implements WorkPlatform {
  bool access = true;
  List<FocusMode> modes = [presets.first.copyWith(apps: {'com.chat'})];
  final calls = <String>[];
  void Function()? changed;

  @override
  bool get silences => true;
  @override
  set onChanged(void Function()? listener) => changed = listener;
  @override
  Future<Json> state() async => {
        'supported': true,
        'access': access,
        'connected': true,
        'modes': [for (final m in modes) m.toMap()],
        'lastMode': modes.first.id,
      };
  @override
  Future<Object?> invoke(String method, [Json arguments = const {}]) async {
    calls.add('$method ${arguments['by']}');
    return true;
  }
}

Json tick(String id, {bool done = true, String? date, DateTime? at}) =>
    {'date': date ?? today(), 'id': id, 'done': done, 'at': (at ?? DateTime.now()).millisecondsSinceEpoch};

/// Ticks have milliseconds, stamps microseconds.
Future<void> later() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Json taskOf(AppDatabase db, Object? id) => db.tasks.day(today()).firstWhere((t) => t['id'] == id);

  group('what the widget gets', () {
    test('today and the next week, and only what it shows', () async {
      final db = await signedInPhone(), tasks = TaskController(db);
      final now = DateTime.now();
      final call = (await tasks.add(today(), 'Call Ravi', time: '15:30'))!;
      await tasks.add(today(), 'Water the plants');
      await tasks.update(today(), '${call['id']}', subtasks: (before: [], after: [newSubtask('Find the number')]));
      await tasks.add(dateKey(addDays(now, 7)), 'In a week');
      await tasks.add(dateKey(addDays(now, 8)), 'Later');
      await db.spends.save({'name': 'Lunch', 'amount': 120});

      final days = widgetDays(db, now);
      expect(days.keys, [for (var i = 0; i <= 7; i++) dateKey(addDays(now, i))]);
      expect(days[today()], [
        {'id': call['id'], 'text': 'Call Ravi', 'time': '3:30 PM', 'done': false, 'subtasks': 1, 'subtasksDone': 0},
        {'id': isA<String>(), 'text': 'Water the plants', 'time': null, 'done': false, 'subtasks': 0, 'subtasksDone': 0},
      ]);
      expect('$days', contains('In a week'));
      expect('$days', isNot(contains('Lunch')));
    });

    test('is sent once per change, and goes away at sign-out', () async {
      final db = await signedInPhone(), phone = FakeWidgets(), widgets = HomeWidgets(db, platform: phone);
      addTearDown(widgets.dispose);
      widgets.start(visible: true);
      await widgets.push();
      db.changed();
      await widgets.push();
      expect(phone.saved, hasLength(1));

      await TaskController(db).add(today(), 'Call Ravi');
      await Future<void>.delayed(const Duration(milliseconds: 700)); // by itself
      expect('${phone.shown}', contains('Call Ravi'));

      phone.waiting = [tick('whatever')];
      await db.auth.signOut();
      await widgets.push();
      expect(phone.shown, isNull);
      expect(phone.waiting, isEmpty);
      expect(await widgets.applyTicks(), 0);
    });
  });

  group('ticks from the home screen', () {
    late AppDatabase db;
    late FakeWidgets phone;
    late HomeWidgets widgets;
    late String id;

    setUp(() async {
      db = await signedInPhone();
      phone = FakeWidgets();
      widgets = HomeWidgets(db, platform: phone);
      id = '${(await TaskController(db).add(today(), 'Call Ravi'))!['id']}';
      await later();
    });

    test('are applied, shown and forgotten', () async {
      phone.waiting = [tick(id)];
      expect(await widgets.applyTicks(), 1);
      expect(taskOf(db, id)['completed'], isTrue);
      expect((phone.shown![today()] as List).single['done'], isTrue);
      expect(phone.waiting, isEmpty);
    });

    test('count once, even if the app ended before the phone forgot them', () async {
      phone
        ..forgetful = true
        ..waiting = [tick(id)];
      expect(await widgets.applyTicks(), 1);
      await later();
      await TaskController(db).toggle(today(), id, false); // unticked in the app since
      expect(await HomeWidgets(db, platform: phone).applyTicks(), 0);
      expect(taskOf(db, id)['completed'], isFalse);
    });

    test('from two places at once count once', () async {
      phone.waiting = [tick(id)];
      final changed = await Future.wait([widgets.applyTicks(), widgets.applyTicks(synced: true)]);
      expect(changed, [1, 0]);
    });

    test('lose against a later change, and may be for a task that is gone', () async {
      phone.waiting = [tick(id, at: DateTime.now().subtract(const Duration(hours: 1))), tick('gone')];
      expect(await widgets.applyTicks(), 0);
      expect(taskOf(db, id)['completed'], isFalse);
      expect(phone.waiting, isEmpty);
    });

    test('a tick made meanwhile stays for the next round', () async {
      final other = '${(await TaskController(db).add(today(), 'Other'))!['id']}';
      await later();
      phone.waiting = [tick(id)];
      final applying = widgets.applyTicks();
      scheduleMicrotask(() => phone.waiting.add(tick(other)));
      await applying;
      await widgets.applyTicks();
      expect([taskOf(db, id)['completed'], taskOf(db, other)['completed']], [true, true]);
    });
  });

  group('in the background', () {
    late MemoryRemote server;
    late FakeWork work;
    late FakeWidgets phone;
    late AppDatabase db;
    late AppServices services;

    setUp(() async {
      server = MemoryRemote();
      work = FakeWork();
      phone = FakeWidgets();
      db = await signedInPhone(openRemote: server.open);
      services = AppServices(db,
          notifications: QuietNotifications(db),
          workMode: WorkMode(db, platform: work),
          widgets: HomeWidgets(db, platform: phone));
      addTearDown(() {
        services.dispose();
        db.sync.dispose();
      });
      await services.start(visible: false);
    });

    test('a tick reaches the other devices', () async {
      final id = '${(await TaskController(db).add(today(), 'Call Ravi'))!['id']}';
      db.sync.configure('mongodb://mine');
      await later();
      phone.waiting = [tick(id)];
      expect(await services.runInBackground(), isFalse);
      final day = server.collections[db.tasks.name]!.single;
      expect((day['tasks'] as List).single['completed'], isTrue);
    });

    test('a later change on another device wins over a tick', () async {
      final id = '${(await TaskController(db).add(today(), 'Call Ravi'))!['id']}';
      db.sync.configure('mongodb://mine');
      await db.sync.syncNow();
      await later();
      phone.waiting = [tick(id)];
      final day = plain(server.collections[db.tasks.name]!.single) as Json, stamp = '2099-01-01T00:00:00';
      day['updated_at'] = stamp;
      (day['tasks'] as List).single.addAll({'text': 'Call Asha', 'updated_at': stamp});
      await server.upsertAll(db.tasks.name, [(where: {'date': today(), 'user_id': db.uid}, set: day)]);
      await services.runInBackground(refresh: true);
      expect(taskOf(db, id), containsPair('text', 'Call Asha'));
      expect(taskOf(db, id)['completed'], isFalse);
    });

    test('offline, ticks are applied here and the rest waits', () async {
      final id = '${(await TaskController(db).add(today(), 'Call Ravi'))!['id']}';
      server.offline = true;
      db.sync.configure('mongodb://mine');
      await later();
      phone.waiting = [tick(id)];
      expect(await services.runInBackground(), isTrue);
      expect(taskOf(db, id)['completed'], isTrue);

      server.offline = false;
      expect(await services.runInBackground(), isFalse);
      expect((server.collections[db.tasks.name]!.single['tasks'] as List).single['completed'], isTrue);
    });

    test('without a database nothing waits', () async => expect(await services.runInBackground(), isFalse));

    test('Work mode started on the computer starts here', () async {
      db.sync.configure('mongodb://mine');
      await db.sync.syncNow();
      final now = DateTime.now();
      await server.update(accountsCollection, {'user_id': db.uid}, {
        'last_change': 'new',
        'work_mode': {
          'on': true,
          'mode': 'Work',
          'started_at': now.toIso8601String(),
          'ends_at': now.add(const Duration(hours: 1)).toIso8601String(),
          'changed_at': now.toIso8601String(),
        },
      });
      await services.runInBackground();
      expect(work.calls, contains('start computer'));
    });

    test('checks regularly only while that is useful', () async {
      expect(phone.checks, [false]); // no database
      db.sync.configure('mongodb://mine');
      expect(phone.checks.last, isTrue);
      db.sync.configure('mongodb://mine', enabled: false);
      expect(phone.checks.last, isFalse);
      db.sync.configure('mongodb://mine');
      expect(phone.checks.last, isTrue);
      work.modes = [presets.first.copyWith(apps: const {})];
      await services.workMode.refresh();
      expect(phone.checks.last, isFalse);
      work
        ..modes = [presets.first.copyWith(apps: {'com.chat'})]
        ..access = false;
      await services.workMode.refresh();
      expect(phone.checks.last, isFalse);
      work.access = true;
      await services.workMode.refresh();
      expect(phone.checks.last, isTrue);
      await db.auth.signOut();
      expect(phone.checks.last, isFalse);
      expect(phone.checks, [false, true, false, true, false, true, false]); // told only about changes
    });
  });

  group('one engine', () {
    late Directory folder;
    late FakeWidgets phone;
    late AppHost host;
    var opened = 0, settled = 0, locked = false;

    Future<LocalStore> openStore() async {
      if (locked) throw PlatformException(code: 'locked');
      opened++;
      return LocalStore.openAt(folder.path, name: 'host');
    }

    AppHost create({required bool background}) => AppHost(
          background: background,
          openStore: openStore,
          createServices: (db) => AppServices(db,
              notifications: QuietNotifications(db),
              workMode: WorkMode(db, platform: FakeWork()),
              widgets: HomeWidgets(db, platform: phone)),
          settle: () async => settled++,
        );

    Future<Object?> call(String method, [Object? argument]) => host.handle(MethodCall(method, argument));

    setUp(() async {
      folder = await Directory.systemTemp.createTemp('taskpulse-host-');
      opened = settled = 0;
      locked = false;
      phone = FakeWidgets();
      final store = await LocalStore.openAt(folder.path, name: 'host');
      await store.setSetting('accounts', {
        'u': {'user_id': 'u', 'name': 'Asha', 'email': 'a@example.com', 'updated_at': nowIso(), 'pwd_hash': 'x'}
      });
      await store.setSetting('signed_in_user', 'u');
      await store.close();
      host = create(background: true);
    });
    tearDown(() => host.close());

    test('background work opens the store without pages, and closes it', () async {
      expect(await call('run', false), {'waiting': false});
      expect(host.shown, isFalse);
      final id = '${(await TaskController(host.services!.db).add(today(), 'Call Ravi'))!['id']}';
      await later();
      phone.waiting = [tick(id)];
      await call('run', false);
      await call('close');
      expect((host.services, opened), (null, 1));

      // All of it was on disk.
      await call('run', false);
      expect(taskOf(host.services!.db, id)['completed'], isTrue);
      expect(opened, 2);
    });

    test('the app opened during background work uses the same store', () async {
      final run = call('run', false), screen = call('screen', true);
      await Future.wait([run, screen]);
      expect((opened, host.shown, host.services != null), (1, true, true));
      await call('screen', false);
      expect(host.shown, isTrue); // until the store is closed
      await call('close');
      expect((host.shown, settled), (false, 1));
    });

    test('opened again while the store is being closed', () async {
      await call('run', false);
      final close = call('close'), screen = call('screen', true);
      await Future.wait([close, screen]);
      expect((opened, host.shown, host.services != null), (2, true, true));
    });

    test('a locked phone is an error the worker can retry, and so can the user', () async {
      locked = true;
      await expectLater(call('run', false), throwsA(isA<PlatformException>()));
      await call('screen', true);
      expect(host.error, isNotNull);
      locked = false;
      await host.open();
      expect((host.error, host.services != null), (null, true));
    });
  });

  testWidgets('there is nothing to see until the app is opened', (tester) async {
    final host = AppHost(background: true, openStore: () async => throw PlatformException(code: 'locked'));
    await tester.pumpWidget(Launcher(host));
    expect(find.byType(MaterialApp), findsNothing);
    await host.handle(const MethodCall('screen', true));
    await tester.pump();
    expect(find.text('Try again'), findsOneWidget);
  });

  group('opened from the home screen', () {
    late AppDatabase db;
    late FakeWidgets phone;

    Future<void> start(WidgetTester tester, String? action, {bool signedIn = true}) async {
      tester.view
        ..physicalSize = const Size(412, 915)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      db = (await tester.runAsync(signedIn ? signedInPhone : newPhone))!;
      phone = FakeWidgets()..action = action;
      await tester.pumpWidget(TaskPulseApp(db,
          notifications: QuietNotifications(db),
          workMode: WorkMode(db, platform: FakeWork()),
          widgets: HomeWidgets(db, platform: phone)));
      await tester.pumpAndSettle();
    }

    for (final (action, expected) in [
      ('add_task', find.text('Add task')),
      ('add_expense', find.text('Add expense')),
      ('add_note', find.byType(NoteEditor)),
      ('work_mode', find.byType(WorkModePage)),
    ]) {
      testWidgets(action, (tester) async {
        await start(tester, null);
        final before = expected.evaluate().length;
        phone.action = action;
        phone.launched!();
        await tester.pumpAndSettle();
        expect(expected.evaluate().length, greaterThan(before));

        final open = expected.evaluate().length;
        phone.action = action; // again, while it is open
        phone.launched!();
        await tester.pumpAndSettle();
        expect(expected.evaluate(), hasLength(open));
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('also when that starts the app', (tester) async {
      await start(tester, 'add_note');
      expect(find.byType(NoteEditor), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('but not while nobody is signed in', (tester) async {
      await start(tester, 'add_note', signedIn: false);
      expect(find.byType(NoteEditor), findsNothing);
      expect(phone.action, isNull); // nor right after signing in
      await tester.pumpWidget(const SizedBox());
    });
  });
}
