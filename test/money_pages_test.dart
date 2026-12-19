import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:taskpulse/controllers/finance.dart';
import 'package:taskpulse/core/format.dart';
import 'package:taskpulse/core/theme.dart';
import 'package:taskpulse/models/database.dart';
import 'package:taskpulse/pages/money/common.dart';
import 'package:taskpulse/pages/money/money_page.dart';
import 'package:taskpulse/widgets/widgets.dart';

import 'support.dart';

const tabs = ['Overview', 'Expenses', 'Accounts', 'Bills & savings', 'Loans & lending', 'Budget'];
final month = monthKey(DateTime.now());

Future<void> fill(AppDatabase db) async {
  final fin = FinanceController(db);
  await fin.setBudget(salary: 60000, salaryDate: 1);
  await fin.saveWallet('SBI', 84250.5);
  await fin.saveWallet('Household joint savings account', 1234567.89);
  await fin.saveWallet('Wallet', 1800, kind: 'cash');
  await fin.saveWallet('Credit card', -12400, kind: 'card', creditLimit: 50000, billDay: 5, dueDay: 25);
  await fin.setCategoryLimits({'Food': 3000, 'Shopping': 4000, 'Travel': 5000});
  for (final (day, where, amount, category) in [
    ('01', 'Weekly groceries and household things', 2350.75, 'Groceries'),
    ('02', 'Lunch', 280.0, 'Food'),
    ('02', 'Dinner with the team', 2950.0, 'Food'),
    ('03', 'Shoes', 3600.0, 'Shopping'),
    ('04', 'Train', 640.0, 'Travel'),
    ('05', 'Pharmacy', 410.5, 'Health'),
    ('06', 'Streaming', 499.0, 'Subscriptions'),
    ('07', 'Course', 1500.0, 'Education'),
    ('08', 'Cinema', 700.0, 'Entertainment'),
    ('08', 'Birthday', 900.0, 'Gifts'),
    ('09', 'Broken window', 1200.0, 'Extras'),
  ]) {
    await fin.addSpend('$month-$day', where, amount, category == 'Food' ? 'Wallet' : 'SBI', category: category);
  }
  final rent = await fin.saveBill(month, 'Rent', 15000, 'SBI');
  await fin.setBillStatus(rent['id'], month, paid);
  await fin.saveBill(month, 'Gas cylinder', 910, 'SBI', tenure: 'Cyclic', cycle: 45, lastPaid: '2026-01-20');
  await fin.saveSaving(month, 'Index fund', 8000, 'SBI', status: paid);
  final loan = (await fin.saveLoan('Bike loan', 30000, 10, 3000, 'SBI'))!;
  await fin.setEmiStatus(loan['id'], month, paid);
  await fin.saveLoan('Phone', 0, 0, 1500, 'SBI');
  await fin.saveLoan('Laptop', 36000, 12, 3000, 'Credit card');
  await fin.saveBill(month, 'Netflix', 649, 'Credit card', subscription: true, renewDay: 20);
  await fin.saveBill(
    month,
    'Prime',
    1499,
    'SBI',
    tenure: 'Cyclic',
    cycle: 365,
    lastPaid: '2026-03-02',
    subscription: true,
  );
  await fin.addTransfer(month, 'SBI', 'Wallet', 2000, note: 'Cash for the week');
  await fin.saveGiven(month, 'Ravi', 5000, 1500, 'Trip', 'SBI', status: 'Partial');
}

Future<AppDatabase> open(
  WidgetTester tester, {
  Future<void> Function(AppDatabase db)? before,
  Size size = const Size(412, 915),
  double textScale = 1,
}) async {
  final db = (await tester.runAsync(() async {
    final db = await signedInPhone();
    await before?.call(db);
    return db;
  }))!;
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: db),
        ChangeNotifierProvider.value(value: db.sync),
      ],
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const MoneyPage()),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

Future<void> openTab(WidgetTester tester, String name) async {
  final tab = find.widgetWithText(Tab, name);
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(TextField),
);

