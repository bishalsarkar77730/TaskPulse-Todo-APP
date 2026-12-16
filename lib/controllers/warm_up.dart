import '../core/format.dart';
import '../models/database.dart';
import 'habits.dart';

Iterable<void> warmUp(AppDatabase db) sync* {
  yield* db.store.views(db.habits.name, db.uid);
  final habits = HabitsController(db);
  for (final habit in habits.habits()) {
    habits.stats(habit);
    yield null;
  }
  yield* db.store.decrypt(db.spends.name, db.uid, viewing: '"${today().substring(0, 7)}');
  yield* db.notes.stamps();
  yield* db.store.views(db.goals.name, db.uid);
  yield* db.store.decrypt(db.tasks.name, db.uid);
}
