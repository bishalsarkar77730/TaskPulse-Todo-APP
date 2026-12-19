import 'package:timezone/timezone.dart';

import '../../core/format.dart';
import '../../models/merge.dart';
import '../../services/planner.dart';
import '../habits.dart' show countDays;
import '../reminders.dart' show parseTime;
import 'garden.dart';

const defaultNudgeTime = '19:00';
const nudgeDaysAhead = 3;

typedef NudgeSettings = ({bool on, String time});

class GardenNudge {
  const GardenNudge(this.title, this.body, this.needing);

  final String title, body;
  final List<GardenEntry> needing;

  @override
  String toString() => '$title: $body';
}

String _quoted(GardenEntry e) => '\u2018${e.title}\u2019';

String _one(GardenEntry e, DateTime at) {
  final who = 'Your ${e.species} ${_quoted(e)}';
  if (!e.needsCare) return 'Still time today. $who has ${countDays(e.streak)} in a row.';
  final days = e.away;
  return switch (e.plant.health) {
    2 => days > 0 ? '$who is thirsty \u2014 ${countDays(days)} now.' : '$who is a little thirsty.',
    1 => '$who is wilting. One small check-in turns it around.',
    _ => '$who needs you. Roots remember \u2014 start again today.',
  };
}

GardenNudge? gardenNudge(List<GardenEntry> entries, DateTime at, {String name = ''}) {
  final needing = [
    for (final e in entries)
      if (e.needsCare || (!e.completed && e.eveningStreak(at))) e,
  ]..sort((a, b) => a.plant.health.compareTo(b.plant.health));
  if (needing.isEmpty) return null;
  final body = needing.length == 1
      ? _one(needing.first, at)
      : '${needing.length} plants in your garden need you today.';
  return GardenNudge(gardenTitle(name), body, needing);
}

List<Planned> planGardenNudges(
  TZDateTime now,
  List<GardenEntry> Function(DateTime at) entriesAt,
  NudgeSettings nudges,
  PlanSettings settings, {
  String name = '',
}) {
  if (!settings.enabled || !nudges.on) return const [];
  final (hour, minute) = parseTime(nudges.time) ?? parseTime(defaultNudgeTime)!;
  final planned = <Planned>[];
  for (var i = 0; planned.length < nudgeDaysAhead && i <= nudgeDaysAhead; i++) {
    final at = TZDateTime(now.location, now.year, now.month, now.day + i, hour, minute);
    if (!at.isAfter(now)) continue;
    if (settings.isQuiet(at)) return const [];
    final nudge = gardenNudge(entriesAt(at), at, name: name);
    if (nudge == null) continue;
    planned.add(Planned(PlannedKind.garden, 'nudge/${dateKey(at)}', at, nudge.title, nudge.body));
  }
  return planned;
}

List<Planned> planGardenNudgesFor(
  TZDateTime now,
  List<Json> habits,
  List<Json> goals,
  NudgeSettings nudges,
  PlanSettings settings, {
  String name = '',
}) => planGardenNudges(now, (at) => gardenEntries(habits, goals, at), nudges, settings, name: name);
