import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/garden/garden.dart';
import 'package:taskpulse/controllers/garden/nudges.dart';
import 'package:taskpulse/controllers/garden/rings.dart';
import 'package:taskpulse/controllers/garden/story.dart';
import 'package:taskpulse/controllers/garden/timeline.dart';
import 'package:taskpulse/controllers/garden/voice.dart';
import 'package:taskpulse/controllers/plant.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/services/planner.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart' as tz;

final today = DateTime.utc(2026, 12, 19);
DateTime ago(int days) => today.subtract(Duration(days: days));
String key(int daysAgo) => dateKey(ago(daysAgo));

Json habitFrom(String history, {String id = 'h', String name = 'Morning run', List<int> days = const [], Json more = const {}}) {
  final start = history.length;
  final checkins = <String>[], skips = <String>[];
  for (var i = 0; i < history.length; i++) {
    final day = key(start - i);
    if (history[i] == 'D') checkins.add(day);
    if (history[i] == 'S') skips.add(day);
  }
  return {
    'id': id,
    'name': name,
    'start_date': key(start),
    'checkins': checkins,
    'skips': skips,
    'days': days,
    ...more,
  };
}

Json goalWith(List<int> checkInsAgo, {int createdAgo = 60, String id = 'g', String title = 'Learn Spanish', Json more = const {}}) => {
  'id': id,
  'title': title,
  'category': 'Learning',
  'created_at': '${key(createdAgo)}T09:00:00.000',
  'check_ins': [
    for (final (i, d) in checkInsAgo.indexed) {'id': 'c$i', 'at': '${key(d)}T20:15:00.000', 'note': ''},
  ],
  ...more,
};

