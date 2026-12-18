import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/notes.dart';
import 'package:taskpulse/controllers/search.dart';
import 'package:taskpulse/controllers/tasks.dart';
import 'package:taskpulse/controllers/vault.dart';
import 'package:taskpulse/core/crypto.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/models/sync.dart';
import 'package:taskpulse/pages/calendar/calendar_page.dart';
import 'package:taskpulse/pages/dashboard/dashboard_page.dart';
import 'package:taskpulse/pages/goals/goals_page.dart';
import 'package:taskpulse/pages/habits/habit_detail_page.dart';
import 'package:taskpulse/pages/habits/habits_page.dart';
import 'package:taskpulse/pages/money/money_page.dart';
import 'package:taskpulse/pages/notes/notes_page.dart';
import 'package:taskpulse/pages/passwords/passwords_page.dart';
import 'package:taskpulse/pages/reminders/reminders_page.dart';
import 'package:taskpulse/pages/search/search_page.dart';
import 'package:taskpulse/pages/settings/trash_page.dart';
import 'package:taskpulse/pages/shell.dart';
import 'package:taskpulse/pages/today/today_page.dart';
import 'package:taskpulse/services/notifications.dart';
import 'package:taskpulse/services/spending.dart';
import 'package:taskpulse/services/work_mode.dart';

import 'support.dart';

const _days = 3650, _busyDay = 150;

class _Quiet extends NotificationService {
  _Quiet(super.db);
  @override
  Future<void> askOnce() async {}
}

Future<void> fillTenYears(AppDatabase db) async {
  final random = Random(1), now = dateOnly(DateTime.now()), stamp = nowIso(), month = monthKey(now);
  String day(int back) => dateKey(addDays(now, -back));
  Future<void> put(String name, Iterable<Json> rows, {String key = 'id', bool nested = false}) => db.store.putAll(
    name,
    db.uid,
    {
      for (final r in rows)
        '${r[key]}': {if (nested) 'data': r else ...r, 'user_id': db.uid, 'updated_at': '${r['updated_at'] ?? stamp}'},
    },
  );
  Json task(String id, bool done) => {...newTask('Task $id for the day'), 'id': id, 'completed': done};

  await put('todos', key: 'date', [
    for (var d = -30; d < _days; d++)
      {
        'date': day(d),
        'tasks': [for (var i = 0; i < (d == 0 ? _busyDay : 8); i++) task('$d-$i', d > 3 || i.isEven)],
      },
  ]);
  final categories = ['General', 'Food', 'Travel', 'Health'];
  Json spend(int i, String date) => {
    'id': 's$i',
    'date': date,
    'where': 'Shop ${i % 97}',
    'amount': 10.0 + i % 500,
    'source': 'Bank',
    'category': categories[i % 4],
  };
  await put('spends', [
    for (var i = 0; i < 13500; i++) spend(i, day(40 + i % (_days - 40))),
    for (var i = 13500; i < 15000; i++) spend(i, '$month-${'${1 + i % 12}'.padLeft(2, '0')}'),
  ]);
  await put('wallets', [
    {'id': 'Bank', 'balance': 1000.0, 'kind': 'bank'},
    {'id': 'Cash', 'balance': 50.0},
  ]);
  await put('transfers', [
    for (var i = 0; i < 300; i++)
      {'id': 't$i', 'date': day(i * 10), 'from_acc': 'Bank', 'to_acc': 'Cash', 'amount': 10.0, 'kind': 'withdraw'},
  ]);
  await put('fixed_spends', [
    for (var i = 0; i < 60; i++)
      {'id': 'b$i', 'where': 'Bill $i', 'amount': 10.0, 'source': 'Bank', 'tenure': 'Monthly'},
  ]);
  await put('borrowing', [
    for (var i = 0; i < 40; i++)
      {'id': 'l$i', 'where': 'Loan $i', 'amount_rem': 100.0, 'month_rem': 4, 'monthly_pay': 10.0, 'source': 'Bank'},
  ]);
  await put('given_money', [
    for (var i = 0; i < 300; i++)
      {'id': 'g$i', 'person': 'Person $i', 'amount': 10.0, 'returned': 0.0, 'status': 'Pending', 'date': day(i)},
  ]);
  await put('initialized_months', [
    {'id': '${month}_${db.uid}', 'month': month},
  ]);
  String note(int i) {
    final words = [for (var w = 0; w < (i % 20 == 0 ? 6500 : 120); w++) 'word${random.nextInt(999)}'];
    return '<!DOCTYPE HTML><html><head><meta name="qrichtext" content="1" /><style type="text/css">p { }</style></head>'
        '<body>${[for (var w = 0; w < words.length; w += 20) '<p style=" margin-top:0px;">Tea &amp; '
              '${words.skip(w).take(20).join(' ')}</p>'].join('\n')}</body></html>';
  }

  await put('notes', [
    for (var i = 0; i < 2000; i++)
      {'id': 'n$i', 'title': 'Note $i', 'content': note(i), 'updated_at': '${day(i)}T10:00:00.000000'},
  ]);
  await put('reminders', [
    for (var i = 0; i < 60; i++)
      {'id': 'r$i', 'text': 'Remind $i', 'enabled': true, 'mode': 'interval', 'interval': 20},
  ]);
  await put('passwords', [
    for (var i = 0; i < 500; i++)
      {'id': 'p$i', 'service': 'Site $i', 'username': 'me$i', 'password': 'x', 'url': '', 'notes': ''},
  ]);
  await put('habits', nested: true, [
    for (var i = 0; i < 40; i++)
      {
        'id': 'h$i',
        'name': 'Habit $i',
        'start_date': day(_days),
        'created_at': '$i',
        'days': <int>[],
        'checkins': [
          for (var d = _days; d > 0; d--)
            if ((d + i) % 9 != 0) day(d),
        ],
      },
  ]);
  await put('goals', nested: true, [
    for (var i = 0; i < 200; i++)
      {
        'id': 'o$i',
        'title': 'Goal $i',
        'category': 'Other',
        'deadline': day(-i),
        'created_at': '$i',
        'steps': [
          for (var s = 0; s < 10; s++) {'id': '$s', 'text': 'Step $s', 'done': s < 4},
        ],
      },
  ]);
  await put('trash', [
    for (var i = 0; i < 1000; i++)
      {
        'id': 'x$i',
        'type': 'note',
        'label': 'Old $i',
        'payload': {'id': 'x$i'},
        'deleted_at': stamp,
      },
  ]);
}

