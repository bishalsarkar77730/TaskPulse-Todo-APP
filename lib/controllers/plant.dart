import 'dart:math';

import '../models/merge.dart';
import 'goals.dart';
import 'habits.dart';
import 'reminders.dart' show cleanDays;

const plantThresholds = [0, 1, 3, 7, 14, 30, 60, 100];
const plantMoods = ['rotting', 'wilting', 'thirsty', 'okay', 'thriving'];
const plantMoodLabels = ['Rotting', 'Wilting', 'Thirsty', 'Doing fine', 'Thriving'];

enum Species { oak, sunflower, mango, cactus, bonsai }

const speciesNames = {
  Species.oak: 'Oak',
  Species.sunflower: 'Sunflower',
  Species.mango: 'Mango tree',
  Species.cactus: 'Cactus',
  Species.bonsai: 'Bonsai',
};

const speciesHints = {
  Species.oak: 'Long, steady habits',
  Species.sunflower: 'Short, daily habits',
  Species.mango: 'Money and savings',
  Species.cactus: 'Hardy: forgives a single miss',
  Species.bonsai: 'Goals that need patience',
};

const stageNames = {
  Species.oak: ['acorn', 'sprout', 'seedling', 'sapling', 'young oak', 'broad oak', 'oak in flower', 'oak with acorns'],
  Species.sunflower: ['seed', 'sprout', 'seedling', 'leafy stalk', 'tall stalk', 'bud', 'bloom', 'seed head'],
  Species.mango: ['mango pit', 'sprout', 'seedling', 'shrub', 'young tree', 'mango tree', 'flowering mango', 'mangoes'],
  Species.cactus: ['seed', 'nub', 'button cactus', 'paddle', 'branching cactus', 'tall cactus', 'flowering cactus', 'fruiting cactus'],
  Species.bonsai: ['seed', 'seedling', 'little tree', 'shaped trunk', 'first layer', 'layered canopy', 'mature bonsai', 'bonsai in blossom'],
};

bool isHardy(Species species) => species == Species.cactus;

Species? _chosen(Json item) => Species.values.where((s) => s.name == item['plant']).firstOrNull;

final _money = RegExp(
  r'(^|[^a-z])(money|save|saves|saving|savings|fund|funds|invest|investing|investment|debt|loan|budget|wealth|rupee|rupees|lakh|crore)([^a-z]|$)',
);

bool soundsLikeMoney(Json goal) =>
    goal['category'] == 'Finance' ||
    _money.hasMatch('${goal['title'] ?? ''}'.toLowerCase()) ||
    '${goal['title'] ?? ''}'.contains(RegExp(r'[₹$€£]'));

Species habitSpecies(Json habit) {
  if (_chosen(habit) case final species?) return species;
  final days = cleanDays(habit['days']), count = days.isEmpty ? 7 : days.length;
  return count <= 3
      ? Species.cactus
      : count == 7
      ? Species.sunflower
      : Species.oak;
}

Species goalSpecies(Json goal) => _chosen(goal) ?? (soundsLikeMoney(goal) ? Species.mango : Species.oak);

int plantStage(int growth) => plantThresholds.lastIndexWhere((t) => growth >= t);

class PlantState {
  const PlantState({
    required this.species,
    required this.stage,
    required this.health,
    this.growth = 0,
    this.recovering = false,
    this.completed = false,
    this.comeback = false,
    this.away = 0,
    this.missed = 0,
    this.overdue = false,
    this.waterings = 0,
    this.toNext,
  });

  final Species species;
  final int stage, health, growth, away, missed, waterings;
  final bool recovering, completed, comeback, overdue;
  final int? toNext;

  String get stageName => stageNames[species]![stage];
  String get mood => plantMoods[health];
  String get stateLabel => completed
      ? 'Bearing fruit'
      : recovering
      ? 'Recovering'
      : plantMoodLabels[health];

  String get caption {
    if (completed) return 'Bearing fruit · goal reached';
    if (recovering) return 'Recovering · keep going';
    String days(int n) => '$n missed day${n == 1 ? '' : 's'}';
    return switch (health) {
      4 => 'Growing well · $stageName',
      3 => 'Doing fine · check in soon',
      2 => missed > 0 ? 'Thirsty · ${days(missed)}' : 'Thirsty · it\'s been $away days',
      1 => missed > 0 ? 'Wilting · ${days(missed)}' : 'Wilting · $away days without you',
      _ => overdue ? 'Rotting · the date has passed' : 'Rotting · one check-in starts the recovery',
    };
  }

  String get label => '${speciesNames[species]}: $stageName, $mood${recovering ? ', recovering' : ''}';

