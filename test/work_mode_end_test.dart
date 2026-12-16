import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/pages/work_mode/end_early_page.dart';
import 'package:taskpulse/pages/work_mode/focus_ring.dart';
import 'package:taskpulse/pages/work_mode/history_page.dart';
import 'package:taskpulse/pages/work_mode/work_mode_button.dart';
import 'package:taskpulse/pages/work_mode/work_mode_page.dart';
import 'package:taskpulse/services/work_mode.dart';

import 'support.dart';
import 'work_mode_test.dart' show Clock, FakeAndroid, Memory, holdToEnd;

void main() {
  late Clock clock;
  late Memory memory;
  late FakeAndroid phone;
  late WorkMode work;

  setUp(() {
    clock = Clock();
    final mode = presets.first.copyWith(
      apps: {'com.whatsapp'},
      blocks: true,
      blockApps: () => {'com.whatsapp', 'com.gmail'},
    );
    memory = Memory()
      ..state = {
        'modes': [mode.toMap(), presets[1].toMap()],
        'streak': 2,
      };
    phone = FakeAndroid(memory, clock);
  });

  final bar = Scaffold(appBar: AppBar(actions: const [WorkModeButton()]));
  final page = find.byType(EndEarlyPage);

  Future<void> open(
    WidgetTester tester,
    Widget screen, {
    Duration passed = const Duration(minutes: 20),
    Size size = const Size(412, 915),
    double textScale = 1,
    bool still = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: still);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final db = (await tester.runAsync(signedInPhone))!;
    work = WorkMode(db, platform: phone, now: clock.call);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: db),
          ChangeNotifierProvider.value(value: work),
        ],
        child: MaterialApp(theme: buildTheme(Brightness.light), home: screen),
      ),
    );
    await tester.pumpAndSettle();
    await work.start();
    clock.pass(passed);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    work.dispose();
  }

  double ring(WidgetTester tester) =>
      tester.widget<FocusRing>(find.descendant(of: page, matching: find.byType(FocusRing))).share;

  testWidgets('stops at once in the first minute, and the run stays', (tester) async {
    await open(tester, bar, passed: const Duration(seconds: 59));
    await tap(tester, find.byType(WorkModeButton));
    expect(page, findsNothing);
    expect(work.isOn, false);
    expect((work.streak, work.history.length), (2, 0));
    await close(tester);
  });

  testWidgets('says what ending would mean, and only that', (tester) async {
    await open(tester, bar);
    await tap(tester, find.byType(WorkModeButton));
    expect(find.text('End Work now?'), findsOneWidget);
    expect(find.text('20 min of focus done, 40 min to go.'), findsOneWidget);
    expect(find.text('It would end your run of 2 finished sessions.'), findsOneWidget);
    expect(find.text('Gmail and WhatsApp would open again.'), findsOneWidget);
    expect(find.textContaining('Working on'), findsNothing);
    await close(tester);
  });

  testWidgets('a short hold changes nothing, a full one ends it', (tester) async {
    await open(tester, bar);
    await tap(tester, find.byType(WorkModeButton));
    expect(ring(tester), closeTo(1 / 3, .001));

    final finger = await tester.startGesture(tester.getCenter(find.text('Hold to end')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(ring(tester), closeTo(1 / 6, .01));
    expect(find.text('Keep holding, 2'), findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(ring(tester), closeTo(1 / 3, .001));
    expect(work.isOn, true);

    await holdToEnd(tester, const Duration(milliseconds: 3900));
    expect(work.isOn, true);
    await holdToEnd(tester);
    expect(page, findsNothing);
    expect(work.isOn, false);
    expect(work.streak, 0);
    expect(work.history.single.early, true);
    expect(find.text('Work ended early'), findsOneWidget);
    expect(find.byType(FinishedMark), findsNothing);
    await close(tester);
  });

  testWidgets('a tap is not enough, and "Keep going" goes back', (tester) async {
    await open(tester, bar);
    await tap(tester, find.byType(WorkModeButton));
    await tap(tester, find.text('Hold to end'));
    expect(page, findsOneWidget);
    await tester.tap(find.text('Keep going'));
    await tester.pump();
    expect(find.text('Good. On you go.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect((work.isOn, work.streak), (true, 2));
    await close(tester);
  });

  testWidgets('a screen reader gets a question instead of the hold', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, bar);
    await tap(tester, find.byType(WorkModeButton));
    final button = find.semantics.byLabel('End early');
    tester.semantics.tap(button);
    await tester.pumpAndSettle();
    await tap(tester, find.descendant(of: find.byType(AlertDialog), matching: find.text('Keep going')));
    expect(work.isOn, true);
    tester.semantics.tap(button);
    await tester.pumpAndSettle();
    await tap(tester, find.text('End now'));
    expect(work.isOn, false);
    expect(page, findsNothing);
    handle.dispose();
    await close(tester);
  });

  testWidgets('without animations the ring stays, the hold still takes its time', (tester) async {
    await open(tester, bar, still: true);
    await tap(tester, find.byType(WorkModeButton));
    final finger = await tester.startGesture(tester.getCenter(find.text('Hold to end')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(ring(tester), closeTo(1 / 3, .001));
    expect(find.text('Keep holding, 1'), findsOneWidget);
    expect(work.isOn, true);
    await tester.pump(const Duration(milliseconds: 1100));
    await finger.up();
    await tester.pumpAndSettle();
    expect(work.isOn, false);
    await close(tester);
  });

  testWidgets('closes when Work mode ends meanwhile', (tester) async {
    await open(tester, bar);
    await tap(tester, find.byType(WorkModeButton));
    await work.applyShared({
      'on': false,
      'changed_at': clock.time.toUtc().toIso8601String(),
      'started_at': clock.time.toUtc().toIso8601String(),
    });
    await tester.pumpAndSettle();
    expect(work.isOn, false);
    expect(page, findsNothing);
    expect(find.byType(WorkModeButton), findsOneWidget);
    await close(tester);
  });

  testWidgets('another mode asks too', (tester) async {
    await open(tester, bar);
    await tester.longPress(find.byType(WorkModeButton));
    await tester.pumpAndSettle();
    await tap(tester, find.text(presets[1].name));
    expect(page, findsOneWidget);
    await tap(tester, find.byType(CloseButton));
    expect(work.active?.mode.id, presets.first.id);
    await close(tester);
  });

  testWidgets('a full session gets its mark, and adds to the run', (tester) async {
    await open(tester, const WorkModePage(), passed: Duration.zero);
    clock.pass(const Duration(hours: 1, seconds: 1));
    await tester.pump(const Duration(hours: 1, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Work is over'), findsOneWidget);
    expect(find.byType(FinishedMark), findsOneWidget);
    expect(find.text('3 finished in a row'), findsOneWidget);
    expect((work.streak, work.history.single.early), (3, false));
    await tap(tester, find.text('Done'));
    await tester.scrollUntilVisible(find.text('Finished in a row'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('3'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the history tells finished from ended early', (tester) async {
    Map<String, Object?> entry(String mode, [bool? early]) => {
      'start': 0,
      'end': 3600000,
      'mode': mode,
      'minutes': 60,
      'held': 0,
      'early': ?early,
    };
    memory.state!['history'] = [entry('A', true), entry('B', false), entry('C')];
    await open(tester, const WorkHistoryPage());
    expect(find.textContaining('Ended early'), findsOneWidget);
    expect(find.textContaining('\nFinished'), findsOneWidget);
    await close(tester);
  });

  testWidgets('fits 320 wide with text twice as large', (tester) async {
    memory.state!['history'] = <Object?>[];
    await open(tester, bar, size: const Size(320, 640), textScale: 2);
    await tap(tester, find.byType(WorkModeButton));
    await tester.ensureVisible(find.text('Hold to end'));
    expect(tester.takeException(), isNull);
    await holdToEnd(tester);
    expect(work.isOn, false);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  test('names the paused apps, or counts them', () {
    final active = ActiveBlock(
      mode: presets.first.copyWith(blocks: true, blockApps: () => {'a', 'b', 'c', 'd'}),
      start: clock.time,
      end: clock.time.add(const Duration(hours: 2)),
      scheduled: false,
      cycleFrom: clock.time,
    );
    List<String> at(Duration passed, [List<String>? names]) => stakes(active, clock.time.add(passed), 1, names);
    expect(at(Duration.zero), ['2 h of focus to go.', '4 paused apps would open again.']);
    expect(at(const Duration(minutes: 90), ['D', 'B', 'A', 'C']), [
      '1 h 30 min of focus done, 30 min to go.',
      'A, B and 2 more apps would open again.',
    ]);
  });
}
