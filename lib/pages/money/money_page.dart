import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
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
  const MoneyPage({super.key, this.tab = 0});
  final int tab;
  static const expenses = 1, plans = 3, loans = 4;

  @override
  State<MoneyPage> createState() => _MoneyPageState();
}

class _MoneyPageState extends State<MoneyPage> with SingleTickerProviderStateMixin {
  static const _tabs = ['Overview', 'Expenses', 'Accounts', 'Bills & savings', 'Loans & lending', 'Budget'];

  late final _fin = FinanceController(context.read<AppDatabase>(), onLimitExceeded: _overLimit);
  late final _controller = TabController(length: _tabs.length, vsync: this, initialIndex: widget.tab)
    ..addListener(_tabChanged);
  late String _month = _fin.currentMonth;
  late int _tab = widget.tab;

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
    '${money(-entry['remaining'])} over.',
  );

  void _showMonth(String month) => setState(() => _month = month);

  void _ensureMonth(AppDatabase db, SyncService sync) {
    if (sync.hasDatabase && sync.state != SyncState.synced || db.isMonthInitialized(_month)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && db.userId != null) _fin.ensureMonth(_month);
    });
  }

  @override
  Widget build(BuildContext context) {
    _ensureMonth(context.watch<AppDatabase>(), context.watch<SyncService>());
    final current = _fin.currentMonth, c = context.colors;
    final label = monthLabel(_month), space = label.lastIndexOf(' ');
    return Scaffold(
      appBar: GlassAppBar(
        title: Semantics(
          label: 'Money, $label',
          excludeSemantics: true,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: label.substring(0, space + 1)),
                  TextSpan(
                    text: label.substring(space + 1),
                    style: TextStyle(color: c.faint, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          const RefreshButton(),
          if (_month != current)
            IconButton(
              tooltip: 'This month',
              icon: const Icon(Icons.today_outlined),
              onPressed: () => _showMonth(current),
            ),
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
          tabAlignment: TabAlignment.start,
          padding: const EdgeInsets.fromLTRB(Space.page - 6, 0, Space.page - 6, 6),
          labelPadding: const EdgeInsets.symmetric(horizontal: 14),
          dividerHeight: 0,
          indicatorSize: TabBarIndicatorSize.tab,
          indicatorPadding: const EdgeInsets.symmetric(vertical: 7),
          indicator: ShapeDecoration(
            color: c.accentSoft,
            shape: StadiumBorder(side: BorderSide(color: c.accent.withValues(alpha: .32))),
          ),
          splashBorderRadius: BorderRadius.circular(Radii.pill),
          labelColor: c.accentText,
          unselectedLabelColor: c.text2,
          labelStyle: context.text.labelLarge?.copyWith(fontSize: 14),
          unselectedLabelStyle: context.text.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
          tabs: [for (final tab in _tabs) Tab(text: tab, height: 48)],
        ),
      ),
      body: TabBarView(
        controller: _controller,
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
    heroTag: 'money',
    onPressed: onPressed,
    icon: const Icon(Icons.add),
    label: Text(label),
  );
}
