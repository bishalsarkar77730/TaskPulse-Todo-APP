import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/main.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/services/notifications.dart';
import 'package:taskpulse/widgets/widgets.dart';

import 'money_pages_test.dart' show fill, month;
import 'screenshot.dart';
import 'support.dart';

class Quiet extends NotificationService {
  Quiet(super.db);
  @override
  Future<void> start() async {}
  @override
  Future<void> askOnce() async {}
}

const out = r'C:\Users\bisha\AppData\Local\Temp\claude\s\320067698475\scratchpad\frost-money-phone';

Future<void> more(AppDatabase db) async {
  await fill(db);
  final fin = FinanceController(db);
  await fin.addCardEmi(today(), 'Television', 24000, 'Credit card', category: 'Shopping', months: 6, rate: 13);
  await fin.saveSaving(
    month,
    'Goa trip',
    4000,
    'SBI',
    goalAmount: 60000,
    goalDate: shiftMonth(month, 10),
    savedStart: 12000,
  );
  await fin.splitBill(today(), 'Dinner at Toit', 'SBI', 'Food', 900, {'Asha': 900, 'Kabir': 900});
}

void main() {
  setUpAll(loadFonts);

  for (final theme in ['Dark', 'Light']) {
    testWidgets('money $theme', (tester) async {
      tester.view
        ..physicalSize = const Size(800, 1720)
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final db = (await tester.runAsync(() async {
        final db = await signedInPhone();
        await more(db);
        await db.setSetting('theme', theme);
        await db.setSetting('finance_summary_seen', '9999-12');
        await db.setSetting('weekly_review_done', '9999-W52');
        return db;
      }))!;
      await tester.pumpWidget(TaskPulseApp(db, notifications: Quiet(db)));
      await tester.pumpAndSettle();
      final t = theme.toLowerCase();
      await tester.tap(find.text('Money').last);
      await tester.pumpAndSettle();

      Future<void> scrolled(String name, {int pages = 4}) async {
        await shot(tester, '$out/$t-$name.png');
        for (var i = 1; i <= pages; i++) {
          await tester.dragFrom(const Offset(200, 700), const Offset(0, -640));
          await tester.pumpAndSettle();
          await shot(tester, '$out/$t-$name-$i.png');
        }
        for (var i = 0; i < 8; i++) {
          await tester.dragFrom(const Offset(200, 300), const Offset(0, 640));
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      Future<void> tab(String name) async {
        final tab = find.widgetWithText(Tab, name);
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
      }

      await scrolled('overview', pages: 5);
      await tab('Expenses');
      await scrolled('expenses', pages: 2);
      await tab('Accounts');
      await scrolled('accounts', pages: 3);
      await tab('Bills & savings');
      await scrolled('plans', pages: 2);
      await tab('Loans & lending');
      await scrolled('loans', pages: 2);
      await tab('Budget');
      await scrolled('budget', pages: 3);

      await tab('Overview');
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await shot(tester, '$out/$t-sheet-expense.png');
      Navigator.of(tester.element(find.byType(FilledButton).last)).pop();
      await tester.pumpAndSettle();

      await tab('Accounts');
      await tester.tap(find.text('Pay bill').first);
      await tester.pumpAndSettle();
      await shot(tester, '$out/$t-sheet-paybill.png');
      Navigator.of(tester.element(find.byType(FilledButton).last)).pop();
      await tester.pumpAndSettle();

      await tab('Loans & lending');
      await tester.tap(find.byTooltip('Change status').first);
      await tester.pumpAndSettle();
      await shot(tester, '$out/$t-menu-status.png');
      await tester.tapAt(const Offset(20, 300));
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(Scaffold).last);
      confirm(
        context,
        title: 'Delete transfer?',
        message: 'Every month it was marked paid is reversed.',
        action: 'Delete',
        destructive: true,
      );
      await tester.pumpAndSettle();
      await shot(tester, '$out/$t-dialog.png');
      Navigator.of(tester.element(find.text('Delete transfer?'))).pop();
      await tester.pumpAndSettle();

      await tab('Overview');
      for (var i = 0; i < 12 && find.text('Monthly summary').hitTestable().evaluate().isEmpty; i++) {
        await tester.dragFrom(const Offset(200, 700), const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Monthly summary'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      await scrolled('summary', pages: 2);

      await tester.pumpWidget(const SizedBox());
      db.sync.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