final _report = StringBuffer();

Future<int> _longestBlock(Future<void> Function() work) async {
  final watch = Stopwatch()..start();
  var last = 0, longest = 0;
  void beat() {
    longest = max(longest, watch.elapsedMilliseconds - last);
    last = watch.elapsedMilliseconds;
  }

  final beats = Timer.periodic(Duration.zero, (_) => beat());
  await work();
  beat();
  beats.cancel();
  return longest;
}

extension on WidgetTester {
  int get elements => allElements.length;
  Future<int> timed(Future<void> Function() work) async {
    final watch = Stopwatch()..start();
    await work();
    return watch.elapsedMilliseconds;
  }

  Future<void> measure(
    String name,
    AppDatabase db,
    Widget page, {
    VaultController? vault,
    required int most,
    int tab = -1,
    String? search,
  }) async {
    view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    var first = await timed(
      () => pumpWidget(
        MultiProvider(
          key: UniqueKey(),
          providers: [
            ChangeNotifierProvider.value(value: db),
            ChangeNotifierProvider<SyncService>.value(value: db.sync),
            Provider<NotificationService>.value(value: _Quiet(db)),
            ChangeNotifierProvider(create: (_) => WorkMode(db)),
            ChangeNotifierProvider(create: (_) => NoteSpending(db)),
            if (vault == null)
              ChangeNotifierProvider(create: (_) => VaultController(db))
            else
              ChangeNotifierProvider.value(value: vault),
          ],
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            localizationsDelegates: FlutterQuillLocalizations.localizationsDelegates,
            home: page,
          ),
        ),
      ),
    );
    if (tab >= 0) {
      await pump(const Duration(milliseconds: 500));
      widget<TabBar>(find.byType(TabBar)).controller!.index = tab;
      first = await timed(pump);
    }
    if (search != null) {
      await enterText(find.byType(TextField), search);
      first = await timed(() => pump(const Duration(milliseconds: 250)));
    }
    await pump(const Duration(seconds: 1));
    final built = elements;
    db.changed();
    final again = await timed(pump);
    final list = find.byType(Scrollable).hitTestable().last;
    var scroll = 0;
    for (var i = 0; i < 10; i++) {
      await drag(list, const Offset(0, -700), warnIfMissed: false);
      scroll = max(scroll, await timed(pump));
    }
    _report.writeln('| $name | $first | $again | $scroll | $built |');
    expect(takeException(), isNull);
    expect(built, lessThan(most), reason: '$name builds only what is near the screen');
  }
}

