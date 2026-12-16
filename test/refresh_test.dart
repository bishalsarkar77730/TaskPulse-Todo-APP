import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/main.dart';

import 'app_test.dart' show QuietNotifications;
import 'support.dart';

void main() {
  testWidgets('refresh brings in changes from another device', (tester) async {
    final server = MemoryRemote();
    final db = (await tester.runAsync(() => signedInPhone(openRemote: server.open)))!;
    addTearDown(db.sync.dispose);
    await tester.pumpWidget(TaskPulseApp(db, notifications: QuietNotifications(db)));
    await tester.pump();
    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Refresh').hitTestable());
    await tester.pumpAndSettle();
    expect(find.textContaining('on this phone only'), findsOneWidget);

    db.sync.configure('mongodb://mine');
    await tester.runAsync(db.sync.syncNow);
    await server.upsertAll('notes', [
      (where: {'id': 'n', 'user_id': db.uid}, set: {'title': 'From the PC', 'content': '', 'updated_at': '2099-01-01'}),
    ]);
    await tester.tap(find.byTooltip('Refresh').hitTestable());
    await tester.pump();
    for (var i = 0; i < 100 && find.text('Everything is up to date').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('From the PC'), findsOneWidget);
    expect(find.text('Everything is up to date'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    db.sync.configure(null);
  });

  testWidgets('a list stays where it was, and hidden pages catch up when they are shown', (tester) async {
    final db = (await tester.runAsync(signedInPhone))!;
    addTearDown(db.sync.dispose);
    await tester.runAsync(() async {
      for (var i = 10; i < 70; i++) {
        await db.reminders.save({
          'id': '$i',
          'text': 'Remind $i',
          'enabled': false,
          'mode': 'interval',
          'interval': 20,
        });
      }
    });
    await tester.pumpWidget(TaskPulseApp(db, notifications: QuietNotifications(db)));
    await tester.pump();
    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Remind 10'), findsNothing);
    await tester.tap(find.text('Reminders'));
    await tester.pumpAndSettle();
    expect(find.text('Remind 69'), findsNothing, reason: 'only rows near the screen are built');
    await tester.drag(find.text('Remind 12'), const Offset(0, -1500));
    await tester.pumpAndSettle();
    final row = find.textContaining('Remind').hitTestable().first, name = tester.widget<Text>(row).data!;
    final place = tester.getTopLeft(find.text(name));

    await tester.runAsync(() => db.notes.save({'id': 'n', 'title': 'Added meanwhile', 'content': ''}));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text(name)), place);
    expect(find.text('Added meanwhile', skipOffstage: false), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notes'));
    await tester.pump();
    expect(find.text('Added meanwhile'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
