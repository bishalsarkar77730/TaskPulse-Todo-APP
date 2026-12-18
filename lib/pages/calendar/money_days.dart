import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../controllers/money_insights.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';
import '../money/common.dart';
import '../money/money_page.dart';
import 'month_grid.dart';

Map<String, List<MoneyEvent>> moneyEventsFor(AppDatabase db, DateTime month) {
  if (!FinanceController(db).calendarShowsMoney) return const {};
  return db.cached((
    'money days',
    month,
  ), () => FinanceController(db).moneyEvents(MonthGrid.firstDay(month), MonthGrid.lastDay(month)));
}

class ShowMoneyButton extends StatelessWidget {
  const ShowMoneyButton({super.key});

  @override
  Widget build(BuildContext context) {
    final fin = FinanceController(context.watch<AppDatabase>()), on = fin.calendarShowsMoney;
    return IconButton(
      tooltip: on ? 'Hide money' : 'Show money',
      isSelected: on,
      icon: const Icon(Icons.payments_outlined),
      selectedIcon: const Icon(Icons.payments),
      onPressed: () => fin.setCalendarShowsMoney(!on),
    );
  }
}

class MoneyDayList extends StatelessWidget {
  const MoneyDayList(this.day, {super.key, this.padding = EdgeInsets.zero});
  final DateTime day;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>();
    final events = moneyEventsFor(db, DateTime(day.year, day.month))[dateKey(day)] ?? const [];
    if (events.isEmpty) return const SizedBox();
    final c = context.colors;
    return Padding(
      padding: padding.copyWith(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('Money', style: context.text.titleSmall?.copyWith(color: c.muted)),
          ),
          RowGroup(
            children: [
              for (final e in events)
                MoneyRow(
                  leading: Icon(Icons.payments_outlined, size: 20, color: c.muted),
                  title: e.title,
                  details: e.details,
                  amount: e.amount == null ? null : money(e.amount),
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MoneyPage(tab: e.tab))),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
