import '../../models/merge.dart';
import '../goals.dart';
import '../habits.dart';
import '../plant.dart';
import 'story.dart';
import 'timeline.dart';
import 'voice.dart';

const eveningFrom = 17;

enum GardenKind { habit, goal }

const conditionOrder = ['thriving', 'doing fine', 'recovering', 'just planted', 'thirsty', 'wilting', 'rotting'];

class GardenEntry {
  const GardenEntry({
    required this.kind,
    required this.id,
    required this.title,
    required this.plant,
    required this.doc,
    this.streak = 0,
    this.openToday = false,
    this.started = true,
    this.days = 0,
  });

  final GardenKind kind;
  final String id, title;
  final PlantState plant;
  final Json doc;
  final int streak, days;
  final bool openToday, started;

  bool get isHabit => kind == GardenKind.habit;
  bool get completed => plant.completed;
  int get away => isHabit ? plant.missed : plant.away;
  String get species => speciesNames[plant.species]!.toLowerCase();
  bool get needsCare => !completed && plant.health <= 2;

  bool eveningStreak(DateTime at) => isHabit && openToday && streak >= longStreak && at.hour >= eveningFrom;

  String get condition {
    if (completed) return 'harvested';
    if (plant.recovering) return 'recovering';
    if (!started && plant.health >= 3) return 'just planted';
    return const ['rotting', 'wilting', 'thirsty', 'doing fine', 'thriving'][plant.health];
  }

  String get semantics => '${isHabit ? 'Habit' : 'Goal'} $title. ${plant.label}.';

  List<Milestone> story(DateTime today) => isHabit ? habitStory(doc, today) : goalStory(doc, today);
}

GardenEntry habitEntry(Json habit, DateTime now) {
  final stats = habitStats(habit, now), plant = habitPlant(habit, now);
  return GardenEntry(
    kind: GardenKind.habit,
    id: '${habit['id']}',
    title: '${habit['name'] ?? ''}'.trim().isEmpty ? 'Habit' : '${habit['name']}'.trim(),
    plant: plant,
    doc: habit,
    streak: stats.currentStreak,
    openToday: stats.openToday,
    started: stats.total > 0,
    days: stats.total,
  );
}

GardenEntry goalEntry(Json goal, DateTime now) {
  final days = goalCheckInDays(goal).length;
  return GardenEntry(
    kind: GardenKind.goal,
    id: '${goal['id']}',
    title: '${goal['title'] ?? ''}'.trim().isEmpty ? 'Goal' : '${goal['title']}'.trim(),
    plant: goalPlant(goal, now),
    doc: goal,
    started: days > 0 || goalProgress(goal) > 0,
    days: days,
  );
}

List<GardenEntry> gardenEntries(List<Json> habits, List<Json> goals, DateTime now) => [
  for (final h in habits)
    if (!isRoutine(h)) habitEntry(h, now),
  for (final g in goals)
    if (!isComplete(g)) goalEntry(g, now),
];

List<GardenEntry> harvestEntries(List<Json> goals, DateTime now) {
  final done = [
    for (final g in goals)
      if (isComplete(g)) (goal: g, on: completedOn(g)),
  ]..sort((a, b) => (a.on ?? DateTime(0)).compareTo(b.on ?? DateTime(0)));
  return [for (final d in done) goalEntry(d.goal, now)];
}

Map<String, int> gardenCounts(List<GardenEntry> entries) {
  final counts = <String, int>{};
  for (final e in entries) {
    if (e.completed) continue;
    counts[e.condition] = (counts[e.condition] ?? 0) + 1;
  }
  return counts;
}

String gardenSummary(List<GardenEntry> entries) {
  final counts = gardenCounts(entries);
  final parts = [
    for (final c in conditionOrder)
      if ((counts[c] ?? 0) > 0) '${counts[c]} $c',
  ];
  return parts.isEmpty ? 'Nothing planted yet' : parts.join(' · ');
}

String gardenTitle(String name) {
  final first = firstName(name);
  return first.isEmpty ? 'Your garden' : '$first\u2019s garden';
}

Voice gardenVoice(GardenEntry e, DateTime now, {String name = '', List<Milestone>? story}) {
  final today = (story ?? e.story(now)).where((m) => m.date == utcDay(now)).toList();
  final comeback = today.where((m) => m.kind == MilestoneKind.comeback).firstOrNull;
  final grew = today.where((m) => m.kind == MilestoneKind.stage).lastOrNull;
  final state = voiceStateFor(
    health: e.plant.health,
    started: e.started,
    completed: e.completed,
    comebackToday: comeback != null,
    stageUpToday: grew != null,
    eveningStreak: e.eveningStreak(now),
    recovering: e.plant.recovering,
  );
  final days = switch (state) {
    VoiceState.comeback => comeback!.value,
    VoiceState.evening => e.streak,
    VoiceState.thirsty || VoiceState.wilting => e.isHabit ? e.plant.missed : e.plant.away,
    _ => e.days,
  };
  return voiceLine(
    state,
    now,
    name: firstName(name),
    days: days,
    species: e.species,
    stage: grew?.title ?? e.plant.stageName,
    seed: e.id.codeUnits.fold(0, (a, b) => a + b),
  );
}

Voice habitVoice(Json habit, DateTime now, {String name = ''}) => gardenVoice(habitEntry(habit, now), now, name: name);

Voice goalVoice(Json goal, DateTime now, {String name = ''}) => gardenVoice(goalEntry(goal, now), now, name: name);

String gardenLine(List<GardenEntry> entries, DateTime now, {String name = ''}) {
  final living = [
    for (final e in entries)
      if (!e.completed) e,
  ];
  if (living.isEmpty) return 'Every habit and goal you add will grow here.';
  final first = firstName(name), comma = first.isEmpty ? '' : ', $first';
  final needing = living.where((e) => e.needsCare).length;
  final one = needing == 1;
  final lines = needing == 0
      ? [
          'Everything here is growing because you keep showing up.',
          'A quiet, healthy garden. Well tended$comma.',
          'All green today. Take a moment to enjoy it.',
        ]
      : [
          '${one ? 'One of them' : '$needing of them'} would love a visit today.',
          '${one ? 'One plant here is' : '$needing plants here are'} waiting for you. A small check-in is enough.',
          'A few leaves are drooping$comma. One check-in each is enough.',
        ];
  return lines[dayOfYear(now) % lines.length];
}
