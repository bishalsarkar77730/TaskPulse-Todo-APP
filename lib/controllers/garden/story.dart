import '../../models/merge.dart';
import '../goals.dart';
import '../habits.dart';
import '../plant.dart';
import '../reminders.dart' show cleanDays;
import 'timeline.dart';

const streakMilestones = [7, 30, 100, 365];

enum MilestoneKind { firstCheckIn, stage, streak, comeback, completed }

String stageNameOf(Species species, int stage) => stageNames[species]![stage.clamp(0, 7)];

String withArticle(String noun) => '${'aeiou'.contains(noun.isEmpty ? '' : noun[0].toLowerCase()) ? 'an' : 'a'} $noun';

class Milestone {
  const Milestone(this.kind, this.date, {this.value = 0, this.title = '', this.daily = true});

  final MilestoneKind kind;
  final DateTime date;
  final int value;
  final String title;
  final bool daily;

  String get text => switch (kind) {
    MilestoneKind.firstCheckIn => 'The first seed went in',
    MilestoneKind.stage => 'Became ${withArticle(title)}',
    MilestoneKind.streak => switch (value) {
      7 when daily => 'A full week in a row',
      365 when daily => 'A whole year in a row',
      _ => '$value ${daily ? 'days' : 'check-ins'} in a row',
    },
    MilestoneKind.comeback => 'Came back after ${countDays(value)} away',
    MilestoneKind.completed => 'Harvest · goal reached',
  };

  bool get celebrated => kind != MilestoneKind.firstCheckIn;

  @override
  bool operator ==(Object other) =>
      other is Milestone && other.kind == kind && other.date == date && other.value == value && other.title == title;

  @override
  int get hashCode => Object.hash(kind, date, value, title);

  @override
  String toString() => '${date.toIso8601String().substring(0, 10)} $text';
}

bool _daily(Json habit) {
  final days = cleanDays(habit['days']);
  return days.isEmpty || days.length == 7;
}

List<Milestone> habitStory(Json habit, DateTime today) {
  final days = habitDays(habit, today), daily = _daily(habit), species = habitSpecies(habit);
  final story = <Milestone>[];
  var best = 0, run = 0, streaks = 0;
  DateTime? lastDone, slumpFrom, returned;
  for (final d in days) {
    if (d.done && lastDone == null) story.add(Milestone(MilestoneKind.firstCheckIn, d.day));
    if (d.stage > best) {
      for (var s = best + 1; s <= d.stage; s++) {
        story.add(Milestone(MilestoneKind.stage, d.day, value: s, title: stageNameOf(species, s)));
      }
      best = d.stage;
    }
    if (d.done) {
      run++;
      if (streaks < streakMilestones.length && run == streakMilestones[streaks]) {
        story.add(Milestone(MilestoneKind.streak, d.day, value: run, daily: daily));
        streaks++;
      }
    } else if (d.kind == DayKind.missed) {
      run = 0;
    }
    if (d.health <= 1 && lastDone != null && slumpFrom == null) slumpFrom = lastDone;
    if (d.done && slumpFrom != null) returned ??= d.day;
    if (d.health == 4 && slumpFrom != null && returned != null) {
      story.add(Milestone(MilestoneKind.comeback, d.day, value: daysBetween(slumpFrom, returned)));
      slumpFrom = returned = null;
    }
    if (d.done) lastDone = d.day;
  }
  return story;
}

List<Milestone> goalStory(Json goal, DateTime today) {
  final days = goalDays(goal, today), species = goalSpecies(goal);
  final story = <Milestone>[];
  var best = 0, run = 0, streaks = 0;
  GardenDay? before;
  DateTime? lastDone;
  for (final d in days) {
    if (d.done && lastDone == null) story.add(Milestone(MilestoneKind.firstCheckIn, d.day));
    final stage = d.stage == 7 ? best : d.stage;
    if (stage > best) {
      for (var s = best + 1; s <= stage; s++) {
        story.add(Milestone(MilestoneKind.stage, d.day, value: s, title: stageNameOf(species, s)));
      }
      best = stage;
    }
    run = d.done ? run + 1 : 0;
    if (d.done && streaks < streakMilestones.length && run == streakMilestones[streaks]) {
      story.add(Milestone(MilestoneKind.streak, d.day, value: run));
      streaks++;
    }
    if (d.done && lastDone != null && before != null && before.health <= 1 && d.health == 4) {
      story.add(Milestone(MilestoneKind.comeback, d.day, value: daysBetween(lastDone, d.day)));
    }
    if (d.stage == 7 && best < 7) {
      story.add(Milestone(MilestoneKind.completed, d.day));
      best = 7;
    }
    if (d.done) lastDone = d.day;
    before = d;
  }
  return story;
}

List<Milestone> milestonesOn(List<Milestone> story, DateTime day) => [
  for (final m in story)
    if (m.date == utcDay(day) && m.celebrated) m,
];

class OnThisDay {
  const OnThisDay(this.when, this.date, this.note);

  final String when;
  final DateTime date;
  final String note;

  String get text => '$when: ${note.isEmpty ? 'you showed up' : '\u2018$note\u2019'}';

  @override
  String toString() => text;
}

const _lookBack = [(12, 'A year ago today'), (6, 'Six months ago today'), (1, 'A month ago today')];

OnThisDay? onThisDay(Map<DateTime, String> entries, DateTime today) {
  final now = utcDay(today);
  for (final (months, label) in _lookBack) {
    final then = DateTime.utc(now.year, now.month - months, now.day);
    if (then.day != now.day) continue;
    final note = entries[then];
    if (note != null) return OnThisDay(label, then, note);
  }
  return null;
}

OnThisDay? habitOnThisDay(Json habit, DateTime today) => onThisDay({for (final d in checkinDates(habit)) d: ''}, today);

OnThisDay? goalOnThisDay(Json goal, DateTime today) {
  final entries = <DateTime, String>{};
  for (final c in checkInsOf(goal)) {
    final day = parseDay(c['at']);
    if (day == null) continue;
    final note = checkInNote(c), known = entries[day];
    if (known == null || known.isEmpty) entries[day] = note;
  }
  return onThisDay(entries, today);
}
