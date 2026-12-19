import 'dart:math';

import 'package:intl/intl.dart';

import '../../models/merge.dart';
import 'story.dart';
import 'timeline.dart';

const goalRhythm = 3;

class GrowthRing {
  const GrowthRing(this.month, this.done, this.of, {this.comeback = false, this.rhythm = 1});

  final DateTime month;
  final int done, of, rhythm;
  final bool comeback;

  double get strength => of == 0 ? 0 : min(1, done * rhythm / of);

  String get label => '${DateFormat('MMMM yyyy').format(month)}: $done of $of days';

  String get shortLabel => '${DateFormat('MMMM').format(month)}: $done of $of days';

  @override
  bool operator ==(Object other) =>
      other is GrowthRing &&
      other.month == month &&
      other.done == done &&
      other.of == of &&
      other.comeback == comeback &&
      other.rhythm == rhythm;

  @override
  int get hashCode => Object.hash(month, done, of, comeback, rhythm);

  @override
  String toString() => '${DateFormat('yyyy-MM').format(month)} $done/$of${comeback ? ' comeback' : ''}';
}

List<GrowthRing> _rings(List<GardenDay> days, List<Milestone> story, {required bool goal}) {
  final comebacks = {
    for (final m in story)
      if (m.kind == MilestoneKind.comeback) DateTime.utc(m.date.year, m.date.month),
  };
  final rings = <GrowthRing>[];
  DateTime? month;
  var done = 0, of = 0;
  void close() {
    if (month == null) return;
    rings.add(GrowthRing(month, done, of, comeback: comebacks.contains(month), rhythm: goal ? goalRhythm : 1));
  }

  for (final d in days) {
    final m = DateTime.utc(d.day.year, d.day.month);
    if (m != month) {
      close();
      (month, done, of) = (m, 0, 0);
    }
    if (d.done) done++;
    if (goal ? d.kind != DayKind.pending : d.counts) of++;
  }
  close();
  return rings;
}

List<GrowthRing> habitRings(Json habit, DateTime today) =>
    _rings(habitDays(habit, today), habitStory(habit, today), goal: false);

List<GrowthRing> goalRings(Json goal, DateTime today) => _rings(goalDays(goal, today), goalStory(goal, today), goal: true);
