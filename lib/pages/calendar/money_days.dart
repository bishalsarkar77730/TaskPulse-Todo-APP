import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../controllers/money_insights.dart';
import '../../core/format.dart';
import '../../models/database.dart';
import '../money/money_page.dart';
import 'event_chip.dart';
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
    return EventChips(
      label: 'Money',
      padding: padding,
      children: [
        for (final e in events)
          EventChip(
            icon: Icons.payments_outlined,
            label: e.title,
            detail: e.details.isEmpty ? null : e.details,
            trailing: e.amount == null ? null : money(e.amount),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MoneyPage(tab: e.tab))),
          ),
      ],
    );
  }
}
