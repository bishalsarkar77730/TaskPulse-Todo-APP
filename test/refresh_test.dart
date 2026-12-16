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
      (where: {'id': 'n', 'user_id': db.uid}, set: {'title': 'From the PC', 'content': '', 'updated_at': '2099-01-01'})
    ]);
    await tester.tap(find.byTooltip('Refresh').hitTestable());
    await tester.pump();
    // The sync alternates between the disk (real time) and the screen (test time).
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
}
