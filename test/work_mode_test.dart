import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/tasks.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/pages/work_mode/history_page.dart';
import 'package:taskpulse/pages/work_mode/labels.dart';
import 'package:taskpulse/pages/work_mode/mode_editor_page.dart';
import 'package:taskpulse/pages/work_mode/work_mode_button.dart';
import 'package:taskpulse/pages/work_mode/work_mode_page.dart';
import 'package:taskpulse/services/work_mode.dart';
import 'package:taskpulse/services/work_platform.dart';

import 'support.dart';

class Clock {
  DateTime time = DateTime(2026, 12, 16, 14, 30);
  DateTime call() => time;
  void pass(Duration duration) => time = time.add(duration);
}

class Memory {
  Json? state;
  Future<void> write(Json next) async => state = next;
}

LocalWork iphone(Memory memory, Clock clock) =>
    LocalWork(read: () => memory.state, write: memory.write, now: clock.call);

class FakeAndroid extends LocalWork {
  FakeAndroid(Memory memory, Clock clock) : super(read: () => memory.state, write: memory.write, now: clock.call);

  bool access = true, connected = true, role = false, contacts = false, usage = false, overlay = false;
  int version = 35;
  Map<String, int> held = {};
  Json? scheduled;
  Object? picked;
  final calls = <String>[];
  void Function()? changed;

  @override
  bool get silences => true;

  @override
  set onChanged(void Function()? listener) => changed = listener;

  @override
  Future<Json> state() async {
    final state = await super.state();
    return {
      ...state,
      'active': state['active'] ?? scheduled,
      'supported': version >= 26,
      'version': version,
      'access': access,
      'connected': connected,
      'returnsEarly': version >= 30,
      'role': role,
      'contacts': contacts,
      'usage': usage,
      'overlay': overlay,
      'held': held,
    };
  }

  @override
  Future<Object?> invoke(String method, [Json arguments = const {}]) async {
    calls.add(method == 'open' ? 'open ${arguments['screen']}' : method);
    switch (method) {
      case 'apps':
        return [
          {'id': 'com.whatsapp', 'name': 'WhatsApp'},
          {'id': 'com.gmail', 'name': 'Gmail'},
          {'id': 'com.phone', 'name': 'Phone', 'canPause': false},
        ];
      case 'pickContact':
        return picked;
      case 'phones':
        return {
          for (final n in arguments['names'] as List) n: ['+91 98300 12345'],
        };
      case 'askCalls':
        return role = true;
      case 'askContacts':
        return contacts = true;
      case 'addTile':
        return 'added';
      case 'open':
        return null;
      case 'stop' when scheduled != null:
        scheduled = null;
    }
    return super.invoke(method, arguments);
  }
}

Future<void> holdToEnd(WidgetTester tester, [Duration time = const Duration(milliseconds: 4100)]) async {
  await tester.ensureVisible(find.text('Hold to end'));
  final finger = await tester.startGesture(tester.getCenter(find.text('Hold to end')));
  await tester.pump();
  await tester.pump(time);
  await finger.up();
  await tester.pumpAndSettle();
}

