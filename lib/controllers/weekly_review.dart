import '../core/format.dart';
import '../models/database.dart';
import '../models/merge.dart';
import 'goals.dart';
import 'habits.dart';

const weeklyReviewKey = 'weekly_review_done';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);

String isoWeek(DateTime date) {
  final day = _utc(date), thursday = day.add(Duration(days: 4 - day.weekday));
  final week = (thursday.difference(DateTime.utc(thursday.year)).inDays ~/ 7) + 1;
  return '${thursday.year}-W${'$week'.padLeft(2, '0')}';
}

DateTime reviewWeekStart(DateTime now) {
  final day = _day(now);
  return addDays(day, day.weekday == DateTime.sunday ? -6 : 1 - day.weekday - 7);
}

typedef ReviewTask = ({String date, Json task});
typedef ReviewHabit = ({Json habit, int done, int scheduled, bool kept, int streak});
typedef ReviewGoal = ({Json goal, String progress});

class WeeklyReview {
  WeeklyReview({
    required this.week,
    required this.start,
    required this.completed,
    required this.slipped,
    required this.habits,
    required this.goals,
  });

  final String week;
  final DateTime start;
  final List<ReviewTask> completed, slipped;
  final List<ReviewHabit> habits;
  final List<ReviewGoal> goals;

  DateTime get end => addDays(start, 6);
  List<ReviewHabit> get counted => [
    for (final h in habits)
      if (h.scheduled > 0 || h.done > 0) h,
  ];
  int get kept => counted.where((h) => h.kept).length;

  String get headline {
    final done = completed.length;
    final parts = ['$done task${done == 1 ? '' : 's'} done', '${slipped.length} slipped'];
    if (counted.isNotEmpty) parts.add('$kept of ${counted.length} habit${counted.length == 1 ? '' : 's'} kept');
    return '${parts.join(', ')}.';
  }
}

class WeeklyReviewController {
  WeeklyReviewController(this.db, {this.now = DateTime.now});
  final AppDatabase db;
  final DateTime Function() now;

  DateTime get weekStart => reviewWeekStart(now());
  String get week => isoWeek(weekStart);
  String get done => '${db.setting(weeklyReviewKey) ?? ''}';
  bool get isDue => done.compareTo(week) < 0;

  Future<void> finish() async {
    if (isDue) await db.setSetting(weeklyReviewKey, week);
  }

  List<DateTime> planDays() {
    final next = addDays(weekStart, 7), day = _day(now());
    final first = day.isAfter(next) ? day : next;
    return [for (var i = 0; i < 7; i++) addDays(first, i)];
  }

  WeeklyReview review() {
    final start = weekStart, end = addDays(start, 6), today = _day(now());
    final first = dateKey(start), last = dateKey(end), todayKey = dateKey(today);
    final completed = <ReviewTask>[], slipped = <ReviewTask>[];
    for (final doc in db.tasks.from(first)) {
      final date = '${doc['date']}';
      final inWeek = date.compareTo(last) <= 0, overdue = date.compareTo(todayKey) < 0;
      if (!inWeek && !overdue) continue;
      for (final task in tasksOf(doc)) {
        if (task['completed'] == true) {
          if (inWeek) completed.add((date: date, task: task));
        } else {
          slipped.add((date: date, task: task));
        }
      }
    }
    int order(ReviewTask a, ReviewTask b) => a.date.compareTo(b.date);
    completed.sort(order);
    slipped.sort(order);
    return WeeklyReview(
      week: isoWeek(start),
      start: start,
      completed: completed,
      slipped: slipped,
      habits: [for (final habit in HabitsController(db, now: now).habits()) _habit(habit, start, today)],
      goals: [
        for (final goal in db.goals.views())
          if (_touched(goal, first, last)) (goal: goal, progress: progressText(goal)),
      ],
    );
  }

  static bool _touched(Json goal, String first, String last) {
    final day = parseDay(goal['progressed_at']);
    if (day == null) return false;
    final key = dateKey(day);
    return key.compareTo(first) >= 0 && key.compareTo(last) <= 0;
  }

  static ReviewHabit _habit(Json habit, DateTime start, DateTime today) {
    final planned = plannedDays(habit), checkins = checkinDates(habit), skips = skipDates(habit);
    final now = _utc(today);
    var begin = parseDay(habit['start_date']) ?? now;
    for (final day in checkins) {
      if (!day.isAfter(now) && day.isBefore(begin)) begin = day;
    }
    var done = 0, scheduled = 0, missed = 0;
    for (var i = 0; i < 7; i++) {
      final day = _utc(addDays(start, i));
      if (day.isAfter(now)) break;
      final did = checkins.contains(day);
      if (did) done++;
      if (day.isBefore(begin) || !planned(day) || skips.contains(day)) continue;
      scheduled++;
      if (!did && day != now) missed++;
    }
    return (
      habit: habit,
      done: done,
      scheduled: scheduled,
      kept: missed == 0,
      streak: habitStats(habit, now).currentStreak,
    );
  }
}