void main() {
  group('timeline', () {
    test('ends where the plant model ends, for every shared vector', () {
      for (final history in [
        '',
        'D',
        'DDD',
        'DDDDDDD',
        'DDDM',
        'DDDMMM',
        'DDDMMMM',
        'DDDMMMMM',
        'DDDMMMMMD',
        '${'D' * 30}S',
        '${'D' * 10}MD',
        'DMDMMDSSMDDDMMMMMMDDD',
      ]) {
        final habit = habitFrom(history.replaceAll('M', '-'));
        final days = habitDays(habit, today), plant = habitPlant(habit, today);
        expect((days.last.growth, days.last.health, days.last.stage), (plant.growth, plant.health, plant.stage),
            reason: history);
      }
    });

    test('the goal timeline ends at the goal plant', () {
      final goal = goalWith([40, 30, 29, 12, 3]);
      final days = goalDays(goal, today), plant = goalPlant(goal, today);
      expect((days.last.health, days.last.stage), (plant.health, plant.stage));
      expect(goalDays(goalWith([], createdAgo: 20), today).last.health, 0);
    });
  });

  group('story', () {
    test('remembers the first seed, every stage and streak records with real dates', () {
      final habit = habitFrom('${'D' * 31}-', more: {'plant': 'oak'});
      final story = habitStory(habit, today);
      expect(story.first.kind, MilestoneKind.firstCheckIn);
      expect(story.first.date, ago(32));
      expect(story.first.text, 'The first seed went in');
      final stages = story.where((m) => m.kind == MilestoneKind.stage).toList();
      expect([for (final m in stages) m.value], [1, 2, 3, 4, 5]);
      expect(stages[2].date, ago(26));
      expect(stages[2].text, 'Became a sapling');
      final streaks = story.where((m) => m.kind == MilestoneKind.streak).toList();
      expect([for (final m in streaks) (m.value, m.date)], [(7, ago(26)), (30, ago(3))]);
      expect(streaks.first.text, 'A full week in a row');
    });

    test('a stage reached twice is remembered once', () {
      final story = habitStory(habitFrom('DDD-----DDDD'), today);
      expect(story.where((m) => m.kind == MilestoneKind.stage && m.value == 2).length, 1);
    });

    test('a comeback is a recovery from wilting or rotting all the way back to thriving', () {
      final habit = habitFrom('DDDDD------DDDD');
      final comebacks = habitStory(habit, today).where((m) => m.kind == MilestoneKind.comeback).toList();
      expect(comebacks.length, 1);
      expect(comebacks.single.date, ago(1));
      expect(comebacks.single.value, 7);
      expect(comebacks.single.text, 'Came back after 7 days away');
    });

    test('a short dip and a fresh start are not comebacks', () {
      expect(habitStory(habitFrom('DDDDD--DDD'), today).where((m) => m.kind == MilestoneKind.comeback), isEmpty);
      expect(habitStory(habitFrom('------DDDDD'), today).where((m) => m.kind == MilestoneKind.comeback), isEmpty);
    });

    test('a goal comes back after a long quiet spell, and its harvest is dated', () {
      final goal = goalWith([30, 29, 10], createdAgo: 31);
      final comeback = goalStory(goal, today).where((m) => m.kind == MilestoneKind.comeback).single;
      expect((comeback.date, comeback.value), (ago(10), 19));
      final done = goalWith([20, 5], createdAgo: 25, more: {
        'steps': [
          {'id': 'a', 'text': 'A', 'done': true},
          {'id': 'b', 'text': 'B', 'done': true},
        ],
        'step_done_at': {'a': '${key(20)}T10:00:00.000', 'b': '${key(5)}T10:00:00.000'},
      });
      final story = goalStory(done, today);
      expect(story.last.kind, MilestoneKind.completed);
      expect(story.last.date, ago(5));
      expect(completedOn(done), ago(5));
    });

    test('a goal streak counts consecutive check-in days', () {
      final story = goalStory(goalWith([for (var i = 9; i >= 1; i--) i], createdAgo: 12), today);
      expect(story.where((m) => m.kind == MilestoneKind.streak).single.date, ago(3));
    });

    test('on this day looks back a month, six months and a year, with the note', () {
      final goal = goalWith([], createdAgo: 400, more: {
        'check_ins': [
          {'id': 'a', 'at': '2025-12-19T08:00:00.000', 'note': 'Ordered the first book'},
          {'id': 'b', 'at': '2026-12-19T08:00:00.000', 'note': ''},
        ],
      });
      expect(goalOnThisDay(goal, today)?.text, 'A year ago today: \u2018Ordered the first book\u2019');
      expect(goalOnThisDay(goal, DateTime.utc(2027, 1, 19))?.text, 'A month ago today: you showed up');
      expect(goalOnThisDay(goal, DateTime.utc(2027, 1, 20)), isNull);
      expect(habitOnThisDay({'checkins': ['2026-06-19']}, today)?.when, 'Six months ago today');
      expect(onThisDay({DateTime.utc(2026, 2, 28): ''}, DateTime.utc(2026, 3, 31)), isNull);
    });
  });

  group('rings', () {
    test('one ring a month: n of m days, oldest first, with a comeback scar', () {
      final habit = {
        'id': 'r',
        'start_date': '2026-10-01',
        'checkins': [
          for (var d = 1; d <= 31; d++) '2026-10-${'$d'.padLeft(2, '0')}',
          for (var d = 1; d <= 5; d++) '2026-11-0$d',
          for (var d = 13; d <= 30; d++) '2026-11-$d',
          for (var d = 1; d <= 10; d++) '2026-12-${'$d'.padLeft(2, '0')}',
        ],
      };
      final rings = habitRings(habit, today);
      expect([for (final r in rings) (r.month.month, r.done, r.of)], [(10, 31, 31), (11, 23, 30), (12, 10, 18)]);
      expect([for (final r in rings) r.comeback], [false, true, false]);
      expect(rings[1].shortLabel, 'November: 23 of 30 days');
      expect(rings.first.strength, 1);
    });

    test('goal rings count days since it was planted, at an easier rhythm', () {
      final rings = goalRings(goalWith([20, 17, 14, 2], createdAgo: 30), today);
      expect([for (final r in rings) (r.month.month, r.done, r.of)], [(11, 1, 12), (12, 3, 18)]);
      expect(rings.last.strength, closeTo(3 * goalRhythm / 18, 1e-9));
    });
  });

  group('voice', () {
    test('is the same all day and changes from one day to the next', () {
      final morning = DateTime(2026, 12, 19, 7), night = DateTime(2026, 12, 19, 23, 59);
      for (final state in VoiceState.values) {
        expect(voiceVariants(state), greaterThanOrEqualTo(3));
        expect(voiceLine(state, morning, days: 4).line, voiceLine(state, night, days: 4).line);
        final week = {for (var i = 0; i < 7; i++) voiceLine(state, morning.add(Duration(days: i)), days: 4).line};
        expect(week.length, voiceVariants(state), reason: '$state');
      }
    });

    test('uses the first name, reads well without one, and keeps a short label', () {
      final day = DateTime(2026, 12, 19);
      final named = voiceLine(VoiceState.thriving, day, name: 'Asha', days: 12, seed: (4 - dayOfYear(day) % 4) % 4);
      expect(named.line, 'Look at it, Asha. That\'s 12 days of you showing up.');
      expect(voiceLine(VoiceState.thriving, day, days: 12, seed: (4 - dayOfYear(day) % 4) % 4).line,
          'Look at it. That\'s 12 days of you showing up.');
      expect(named.label, 'Thriving');
      expect(firstName('  asha rao '), 'Asha');
      expect(firstName('asha@example.com'), '');
      for (final state in VoiceState.values) {
        for (var i = 0; i < voiceVariants(state); i++) {
          final line = voiceLine(state, day, seed: i, days: 1, species: 'oak', stage: 'sapling').line;
          expect(line, isNot(contains('  ')));
          expect(line, isNot(contains(' ,')));
          expect(line.toLowerCase(), isNot(anyOf(contains('fail'), contains('lazy'), contains('shame'))));
        }
      }
    });

    test('picks the state from the plant', () {
      expect(voiceStateFor(health: 4), VoiceState.thriving);
      expect(voiceStateFor(health: 2), VoiceState.thirsty);
      expect(voiceStateFor(health: 0), VoiceState.rotting);
      expect(voiceStateFor(health: 2, recovering: true), VoiceState.recovering);
      expect(voiceStateFor(health: 4, started: false), VoiceState.seed);
      expect(voiceStateFor(health: 1, comebackToday: true), VoiceState.comeback);
      expect(voiceStateFor(health: 4, completed: true, stageUpToday: true), VoiceState.completed);
      final habit = habitFrom('DDDDD------DDDDD');
      expect(gardenVoice(habitEntry(habit, ago(2)), ago(2)).state, VoiceState.comeback);
      expect(gardenVoice(habitEntry(habit, today), today).state, VoiceState.thriving);
    });
  });

  group('garden', () {
    test('summarises the garden and keeps the harvest apart', () {
      final goals = [
        goalWith([1]),
        goalWith([], createdAgo: 9, id: 'g2'),
        goalWith([3], id: 'done', more: {'target': 10, 'current': 10}),
      ];
      final habits = [habitFrom('DDDD-', id: 'a'), habitFrom('DDDD', id: 'b'), habitFrom('DDDD---', id: 'c')];
      final entries = gardenEntries(habits, goals, today);
      expect(entries.length, 5);
      expect(gardenSummary(entries), '2 thriving · 1 doing fine · 2 wilting');
      expect(harvestEntries(goals, today).single.id, 'done');
      expect(gardenTitle('Asha Rao'), 'Asha\u2019s garden');
      expect(gardenTitle(''), 'Your garden');
    });
  });

  group('nudges', () {
    late tz.Location india;
    setUpAll(() {
      initializeTimeZones();
      india = tz.getLocation('Asia/Kolkata');
    });
    tz.TZDateTime at(int hour, [int day = 19]) => tz.TZDateTime(india, 2026, 12, day, hour);
    const on = (on: true, time: '19:00');

    test('none when everything is thriving', () {
      final entries = gardenEntries([habitFrom('DDDDD', id: 'a')], [goalWith([0])], today);
      expect(gardenNudge(entries, at(19)), isNull);
    });

    test('names the one plant that is thirsty, or counts several', () {
      final one = gardenEntries([habitFrom('DDDDDD--', name: 'Morning run', more: {'plant': 'oak'})], const [], today);
      expect(gardenNudge(one, at(19))?.body, 'Your oak \u2018Morning run\u2019 is thirsty \u2014 2 days now.');
      final two = gardenEntries([habitFrom('DDDD--', id: 'a'), habitFrom('DDDD----', id: 'b')], const [], today);
      expect(gardenNudge(two, at(19), name: 'Asha')?.body, '2 plants in your garden need you today.');
      expect(gardenNudge(two, at(19), name: 'Asha')?.title, 'Asha\u2019s garden');
    });

    test('a long streak still open in the evening is worth one nudge', () {
      final entries = gardenEntries([habitFrom('D' * 9, more: {'plant': 'sunflower'})], const [], today);
      expect(gardenNudge(entries, at(12)), isNull);
      expect(gardenNudge(entries, at(19))?.body, 'Still time today. Your sunflower \u2018Morning run\u2019 has 9 days in a row.');
    });

    test('at most one a day, at the chosen time, and never in quiet hours or when switched off', () {
      final habits = [habitFrom('DDDD--')];
      final planned = planGardenNudgesFor(at(9), habits, const [], on, const PlanSettings());
      expect([for (final p in planned) '${p.at.day} ${p.at.hour}'], ['19 19', '20 19', '21 19']);
      expect({for (final p in planned) p.id}.length, 3);
      expect(planned.every((p) => p.kind == PlannedKind.garden), isTrue);
      expect(planGardenNudgesFor(at(20), habits, const [], on, const PlanSettings()).first.at.day, 20);
      expect(planGardenNudgesFor(at(9), habits, const [], (on: false, time: '19:00'), const PlanSettings()), isEmpty);
      expect(planGardenNudgesFor(at(9), habits, const [], on, const PlanSettings(enabled: false)), isEmpty);
      expect(
        planGardenNudgesFor(at(9), habits, const [], (on: true, time: '22:30'), const PlanSettings()),
        isEmpty,
      );
      expect(
        planGardenNudgesFor(at(9), habits, const [], (on: true, time: '22:30'), const PlanSettings(quiet: false)),
        isNotEmpty,
      );
      expect(planGardenNudgesFor(at(9), [habitFrom('DDDD')], const [], on, const PlanSettings()).length, 2);
    });
  });
}
