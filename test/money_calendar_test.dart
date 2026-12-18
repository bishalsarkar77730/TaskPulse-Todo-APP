import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/pages/calendar/calendar_page.dart';

import 'support.dart';

void main() {
  testWidgets('money days show on the calendar and can be hidden', (tester) async {
    final today = DateTime.now();
    final db = (await tester.runAsync(() async {
      final db = await signedInPhone();
      await FinanceController(db).saveWallet('HDFC', -2500, kind: 'card', dueDay: today.day);
      return db;
    }))!;
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: db),
          ChangeNotifierProvider.value(value: db.sync),
        ],
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const CalendarPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Money'), findsOneWidget);
    expect(find.text('HDFC card bill due'), findsOneWidget);
    expect(find.text('₹2,500'), findsOneWidget);

    await tester.tap(find.byTooltip('Hide money'));
    await tester.pumpAndSettle();
    expect(find.text('HDFC card bill due'), findsNothing);
    expect(db.setting('calendar_show_money'), false);
  });
}
