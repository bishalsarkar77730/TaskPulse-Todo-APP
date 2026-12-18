import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/models/merge.dart';
import 'package:taskpulse/services/money_widget.dart';

import 'support.dart';

class FakeMoneyWidget implements MoneyWidgetPlatform {
  final saved = <Json?>[];

  @override
  Future<bool> save(Json? money) async {
    saved.add(money);
    return true;
  }
}

void main() {
  final now = DateTime(2026, 12, 18, 9);

  test('spent today, spent this month and what is left of the budget', () async {
    final db = await signedInPhone();
    final fin = FinanceController(db, clock: () => now);
    expect(moneyWidgetData(db, now), {
      'date': '2026-12-18',
      'month': '2026-12',
      'today': 0.0,
      'spent': 0.0,
      'budget': null,
      'symbol': '₹',
    });

    await fin.addSpend('2026-12-18', 'Swiggy', 450, noAccount, category: 'Food');
    await fin.addSpend('2026-12-18', 'Bus', 50.5, noAccount, category: 'Travel');
    await fin.addSpend('2026-12-02', 'Rent', 1500, noAccount, category: 'Fixed');
    await fin.addSpend('2026-12-18', 'Piggy bank', 1000, noAccount, category: savingCategory);
    await fin.addSpend('2026-11-30', 'Last month', 999, noAccount);
    final data = moneyWidgetData(db, now)!;
    expect((data['today'], data['spent'], data['budget']), (500.5, 2000.5, null));
    expect(moneyWidgetLines(data), (today: 'Spent today ₹500.50', month: '₹2,000.50 spent this month', progress: null));

    await fin.setCategoryLimits({'Food': 3000, 'Travel': 1000});
    expect(moneyWidgetData(db, now)!['budget'], 4000.0);
    final limited = moneyWidgetLines(moneyWidgetData(db, now))!;
    expect(limited.month, '₹1,999.50 left this month');
    expect(limited.progress, closeTo(0.5, 0.001));

    await fin.setBudget(salary: 1500);
    final over = moneyWidgetLines(moneyWidgetData(db, now))!;
    expect(over.month, '₹500.50 over budget');
    expect(over.progress, 1.0);

    expect(moneyWidgetLines(null), isNull);
  });

  test('pushes when money changes, once per change, and clears on sign out', () async {
    final db = await signedInPhone();
    final platform = FakeMoneyWidget();
    final widget = MoneyWidget(db, platform: platform, clock: () => now);
    addTearDown(widget.dispose);
    widget.start();
    await widget.push();
    expect(platform.saved.single!['spent'], 0.0);

    await FinanceController(db, clock: () => now).addSpend('2026-12-18', 'Tea', 20, noAccount);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(platform.saved.last!['today'], 20.0);
    final count = platform.saved.length;
    await widget.push();
    expect(platform.saved.length, count);

    await db.auth.signOut();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(platform.saved.last, isNull);
  });
}
