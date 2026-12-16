/// Money, one month at a time. The month in the app bar drives every tab.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../models/sync.dart';
import '../../widgets/refresh.dart';
import '../../widgets/widgets.dart';
import 'accounts_tab.dart';
import 'budget_tab.dart';
import 'common.dart';
import 'expense_sheet.dart';
import 'expenses_tab.dart';
import 'loans_tab.dart';
import 'overview_tab.dart';
import 'plans_tab.dart';

class MoneyPage extends StatefulWidget {
  const MoneyPage({super.key});

  @override
  State<MoneyPage> createState() => _MoneyPageState();
}

class _MoneyPageState extends State<MoneyPage> with SingleTickerProviderStateMixin {
  static const _tabs = ['Overview', 'Expenses', 'Accounts', 'Bills & savings', 'Loans & lending', 'Budget'];

  late final _fin = FinanceController(context.read<AppDatabase>(), onLimitExceeded: _overLimit);
  late final _controller = TabController(length: _tabs.length, vsync: this)..addListener(_tabChanged);
  late String _month = _fin.currentMonth;
  int _tab = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _tabChanged() {
    if (_controller.index != _tab) setState(() => _tab = _controller.index);
  }

  void _overLimit(Json entry) => notify(
      context,
      '${entry['category']} is over its monthly limit: ${money(entry['spent'])} of ${money(entry['limit'])}, '
      '${money(-entry['remaining'])} over.');

  void _showMonth(String month) => setState(() => _month = month);

  /// Sets up the month's statuses. While the user's database can't be reached
  /// this waits: another device may already have paid this month's bills, and
  /// newer "pending" rows from here would hide that. Without a row, an item
  /// counts as pending anyway.
  void _ensureMonth(AppDatabase db, SyncService sync) {
    if (sync.hasDatabase && sync.state != SyncState.synced || db.isMonthInitialized(_month)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && db.userId != null) _fin.ensureMonth(_month);
    });
  }

  @override
  Widget build(BuildContext context) {
    _ensureMonth(context.watch<AppDatabase>(), context.watch<SyncService>());
    final current = _fin.currentMonth;
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          label: 'Money, ${monthLabel(_month)}',
          excludeSemantics: true,
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(monthLabel(_month))),
        ),
        actions: [
          const RefreshButton(),
          if (_month != current)
            IconButton(
                tooltip: 'This month', icon: const Icon(Icons.today_outlined), onPressed: () => _showMonth(current)),
          IconButton(
            tooltip: 'Previous month',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _showMonth(shiftMonth(_month, -1)),
          ),
          IconButton(
            tooltip: 'Next month',
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _showMonth(shiftMonth(_month, 1)),
          ),
        ],
        bottom: TabBar(
          controller: _controller,
          isScrollable: true,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          labelPadding: const EdgeInsets.only(right: 24),
          tabs: [for (final tab in _tabs) Tab(text: tab)],
        ),
      ),
      body: TabBarView(
        controller: _controller,
        // Sideways swipes delete expenses; they shouldn't also change the tab.
        physics: const NeverScrollableScrollPhysics(),
        children: [
          OverviewTab(_fin, _month),
          ExpensesTab(_fin, _month),
          AccountsTab(_fin, _month),
          PlansTab(_fin, _month),
          LoansTab(_fin, _month),
          BudgetTab(_fin, _month),
        ],
      ),
      floatingActionButton: switch (_tab) {
        0 || 1 => _add('Add expense', () => showExpenseSheet(context, _fin, month: _month)),
        2 => _add('Add account', () => showAccountForm(context, _fin)),
        3 => _add('Add bill', () => showBillForm(context, _fin, _month)),
        4 => _add('Add loan', () => showLoanForm(context, _fin)),
        _ => null,
      },
    );
  }

  Widget _add(String label, VoidCallback onPressed) => FloatingActionButton.extended(
      heroTag: 'money', onPressed: onPressed, icon: const Icon(Icons.add), label: Text(label));
}
