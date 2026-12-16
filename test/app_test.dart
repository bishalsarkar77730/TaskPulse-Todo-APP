import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/main.dart';
import 'package:taskpulse/services/notifications.dart';

import 'support.dart';

class QuietNotifications extends NotificationService {
  QuietNotifications(super.db);
  @override
  Future<void> start() async {}
}

void main() {
  testWidgets('every tab opens, on phones and tablets', (tester) async {
    final db = (await tester.runAsync(signedInPhone))!;
    for (final size in const [Size(320, 640), Size(412, 915), Size(1100, 800)]) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(TaskPulseApp(db, key: ValueKey(size), notifications: QuietNotifications(db)));
      await tester.pumpAndSettle();
      for (final tab in ['Calendar', 'Money', 'Notes', 'More', 'Today']) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
      }
    }
  });
}