void main() {
  testWidgets('ten years of records', timeout: const Timeout(Duration(minutes: 8)), (tester) async {
    final db = (await tester.runAsync(() async {
      final db = await signedInPhone();
      await fillTenYears(db);
      return db;
    }))!;
    final vault = VaultController(db, deriveKey: (master, salt) async => Fernet(pbkdf2Sync(master, salt, 2)));
    await tester.runAsync(() async {
      final salt = randomBytes(16), key = Fernet(pbkdf2Sync('correct horse 1', salt, 2));
      await db.vault.save({
        'key': 'vault',
        'salt': base64.encode(salt),
        'verification': key.encrypt(vaultVerificationText),
      });
      await vault.unlock('correct horse 1');
    });

    final most = const bool.fromEnvironment('MEASURE') ? 1 << 30 : 3200;
    await tester.measure('Today, $_busyDay tasks', db, const TodayPage(), most: most);
    await tester.measure('Calendar', db, const CalendarPage(), most: most);
    await tester.measure('Dashboard', db, const DashboardPage(), most: most);
    for (final (i, name) in const ['Overview', 'Expenses', 'Accounts', 'Bills', 'Loans'].indexed) {
      await tester.measure('Money: $name', db, const MoneyPage(), tab: i, most: most);
    }
    await tester.measure('Notes', db, const NotesPage(), most: most);
    await tester.measure('Notes, searching', db, const NotesPage(), search: 'word12 ', most: most);
    await tester.measure('Search, common word', db, const SearchPage(), search: 'task', most: most);
    await tester.measure('Search, no result', db, const SearchPage(), search: 'zzzz', most: most);
    await tester.measure('Reminders', db, const RemindersPage(), most: most);
    await tester.measure('Passwords', db, const PasswordsPage(), vault: vault, most: most);
    await tester.measure('Habits', db, const HabitsPage(), most: most);
    await tester.measure('One habit', db, const HabitDetailPage('h1'), most: most);
    await tester.measure('Goals', db, const GoalsPage(), most: most);
    await tester.measure('Recently deleted', db, const TrashPage(), most: most);

    await tester.runAsync(() async {
      bool wanted() => true;
      db.changed();
      final all = await _longestBlock(() => gather(RecordSearch(db).scan('zzzz'), wanted: wanted));
      final notes = await _longestBlock(() => gather(NotesController(db).scan('zzzz'), wanted: wanted));
      _report
        ..writeln('| Search everything, longest block | $all | | | |')
        ..writeln('| Search notes, longest block | $notes | | | |');
    });

    await tester.runAsync(() => db.setSetting('finance_summary_seen', '9999-12'));
    await tester.runAsync(() => db.setSetting('weekly_review_done', '9999-W52'));
    await tester.measure('App, Today in front', db, const Shell(), most: most);
    for (final tab in ['Calendar', 'Money', 'Notes', 'More', 'Today']) {
      await tester.tap(find.text(tab).last);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
    db.changed();
    final hidden = await tester.timed(tester.pump);
    _report.writeln('| App, every tab opened, a change | | $hidden | | ${tester.elements} |');
    debugPrint('| Page | open ms | change ms | scroll ms | widgets |\n|---|---|---|---|---|\n$_report');
    vault.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 10));
  });
}