  PlantState withSpecies(Species value) => PlantState(
    species: value,
    stage: stage,
    health: health,
    growth: growth,
    recovering: recovering,
    completed: completed,
    comeback: comeback,
    away: away,
    missed: missed,
    overdue: overdue,
    waterings: waterings,
    toNext: toNext,
  );

  @override
  bool operator ==(Object other) =>
      other is PlantState &&
      other.species == species &&
      other.stage == stage &&
      other.health == health &&
      other.growth == growth &&
      other.recovering == recovering &&
      other.completed == completed &&
      other.comeback == comeback &&
      other.away == away &&
      other.missed == missed &&
      other.overdue == overdue &&
      other.waterings == waterings;

  @override
  int get hashCode => Object.hash(species, stage, health, growth, recovering, completed, comeback, away, missed, waterings);
}

PlantState habitPlant(Json habit, DateTime today) {
  final species = habitSpecies(habit), hardy = isHardy(species), marks = habitMarks(habit, today);
  var g = 0, h = 4, before = 4, missed = 0, low = false, comeback = false, waterings = 0;
  var last = DayMark.rest, previous = DayMark.rest;
  for (final (i, mark) in marks.indexed) {
    final isToday = i == marks.length - 1;
    if (isToday) before = h;
    switch (mark) {
      case DayMark.done:
        g++;
        waterings++;
        h = min(4, h + 1);
        if (h == 4 && low) {
          low = false;
          if (isToday) comeback = true;
        }
        missed = 0;
      case DayMark.missed:
        missed++;
        if (!hardy || previous == DayMark.missed) {
          h = max(0, h - 1);
          if (h == 0) g = max(0, g - 2);
        }
        if (h <= 1) low = true;
      case DayMark.rest:
        continue;
    }
    previous = last = mark;
  }
  final stage = plantStage(g);
  return PlantState(
    species: species,
    stage: stage,
    health: h,
    growth: g,
    recovering: (last == DayMark.done && h < 4) || h > before,
    comeback: comeback,
    missed: missed,
    waterings: waterings,
    toNext: stage < 7 ? plantThresholds[stage + 1] - g : null,
  );
}

int goalHealth(int days, {bool hardy = false}) {
  const bands = [2, 4, 7, 13], hardyBands = [3, 6, 11, 20];
  final limits = hardy ? hardyBands : bands;
  for (var i = 0; i < limits.length; i++) {
    if (days <= limits[i]) return 4 - i;
  }
  return 0;
}

DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

Set<DateTime> goalCheckInDays(Json goal) => {for (final c in checkInsOf(goal)) ?parseDay(c['at'])};

({int health, int away, bool overdue}) _goalHealth(Json goal, DateTime today, bool hardy) {
  final days = goalCheckInDays(goal).where((d) => !d.isAfter(today));
  final last = days.isEmpty ? parseDay(goal['created_at']) : days.reduce((a, b) => a.isAfter(b) ? a : b);
  final away = last == null ? 0 : max(0, today.difference(last).inDays);
  final deadline = parseDeadline(goal), overdue = deadline != null && deadline.isBefore(today);
  return (health: overdue ? 0 : goalHealth(away, hardy: hardy), away: away, overdue: overdue);
}

PlantState goalPlant(Json goal, DateTime now) {
  final species = goalSpecies(goal), today = _day(now), waterings = checkInsOf(goal).length;
  if (isComplete(goal)) {
    return PlantState(species: species, stage: 7, health: 4, growth: 100, completed: true, waterings: waterings);
  }
  final hardy = isHardy(species), days = goalCheckInDays(goal).where((d) => !d.isAfter(today)).length;
  final measured = hasTarget(goal) || stepsOf(goal).isNotEmpty;
  final stage = measured ? min(6, (goalProgress(goal) * 7 + 1e-9).floor()) : min(6, plantStage(days));
  final current = _goalHealth(goal, today, hardy);
  final yesterday = _goalHealth(goal, today.subtract(const Duration(days: 1)), hardy);
  final checkedToday = goalCheckInDays(goal).contains(today);
  final checkedBefore = goalCheckInDays(goal).any((d) => d.isBefore(today));
  return PlantState(
    species: species,
    stage: stage,
    health: current.health,
    growth: measured ? stage : days,
    recovering: current.health > yesterday.health,
    comeback: checkedToday && checkedBefore && current.health == 4 && yesterday.health <= 1 && !current.overdue,
    away: current.away,
    overdue: current.overdue,
    waterings: waterings,
    toNext: measured || stage >= 6 ? null : plantThresholds[stage + 1] - days,
  );
}