Future<void> chooseStatus(WidgetTester tester, String name, String status) async {
  final row = find.ancestor(of: find.text(name), matching: find.byType(MoneyRow));
  await tap(tester, find.descendant(of: row, matching: find.byType(StatusMenu)));
  await tester.tap(find.widgetWithText(PopupMenuItem<String>, status));
  await tester.pumpAndSettle();
}

void main() {
  test('amounts are read as people write them', () {
    for (final (text, amount) in [
      ('1,234.50', 1234.5),
      ('1234.5', 1234.5),
      ('1,00,000', 100000.0),
      ('₹ 50', 50.0),
      ('12,5', 12.5),
      ('1.234,50', 1234.5),
      ('1,234', 1234.0),
      ('0.999', 1.0),
      ('.5', .5),
      ('-20', -20.0),
      ('7.', 7.0),
    ]) {
      expect(parseAmount(text), amount, reason: text);
    }
    for (final text in ['', '-', '1.2.3', 'abc', '1e5', '.']) {
      expect(parseAmount(text), null, reason: text);
    }
  });

  group('expenses', () {
    late AppDatabase db;
    late FinanceController fin;
    Future<void> start(WidgetTester tester, {List<(String, double)> spends = const []}) async {
      db = await open(
        tester,
        before: (db) async {
          final fin = FinanceController(db);
          await fin.saveWallet('SBI', 10000);
          await fin.saveWallet('Wallet', 500);
          for (final (where, amount) in spends) {
            await fin.addSpend(today(), where, amount, 'SBI', category: 'Food');
          }
        },
      );
      fin = FinanceController(db);
    }

    testWidgets('adding one takes it off the account', (tester) async {
      await start(tester);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add expense'));
      await tester.pumpAndSettle();
      expect(find.text('Enter an amount above zero.'), findsOneWidget);

      await tester.enterText(field('Amount'), '1,234.50');
      await tap(tester, find.widgetWithText(ChoiceChip, 'Food'));
      await tester.enterText(field('Description'), 'Dinner');
      await tap(tester, find.widgetWithText(FilledButton, 'Add expense'));
      expect(fin.balanceOf('SBI'), 8765.5);
      expect(fin.spends().single, allOf(containsPair('where', 'Dinner'), containsPair('date', today())));
      expect(find.text('₹1,234.50'), findsWidgets, reason: 'the overview follows');
    });

    testWidgets('without a description it is named after its category', (tester) async {
      await start(tester);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(field('Amount'), '40');
      await tap(tester, find.widgetWithText(ChoiceChip, 'Travel'));
      await tap(tester, find.widgetWithText(FilledButton, 'Add expense'));
      expect(fin.spends().single['where'], 'Travel');
    });

    testWidgets('General needs a description, also when editing', (tester) async {
      await start(tester, spends: [('Lunch', 300)]);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(field('Amount'), '40');
      await tester.enterText(field('Description'), '  ');
      await tap(tester, find.widgetWithText(FilledButton, 'Add expense'));
      expect(find.text('Say what it was for'), findsOneWidget);
      expect(fin.spends(), hasLength(1));
      await tester.enterText(field('Description'), 'Key copy');
      await tap(tester, find.widgetWithText(FilledButton, 'Add expense'));
      expect(fin.spends().map((s) => s['where']), contains('Key copy'));

      await openTab(tester, 'Expenses');
      await tester.tap(find.text('Lunch'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Description'), '');
      await tap(tester, find.widgetWithText(ChoiceChip, 'General').last);
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      expect(find.text('Say what it was for'), findsOneWidget);
      expect(fin.spends().map((s) => s['where']), contains('Lunch'));
    });

    testWidgets('editing moves the difference, also to another account', (tester) async {
      await start(tester, spends: [('Lunch', 300)]);
      await openTab(tester, 'Expenses');
      await tester.tap(find.text('Lunch'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Amount'), '350');
      await tap(tester, find.byType(DropdownButtonFormField<String>));
      await tester.tap(find.text('Wallet').last);
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      expect((fin.balanceOf('SBI'), fin.balanceOf('Wallet')), (10000, 150));
      expect(find.text('Food · Wallet'), findsOneWidget);
    });

    testWidgets('swiping deletes, and Undo brings back the expense and the balance', (tester) async {
      await start(tester, spends: [('Lunch', 300), ('Tea', 20)]);
      await openTab(tester, 'Expenses');
      await tester.drag(find.text('Lunch'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(find.text('Lunch'), findsNothing);
      expect(fin.balanceOf('SBI'), 9980);
      expect(db.trash.all().single['label'], 'Lunch');

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Lunch'), findsOneWidget);
      expect(fin.balanceOf('SBI'), 9680);
      expect(db.trash.all(), isEmpty);
    });

    testWidgets('search and category narrow the list', (tester) async {
      await start(tester, spends: [('Lunch', 300), ('Tea', 20)]);
      fin.addSpend(today(), 'Bus', 15, 'Wallet', category: 'Travel');
      await openTab(tester, 'Expenses');
      expect(find.text('3 expenses, ₹335'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Food'));
      await tester.pumpAndSettle();
      expect(find.text('2 expenses, ₹320'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'sbi tea');
      await tester.pumpAndSettle();
      expect(find.text('1 expense, ₹20'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'nothing');
      await tester.pumpAndSettle();
      expect(find.text('Nothing matches.'), findsOneWidget);
    });

    testWidgets('going over a limit says so', (tester) async {
      await start(tester, spends: [('Lunch', 900)]);
      await openTab(tester, 'Budget');
      await tap(tester, find.text('Food'));
      await tester.enterText(field('At most per month'), '1,000');
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      expect(fin.categoryLimits(), {'Food': 1000});
      expect(find.text('₹900 of ₹1,000'), findsOneWidget);

      await openTab(tester, 'Overview');
      expect(find.text('Near limit'), findsOneWidget);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(field('Amount'), '250');
      await tap(tester, find.widgetWithText(ChoiceChip, 'Food'));
      await tap(tester, find.widgetWithText(FilledButton, 'Add expense'));
      expect(find.textContaining('Food is over its monthly limit: ₹1,150 of ₹1,000, ₹150 over.'), findsOneWidget);
    });
  });

  testWidgets('a paid bill becomes an expense; deleting that sets the bill back', (tester) async {
    final db = await open(tester, before: (db) => FinanceController(db).saveWallet('SBI', 10000));
    final fin = FinanceController(db);
    await openTab(tester, 'Bills & savings');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'Rent');
    await tester.enterText(field('Amount'), '4000');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.text('₹4,000 this month'), findsOneWidget);

    await chooseStatus(tester, 'Rent', 'Paid');
    expect(fin.balanceOf('SBI'), 6000);
    expect(fin.spends().single, allOf(containsPair('where', 'BILL: Rent'), containsPair('category', 'Fixed')));

    await openTab(tester, 'Expenses');
    await tester.drag(find.text('BILL: Rent'), const Offset(-400, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set to pending'));
    await tester.pumpAndSettle();
    expect(fin.balanceOf('SBI'), 10000);
    expect(fin.spends(), isEmpty);
    expect(fin.billStatusesIn(month).values.single['status'], 'Pending');
  });

  testWidgets('a paid EMI counts the loan down to paid off', (tester) async {
    final db = await open(
      tester,
      before: (db) async {
        final fin = FinanceController(db);
        await fin.saveWallet('SBI', 10000);
        await fin.saveLoan('Bike', 3000, 1, 3000, 'SBI');
      },
    );
    await openTab(tester, 'Loans & lending');
    expect(find.text('₹3,000 left · 1 month to go · SBI'), findsOneWidget);
    await chooseStatus(tester, 'Bike', 'Paid');
    expect(find.text('Paid off'), findsOneWidget);
    expect(FinanceController(db).balanceOf('SBI'), 7000);
    await chooseStatus(tester, 'Bike', 'Pending');
    expect(find.text('₹3,000 left · 1 month to go · SBI'), findsOneWidget);
    expect(FinanceController(db).balanceOf('SBI'), 10000);
  });

  testWidgets('accounts, transfers and money lent', (tester) async {
    final db = await open(tester, before: (db) => FinanceController(db).saveWallet('SBI', 10000));
    final fin = FinanceController(db);
    await openTab(tester, 'Accounts');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'SBI');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.text('You already have an account called SBI.'), findsOneWidget);
    await tester.enterText(field('Name'), 'Visa');
    await tap(tester, find.widgetWithText(ChoiceChip, 'Credit card'));
    expect(find.text('Current balance'), findsNothing);
    await tester.enterText(field('Amount used now'), '2,500');
    await tester.enterText(field('Credit limit'), '10,000');
    await tester.enterText(field('Due day'), '25');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect((fin.kindOf('Visa'), fin.balanceOf('Visa')), ('card', -2500));
    expect(db.wallets.get('Visa'), allOf(containsPair('credit_limit', 10000.0), containsPair('due_day', 25)));
    expect(find.text('Credit cards'), findsOneWidget);
    expect(find.text('₹2,500 owed'), findsOneWidget);
    expect(find.text('₹2,500 of ₹10,000 used'), findsOneWidget);
    expect(find.text('Available ₹7,500'), findsOneWidget);

    await tap(tester, find.text('Transfer'));
    await tester.enterText(field('Amount'), '20,000');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.textContaining('SBI has only ₹10,000'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Transfer').last);
    await tester.pumpAndSettle();
    expect((fin.balanceOf('SBI'), fin.balanceOf('Cash')), (-10000, 20000));
    await chooseStatus(tester, 'SBI to Cash', 'Pending');
    expect((fin.balanceOf('SBI'), fin.balanceOf('Cash')), (10000, 0));

    await openTab(tester, 'Loans & lending');
    await tap(tester, find.text('Add entry'));
    await tester.enterText(field('Person'), 'Ravi');
    await tester.enterText(field('Amount'), '800');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.text('₹800 still owed to you.'), findsOneWidget);
    await chooseStatus(tester, 'Ravi', 'Returned');
    expect(fin.given().single, allOf(containsPair('returned', 800), containsPair('settled_month', month)));
  });

  testWidgets('a credit card bill is paid from the bank, and an EMI can go on the card', (tester) async {
    final db = await open(
      tester,
      before: (db) async {
        final fin = FinanceController(db);
        await fin.saveWallet('SBI', 10000);
        await fin.saveWallet('HDFC', -4000, kind: 'card', creditLimit: 5000);
      },
    );
    final fin = FinanceController(db);
    await openTab(tester, 'Accounts');
    expect(find.text('₹4,000 of ₹5,000 used'), findsOneWidget);
    await tap(tester, find.text('Pay bill'));
    expect(find.text('Pay HDFC bill'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Pay'));
    expect((fin.balanceOf('SBI'), fin.balanceOf('HDFC')), (6000, 0));
    expect(find.textContaining('Card bill'), findsOneWidget);

    await tap(tester, find.text('Add EMI'));
    expect(find.text('Add EMI'), findsWidgets);
    await tester.enterText(field('Name'), 'Phone');
    await tester.enterText(field('Monthly payment'), '1,000');
    await tester.enterText(field('Amount remaining'), '6,000');
    await tester.enterText(field('Months left'), '6');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(fin.loans().single, containsPair('source', 'HDFC'));
    expect(find.text('EMI ₹6,000 blocked · 1 EMI'), findsOneWidget);
    expect(find.text('Available ₹0'), findsOneWidget);

    await openTab(tester, 'Loans & lending');
    expect(find.widgetWithText(Tag, 'Card'), findsOneWidget);

    await openTab(tester, 'Overview');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('Amount'), '250');
    await tap(tester, find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.text('HDFC').last);
    await tester.pumpAndSettle();
    expect(find.text('This goes over the HDFC card limit by ₹1,250.'), findsOneWidget);
  });

  testWidgets('a card purchase can be paid in EMIs, and the bill offers full or minimum', (tester) async {
    final db = await open(
      tester,
      before: (db) async {
        final fin = FinanceController(db);
        await fin.saveWallet('SBI', 10000);
        await fin.saveWallet('HDFC', -4000, kind: 'card', creditLimit: 100000, billDay: 5);
      },
    );
    final fin = FinanceController(db);
    await openTab(tester, 'Accounts');
    expect(find.text('Minimum due ₹200 (estimate)'), findsOneWidget);
    await tap(tester, find.text('Pay bill'));
    expect(find.widgetWithText(ChoiceChip, 'Full ₹4,000'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Minimum ₹200'));
    await tap(tester, find.widgetWithText(FilledButton, 'Pay'));
    expect((fin.balanceOf('SBI'), fin.balanceOf('HDFC')), (9800, -3800));

    await openTab(tester, 'Overview');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(field('Amount'), '24000');
    await tester.enterText(field('Description'), 'Phone');
    await tap(tester, find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.text('HDFC').last);
    await tester.pumpAndSettle();
    expect(find.text('How to pay'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Convert to EMI'));
    expect(find.text('₹2,000 × 12 months · total ₹24,000 (no interest)'), findsOneWidget);
    await tester.enterText(field('Interest rate (% a year)'), '13');
    await tester.pumpAndSettle();
    expect(find.text('₹2,143.61 × 12 months · total ₹25,723.32 (₹1,723.32 interest)'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Add expense'));
    expect(fin.loans().single, allOf(containsPair('card_emi', true), containsPair('monthly_pay', 2143.61)));
    expect(fin.balanceOf('HDFC'), -3800);

    await openTab(tester, 'Loans & lending');
    expect(find.textContaining('₹2,143.61 a month · 0 of 12 paid · 13% a year'), findsOneWidget);
  });

  testWidgets('subscriptions have their own list with yearly totals', (tester) async {
    final db = await open(tester, before: (db) => FinanceController(db).saveWallet('SBI', 10000));
    final fin = FinanceController(db);
    await openTab(tester, 'Bills & savings');
    await tap(tester, find.text('Add subscription'));
    await tester.enterText(field('Name'), 'Netflix');
    await tester.enterText(field('Amount'), '649');
    await tester.enterText(field('Renews on day'), '5');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(fin.bills().single, allOf(containsPair('subscription', true), containsPair('renew_day', 5)));
    expect(find.text('Subscriptions · ₹649 a month · ₹7,788 a year'), findsOneWidget);
    expect(find.textContaining('₹649 every month · Renews'), findsOneWidget);
    expect(find.textContaining('No bills yet'), findsOneWidget);

    await tester.tap(find.text('Netflix'));
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(ChoiceChip, 'Every year'));
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(fin.bills().single, allOf(containsPair('tenure', 'Cyclic'), containsPair('cycle', 365)));
    expect(find.text('Subscriptions · ₹54 a month · ₹649 a year'), findsOneWidget);
  });

  testWidgets('net worth and the monthly summary are on the overview', (tester) async {
    final db = await open(tester, before: fill);
    await tester.dragUntilVisible(
      find.text('Your trend starts this month and fills in month by month.'),
      find.byType(CustomScrollView).first,
      const Offset(0, -300),
    );
    expect(find.text('Your trend starts this month and fills in month by month.'), findsOneWidget);
    await tap(tester, find.text('Monthly summary'));
    expect(find.text('Summary for ${monthLabel(shiftMonth(month, -1))}'), findsOneWidget);
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    expect(find.text('Top categories'), findsOneWidget);
    expect(find.text('Netflix'), findsNothing);
    await tester.dragUntilVisible(find.text('Laptop'), find.byType(CustomScrollView).last, const Offset(0, -200));
    expect(find.text('Laptop'), findsOneWidget);
    expect(db.setting('finance_summary_seen'), null);
  });

  testWidgets('splitting a bill and saving towards a goal', (tester) async {
    final db = await open(tester, before: (db) => FinanceController(db).saveWallet('SBI', 10000));
    final fin = FinanceController(db);
    await openTab(tester, 'Expenses');
    await tap(tester, find.text('Split a bill'));
    await tester.enterText(field('What was it'), 'Dinner');
    await tester.enterText(field('Total amount'), '1,200');
    for (final name in ['Ravi', 'Asha']) {
      await tester.enterText(field('People'), name);
      await tap(tester, find.byTooltip('Add person'));
    }
    expect(find.text('Your share ₹400 · ₹400 each for the others'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Split'));
    expect(fin.balanceOf('SBI'), 8800);
    expect(fin.given(), hasLength(2));

    await openTab(tester, 'Loans & lending');
    expect(find.text('Split bills'), findsOneWidget);
    expect(find.text('₹0 of ₹800 back'), findsOneWidget);

    await openTab(tester, 'Bills & savings');
    await tap(tester, find.text('Add saving'));
    await tester.enterText(field('Name'), 'Bike');
    await tester.enterText(field('Monthly amount'), '5,000');
    await tester.enterText(field('Goal (optional)'), '80,000');
    await tester.enterText(field('Already saved'), '20,000');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.textContaining('₹20,000 of ₹80,000 · ₹4,616 a month to reach it by'), findsOneWidget);
  });

  testWidgets('an unchanged balance in the account form keeps what other devices spent', (tester) async {
    final db = await open(tester, before: (db) => FinanceController(db).saveWallet('SBI', 10000));
    await openTab(tester, 'Accounts');
    await tester.tap(find.text('SBI'));
    await tester.pumpAndSettle();
    db.wallets.save({...db.wallets.get('SBI')!, 'balance': 400.0});
    await tester.enterText(field('Name'), 'Salary account');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(FinanceController(db).balanceOf('Salary account'), 400);
    expect(db.wallets.get('SBI'), null);
  });

  testWidgets('the month switcher drives every tab', (tester) async {
    final db = await open(tester, before: fill);
    expect(db.isMonthInitialized(month), true);
    expect(find.byTooltip('This month'), findsNothing);
    await openTab(tester, 'Expenses');
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    expect(find.text(monthLabel(shiftMonth(month, 1))), findsOneWidget);
    expect(find.textContaining('No expenses in'), findsOneWidget);
    expect(db.isMonthInitialized(shiftMonth(month, 1)), true);
    await tester.tap(find.byTooltip('This month'));
    await tester.pumpAndSettle();
    expect(find.text('12 expenses', findRichText: true), findsNothing);
    expect(find.textContaining('13 expenses'), findsOneWidget);
  });

  for (final (size, scale) in const [(Size(320, 640), 2.0), (Size(1100, 800), 1.0), (Size(412, 915), 1.0)]) {
    for (final filled in [true, false]) {
      testWidgets('everything fits $size at $scale, ${filled ? 'with data' : 'empty'}', (tester) async {
        await open(tester, before: filled ? fill : null, size: size, textScale: scale);
        for (final tab in tabs) {
          await openTab(tester, tab);
          final list = find.byType(Scrollable).last;
          for (var i = 0; i < 12; i++) {
            await tester.drag(list, const Offset(0, -500), warnIfMissed: false);
            await tester.pump();
          }
          await tester.pumpAndSettle();
          if (find.byType(FloatingActionButton).evaluate().isNotEmpty) {
            await tester.tap(find.byType(FloatingActionButton));
            await tester.pumpAndSettle();
            await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -2000), warnIfMissed: false);
            await tester.pumpAndSettle();
            Navigator.of(tester.element(find.byType(FilledButton).last)).pop();
            await tester.pumpAndSettle();
          }
        }
      });
    }
  }
}