void main() {
  late Clock clock;
  late Memory memory;
  late FakeAndroid phone;
  late AppDatabase db;
  late WorkMode work;

  setUp(() {
    clock = Clock();
    memory = Memory();
    phone = FakeAndroid(memory, clock);
  });

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    WorkPlatform? platform,
    Size size = const Size(412, 915),
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    db = (await tester.runAsync(signedInPhone))!;
    work = WorkMode(db, platform: platform ?? phone, now: clock.call);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: db),
          ChangeNotifierProvider.value(value: work),
        ],
        child: MaterialApp(theme: buildTheme(Brightness.light), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    work.dispose();
  }

  final bar = Scaffold(
    appBar: AppBar(title: const Text('Today'), actions: const [WorkModeButton()]),
  );
  final button = find.byType(WorkModeButton);

  void setUpApps([FocusMode Function(FocusMode)? change]) {
    final mode = presets.first.copyWith(apps: {'com.whatsapp'});
    memory.state = {
      'modes': [(change?.call(mode) ?? mode).toMap(), for (final m in presets.skip(1)) m.toMap()],
    };
  }

  Future<void> pass(WidgetTester tester, Duration duration) async {
    clock.pass(duration);
    await tester.pump(duration);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('button', () {
    testWidgets('opens the settings until access and apps are there', (tester) async {
      phone.access = false;
      await open(tester, bar, size: const Size(412, 2000));
      await tap(tester, button);
      expect(work.isOn, false);
      expect(find.text('Allow notification access'), findsOneWidget);
      expect(find.textContaining('Restricted setting'), findsOneWidget);
      await tap(tester, find.text('Open Android settings'));
      expect(phone.calls, contains('open access'));
      phone.access = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Allow notification access'), findsNothing);
      await tap(tester, find.text('Choose apps'));
      await tap(tester, find.text('WhatsApp'));
      expect(work.mode.apps, {'com.whatsapp'});
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Turn on Work for 1 h'), findsOneWidget);
      await close(tester);
    });

    testWidgets('one tap turns it on, one turns it off', (tester) async {
      final handle = tester.ensureSemantics();
      setUpApps();
      await open(tester, bar);
      expect(find.bySemanticsLabel('Work mode is off. Turn on Work'), findsOneWidget);
      expect(
        tester.getSize(find.descendant(of: button, matching: find.byType(InkWell))).shortestSide,
        greaterThanOrEqualTo(44),
      );
      await tap(tester, button);
      expect(work.isOn, true);
      expect(find.text('Work is on until 3:30 PM'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.bySemanticsLabel('Work is on, 1 h left. Turn off'), findsOneWidget);

      clock.pass(const Duration(seconds: 20));
      await tap(tester, button);
      expect(work.isOn, false);
      expect(find.text('Work is off'), findsOneWidget);
      expect(work.history, isEmpty);
      handle.dispose();
      await close(tester);
    });

    testWidgets('counts down and ends by itself, with a summary', (tester) async {
      setUpApps();
      await open(tester, bar);
      await tap(tester, button);
      expect(find.text('1 h'), findsOneWidget);
      await pass(tester, const Duration(minutes: 1, seconds: 1));
      await pass(tester, const Duration(minutes: 1, seconds: 1));
      expect(find.text('58 min'), findsOneWidget);
      await pass(tester, const Duration(minutes: 59));
      expect(work.isOn, false);
      expect(find.text('Work is over'), findsOneWidget);
      expect(find.text('Focused time'), findsOneWidget);
      await tap(tester, find.text('Done'));
      expect(work.summary, isNull);
      expect(work.history.single.minutes, 60);
      await close(tester);
    });

    testWidgets('a long press picks a mode', (tester) async {
      setUpApps();
      memory.state!['modes'][1]['apps'] = ['com.gmail'];
      await open(tester, bar);
      await tester.longPress(button);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Study'));
      expect(work.active?.mode.name, 'Study');
      expect(work.mode.name, 'Study');
      await close(tester);
    });

    testWidgets('says when nothing can be held any more', (tester) async {
      setUpApps();
      await open(tester, bar);
      await tap(tester, button);
      phone.access = false;
      phone.changed!();
      await tester.pumpAndSettle();
      expect(work.needsAttention, true);
      expect(find.byIcon(Icons.warning_amber), findsOneWidget);
      await tap(tester, button);
      expect(work.isOn, true);
      expect(find.text('Apps aren\'t being silenced'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a service that stays away needs attention too', (tester) async {
      setUpApps();
      phone.connected = false;
      await open(tester, bar);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(work.isOn, true);
      expect(work.needsAttention, false);
      await tester.pump(const Duration(seconds: 4));
      expect(work.needsAttention, true);
      phone.connected = true;
      await work.refresh();
      expect(work.needsAttention, false);
      await close(tester);
    });

    testWidgets('shows a schedule as on, and a tap skips it', (tester) async {
      setUpApps();
      final start = DateTime(2026, 12, 16, 9).millisecondsSinceEpoch;
      phone.scheduled = {
        'modeId': 'work',
        'start': start,
        'end': DateTime(2026, 12, 16, 17).millisecondsSinceEpoch,
        'cycleFrom': start,
        'worked': 0,
        'scheduled': true,
      };
      await open(tester, bar);
      expect(find.text('2 h 30 min'), findsOneWidget);
      await tap(tester, button);
      expect(work.isOn, true);
      await holdToEnd(tester);
      expect(work.isOn, false);
      expect(find.text('Work is off until its next scheduled time'), findsOneWidget);
      await close(tester);
    });

    testWidgets('asks for another time when the end has passed', (tester) async {
      setUpApps((m) => m.copyWith(until: () => 14 * 60));
      await open(tester, bar);
      await tap(tester, button);
      expect(work.isOn, false);
      expect(find.textContaining('2:00 PM has passed'), findsWidgets);
      await close(tester);
    });
  });

  group('settings', () {
    testWidgets('people come from contacts or are typed', (tester) async {
      setUpApps();
      phone.picked = {'name': 'Asha Roy', 'phones': <String>[]};
      await open(tester, const ModeEditorPage('work'));
      await tap(tester, find.text('Add from contacts'));
      expect(find.text('Asha Roy'), findsOneWidget);
      await tap(tester, find.text('Add from contacts'));
      expect(find.text('Asha Roy'), findsOneWidget);
      await tap(tester, find.text('Type a name'));
      await tester.enterText(find.byType(TextField), ' Ravi ');
      await tap(tester, find.text('Save'));
      expect(work.mode.people.map((p) => p.name), ['Asha Roy', 'Ravi']);
      await tap(tester, find.byTooltip('Remove Ravi'));
      expect(work.mode.people.single.name, 'Asha Roy');
      await close(tester);
    });

    testWidgets('apps can be searched', (tester) async {
      setUpApps();
      await open(tester, const ModeEditorPage('work'));
      await tap(tester, find.text('Choose apps').first);
      expect(find.text('1 app chosen'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'gma');
      await tester.pumpAndSettle();
      expect(find.text('WhatsApp'), findsNothing);
      await tap(tester, find.text('Gmail'));
      expect(work.mode.apps, {'com.whatsapp', 'com.gmail'});
      await close(tester);
    });

    testWidgets('silencing calls asks for what it needs, only then', (tester) async {
      setUpApps((m) => m.copyWith(people: [(name: 'Asha', phones: const [])]));
      await open(tester, const ModeEditorPage('work'), size: const Size(412, 3000));
      expect(find.text('Allow contacts'), findsNothing);
      await tap(tester, find.text('Silence phone calls'));
      expect(work.needsCallAccess(work.mode), true);
      await tap(tester, find.text('Let TaskPulse check calls'));
      await tap(tester, find.text('Allow contacts'));
      expect(work.needsCallAccess(work.mode), false);
      expect(work.mode.people.single.phones, ['+91 98300 12345']);
      await close(tester);
    });

    testWidgets('pausing apps leaves out the phone', (tester) async {
      setUpApps();
      await open(tester, const ModeEditorPage('work'), size: const Size(412, 3000));
      await tap(tester, find.text('Pause apps'));
      expect(find.text('Allow usage access'), findsOneWidget);
      expect(find.text('Allow display over other apps'), findsOneWidget);
      expect(work.mode.paused, {'com.whatsapp'});
      await tap(tester, find.text('Choose apps').last);
      expect(find.text('Phone'), findsNothing);
      await tap(tester, find.text('Gmail'));
      expect(work.mode.paused, {'com.whatsapp', 'com.gmail'});
      expect(work.mode.apps, {'com.whatsapp'});
      await close(tester);
    });

    testWidgets('a schedule and breaks are added', (tester) async {
      setUpApps();
      await open(tester, const ModeEditorPage('work'), size: const Size(412, 3000));
      await tap(tester, find.text('Add a time'));
      await tap(tester, find.text('Sat'));
      await tap(tester, find.text('Save'));
      expect(find.text('Mon to Sat'), findsOneWidget);
      expect(find.text('9:00 AM to 5:00 PM'), findsOneWidget);
      await tap(tester, find.text('Take breaks'));
      await tap(tester, find.text('Work for'));
      await tester.enterText(find.byType(TextField), '2');
      await tap(tester, find.text('Save'));
      expect(find.text('Enter a number from 5 to 240'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '50');
      await tap(tester, find.text('Save'));
      expect((work.mode.breaks, work.mode.work, work.mode.rest), (true, 50, 5));
      await close(tester);
    });

    testWidgets('modes are added, copied and deleted', (tester) async {
      setUpApps(
        (m) => m.copyWith(
          schedules: [
            (days: {0}, from: 0, to: 60),
          ],
        ),
      );
      await open(tester, const WorkModePage(), size: const Size(412, 2000));
      final copy = await work.add(from: work.mode);
      expect((copy.name, copy.schedules.length), ('Work copy', 0));
      expect(copy.apps, {'com.whatsapp'});
      clock.pass(const Duration(seconds: 1));
      expect((await work.add()).name, 'New mode');
      clock.pass(const Duration(seconds: 1));
      expect((await work.add()).name, 'New mode 2');
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Options for New mode 2'));
      await tap(tester, find.text('Delete'));
      await tap(tester, find.text('Delete').last);
      expect(work.modes.map((m) => m.name), ['Work', 'Study', 'Sleep', 'Work copy', 'New mode']);
      await close(tester);
    });
  });

  testWidgets('a task is shown during the session and ticked off at the end', (tester) async {
    setUpApps();
    await open(tester, const WorkModePage());
    await tester.runAsync(() => TaskController(db).add(today(), 'Write report'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Choose a task to work on'));
    await tap(tester, find.text('Write report'));
    await tap(tester, find.text('Turn on Work for 1 h'));
    expect(find.text('Write report'), findsOneWidget);
    phone.held = {'WhatsApp': 3, 'Gmail': 1};
    phone.changed!();
    await tester.pumpAndSettle();
    expect(find.text('Held so far: WhatsApp 3, Gmail 1'), findsOneWidget);

    clock.pass(const Duration(minutes: 20));
    await tap(tester, find.text('Turn off Work'));
    expect(find.text('Working on: Write report'), findsOneWidget);
    await holdToEnd(tester);
    expect(find.text('Work ended early'), findsOneWidget);
    expect(find.text('Finished “Write report”?'), findsOneWidget);
    expect(find.text('20 min'), findsWidgets);
    await tester.runAsync(() async {
      await tester.tap(find.text('Yes, tick it off'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(TaskController(db).day(today()).single['completed'], true);
    expect(find.text('Work ended early'), findsNothing);
    await close(tester);
  });

  testWidgets('breaks follow the clock and can be ended or extended', (tester) async {
    setUpApps((m) => m.copyWith(breaks: true));
    await open(tester, const WorkModePage());
    await work.start();
    await tester.pumpAndSettle();
    expect(find.textContaining('next break at 2:55 PM'), findsOneWidget);
    await pass(tester, const Duration(minutes: 26));
    expect(find.text('Break until 3:00 PM'), findsOneWidget);
    await tap(tester, find.text('5 more minutes'));
    expect(find.text('Break until 3:05 PM'), findsOneWidget);
    await tap(tester, find.text('End the break'));
    expect(work.phase, (resting: false, until: DateTime(2026, 12, 16, 15, 21)));
    expect(work.active!.worked(clock.time), const Duration(minutes: 25));
    await pass(tester, const Duration(minutes: 34, seconds: 1));
    expect(work.history.single.minutes, 54);
    await close(tester);
  });

  group('iPhone', () {
    testWidgets('keeps the time and explains Focus, without controls that can\'t work', (tester) async {
      await open(tester, const WorkModePage(), platform: iphone(memory, clock), size: const Size(412, 2000));
      expect(work.supported, false);
      expect(find.textContaining('Apple doesn\'t let an app silence other apps'), findsOneWidget);
      expect(find.textContaining('Open Settings, then Focus, then Work'), findsOneWidget);
      expect(find.text('Add to quick settings'), findsNothing);
      expect(find.text('Allow notification access'), findsNothing);
      await tap(tester, find.text('Turn on Work for 1 h'));
      expect(find.text('Work until 3:30 PM'), findsOneWidget);
      expect(find.textContaining('eld so far'), findsNothing);
      await close(tester);

      await open(tester, const ModeEditorPage('work'), platform: iphone(memory, clock), size: const Size(412, 2000));
      expect(find.text('How long'), findsOneWidget);
      expect(find.text('Breaks'), findsOneWidget);
      for (final absent in [
        'Silenced apps',
        'People who still get through',
        'Schedule',
        'Phone calls',
        'Paused apps',
      ]) {
        expect(find.text(absent), findsNothing);
      }
      await close(tester);
    });

    testWidgets('the button says that apps aren\'t silenced', (tester) async {
      await open(tester, bar, platform: iphone(memory, clock));
      await tap(tester, button);
      expect(find.textContaining('This iPhone\'s apps are not silenced'), findsOneWidget);
      await close(tester);
    });

    testWidgets('is used there by default, kept in the app\'s storage', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await tester.runAsync(() async {
        final db = await signedInPhone();
        final first = WorkMode(db);
        await first.start();
        first.dispose();
        final second = WorkMode(db);
        await second.refresh();
        expect(second.active?.mode.name, 'Work');
        second.dispose();
      });
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('shared with the computer', () {
    late List<Json> told;

    Future<void> begin() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      setUpApps();
      work = WorkMode(await signedInPhone(), platform: phone, now: clock.call);
      told = [];
      work.onUserChange = told.add;
      await work.refresh();
      addTearDown(work.dispose);
    }

    String iso(int hour, [int minute = 0]) => DateTime(2026, 12, 16, hour, minute).toIso8601String();

    test('tells each change the user made, once', () async {
      await begin();
      expect(work.shared, isNull);
      await work.start(task: (date: '2026-12-16', id: 't', text: 'Write'));
      await work.refresh();
      expect(told.single, {
        'on': true,
        'mode': 'Work',
        'started_at': iso(14, 30),
        'ends_at': iso(15, 30),
        'changed_at': iso(14, 30),
        'device': 'phone',
        'task': {'date': '2026-12-16', 'id': 't', 'text': 'Write'},
      });
      clock.pass(const Duration(minutes: 5));
      await work.extend(15);
      clock.pass(const Duration(minutes: 5));
      await work.stop();
      expect(told.map((s) => (s['on'], s['ends_at'], s['changed_at'])), [
        (true, iso(15, 30), iso(14, 30)),
        (true, iso(15, 45), iso(14, 35)),
        (false, iso(15, 45), iso(14, 40)),
      ]);
    });

    test('starts and stops as the computer did, silently', () async {
      await begin();
      final state = {
        'on': true,
        'mode': 'study',
        'started_at': iso(14),
        'ends_at': iso(16),
        'changed_at': '2026-12-16T14:00:00.123456',
        'device': 'computer',
        'task': null,
      };
      await work.applyShared(state);
      expect((work.active?.mode.name, work.endsAt), ('Study', DateTime(2026, 12, 16, 16)));
      final times = phone.calls.length;
      await work.applyShared(state);
      await work.applyShared({...state, 'on': false, 'changed_at': iso(13)});
      expect(phone.calls.length, times);
      expect(work.isOn, true);
      await work.applyShared({...state, 'on': false, 'changed_at': iso(14, 30)});
      expect(work.isOn, false);
      expect(work.summary, isNull);
      expect(told, isEmpty);
    });

    test('ignores what is over, and uses the last mode for unknown names', () async {
      await begin();
      final state = {'on': true, 'mode': 'Reading', 'started_at': iso(13), 'ends_at': iso(14), 'changed_at': iso(13)};
      await work.applyShared(state);
      expect(work.isOn, false);
      await work.applyShared({...state, 'ends_at': iso(15)});
      expect(work.active?.mode.name, 'Work');
      await work.applyShared({'on': true});
    });
  });

  test('reads the maps the Android side sends', () async {
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    const channel = MethodChannel('taskpulse/work_mode');
    final sent = <MethodCall>[];
    final done = {'start': 0, 'end': 60000, 'mode': 'Work', 'minutes': 1, 'held': 2};
    const mode = FocusMode(id: 'work', name: 'Work', blocks: true, blockApps: {'a.b'});
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent.add(call);
      if (call.method != 'state') return null;
      return {
        'supported': true,
        'version': 35,
        'access': true,
        'connected': true,
        'modes': [
          mode
              .copyWith(
                schedules: [
                  (days: {0}, from: 1, to: 2),
                ],
              )
              .toMap(),
        ],
        'lastMode': 'work',
        'active': null,
        'held': {'WhatsApp': 2},
        'streak': 3,
        'summary': {
          ...done,
          'early': true,
          'apps': {'WhatsApp': 2},
          'task': null,
        },
        'history': [done],
        'change': null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final work = WorkMode(await signedInPhone(), platform: AndroidWork());
    await work.refresh();
    expect(work.streak, 3);
    expect(work.summary?.early, true);
    expect(work.history.single.early, isNull);
    expect(work.heldCounts, {'WhatsApp': 2});
    expect(work.summary?.apps, {'WhatsApp': 2});
    expect(work.history.single.held, 2);
    expect(work.mode.paused, {'a.b'});
    await work.save(work.mode.copyWith(name: 'Deep work'));
    expect(sent.firstWhere((c) => c.method == 'saveModes').arguments['modes'][0]['name'], 'Deep work');
    work.dispose();
  });

  test('ends after the minutes, or at a time that is less than half a day away', () {
    final now = DateTime(2026, 12, 16, 22, 30);
    const mode = FocusMode(id: 'a', name: 'A');
    expect(mode.endFrom(now), DateTime(2026, 12, 16, 23, 30));
    expect(mode.copyWith(until: () => 7 * 60).endFrom(now), DateTime(2026, 12, 17, 7));
    expect(mode.copyWith(until: () => 18 * 60).endFrom(now), isNull);
  });

  test('words', () {
    expect(
      [
        for (final m in [0, 45, 60, 90]) minutesLabel(m),
      ],
      ['0 min', '45 min', '1 h', '1 h 30 min'],
    );
    expect(daysLabel({0, 1, 2, 3, 4}), 'Mon to Fri');
    expect(daysLabel({4, 0}), 'Mon, Fri');
    expect(timesLabel((days: {0}, from: 22 * 60, to: 7 * 60)), '10:00 PM to 7:00 AM the next day');
  });

  for (final (size, scale) in const [(Size(320, 640), 2.0), (Size(1100, 800), 1.0)]) {
    testWidgets('fits ${size.width.round()} wide with text $scale times as large', (tester) async {
      for (final platform in [null, iphone(memory, clock)]) {
        setUpApps(
          (m) => m.copyWith(
            name: 'A rather long name of a mode',
            people: [(name: 'Somebody with quite a long name', phones: const [])],
            schedules: [
              (days: {0, 2, 4}, from: 22 * 60, to: 60),
            ],
            urgentWords: ['urgent'],
            repeated: true,
            quietCalls: true,
            blocks: true,
            breaks: true,
          ),
        );
        memory.state!['history'] = [
          {'start': 0, 'end': 3600000, 'mode': 'A rather long name of a mode', 'minutes': 60, 'held': 12},
        ];
        phone.held = {'WhatsApp': 3, 'An app with a long name': 12};
        for (final page in [bar, const WorkModePage(), const ModeEditorPage('work'), const WorkHistoryPage()]) {
          for (final on in [false, true]) {
            phone.access = on;
            await open(tester, page, platform: platform, size: size, textScale: scale);
            if (on) await work.start();
            await tester.pumpAndSettle();
            for (var i = 0; i < 12 && find.byType(CustomScrollView).evaluate().isNotEmpty; i++) {
              await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -400), warnIfMissed: false);
              await tester.pump();
            }
            expect(tester.takeException(), isNull);
            await close(tester);
          }
        }
      }
    });
  }
}
