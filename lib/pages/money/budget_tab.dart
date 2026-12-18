import 'package:flutter/material.dart';

import '../../controllers/finance.dart';
import '../../controllers/money_insights.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'form.dart';
import 'note_spending_page.dart';
import 'sms_debits.dart';

class BudgetTab extends StatelessWidget {
  const BudgetTab(this.fin, this.month, {super.key});
  final FinanceController fin;
  final String month;

  @override
  Widget build(BuildContext context) {
    final plan = fin.plan(month), salary = plan['salary'] as double;
    final overview = fin.overview(month), spent = overview['categories'] as Map<String, double>;
    final limits = {for (final entry in overview['limits'] as List<Json>) entry['category']: entry};
    return PageBody(
      key: const PageStorageKey('budget'),
      children: [
        const SectionTitle('Salary'),
        RowGroup(
          children: [
            MoneyRow(
              title: salary > 0 ? 'Monthly salary' : 'Set your monthly salary',
              details: salary > 0
                  ? 'Arrives on day ${fin.salaryDate}'
                  : 'For your budget, the 50/30/20 split and this month\'s plan',
              amount: salary > 0 ? money(salary) : null,
              onTap: () => showSalaryForm(context, fin),
            ),
          ],
        ),
        if (NoteSpendingRow.isShown(context) || ReadSmsRow.isShown(context)) ...[
          const SectionTitle('Payments'),
          RowGroup(
            children: [
              if (NoteSpendingRow.isShown(context)) const NoteSpendingRow(),
              if (ReadSmsRow.isShown(context)) const ReadSmsRow(),
            ],
          ),
        ],
        SectionTitle('Plan for ${monthLabel(month)}'),
        RowGroup(
          children: [
            MoneyRow(title: 'Fixed bills due', amount: money(plan['fixed'])),
            MoneyRow(title: 'Savings and SIPs', amount: money(plan['savings'])),
            MoneyRow(title: 'EMIs', amount: money(plan['emis'])),
            MoneyRow(title: 'Planned in total', amount: money(plan['core'])),
            if (salary > 0)
              MoneyRow(
                title: 'Left after the plan',
                amount: money(plan['remaining']),
                amountColor: plan['remaining'] < 0 ? context.colors.negative : context.colors.positive,
              ),
            if (plan['extras'] > 0) MoneyRow(title: 'Extras spent', amount: money(plan['extras'])),
          ],
        ),
        const SectionTitle('Category limits'),
        RowGroup(
          children: [
            SwitchListTile(
              title: const Text('Tell me when a category goes over'),
              value: fin.budgetAlerts,
              onChanged: fin.setBudgetAlerts,
            ),
            SwitchListTile(
              title: const Text('Money reminders'),
              subtitle: const Text('Card bills due and subscriptions renewing.'),
              value: fin.moneyReminders,
              onChanged: fin.setMoneyReminders,
            ),
            for (final category in allCategories)
              if (category != savingCategory) _limit(context, category, spent[category] ?? 0, limits[category]),
          ],
        ),
      ],
    );
  }

  Widget _limit(BuildContext context, String category, double spent, Json? limit) {
    final color = limitColor(context, limit?['state']);
    return MoneyRow(
      title: category,
      details: limit == null
          ? (spent > 0 ? '${money(spent)} spent' : '')
          : '${money(spent)} of ${money(limit['limit'])}',
      amount: limit == null ? 'No limit' : limitLeft(limit),
      amountColor: limit == null ? context.colors.faint : color,
      below: limit == null ? null : UsageBar(limit['ratio'], color: color),
      onTap: () => showLimitForm(context, fin, category, limit?['limit']),
    );
  }
}

Color? limitColor(BuildContext context, Object? state) => switch (state) {
  'over' => context.colors.negative,
  'warning' => context.colors.warning,
  _ => null,
};

String limitLeft(Json limit) =>
    limit['remaining'] < 0 ? '${money(-limit['remaining'])} over' : '${money(limit['remaining'])} left';

void showSalaryForm(BuildContext context, FinanceController fin) => showMoneyForm(
  context,
  title: 'Salary',
  items: [
    AmountItem('salary', 'Monthly salary', fin.salary),
    NumberItem(
      'day',
      'Arrives on day',
      fin.salaryDate,
      least: 1,
      most: 28,
      help: 'Before this day, the previous month counts as the active one when a new month\'s bills are set up.',
    ),
  ],
  onSave: (v) => fin.setBudget(salary: v['salary'], salaryDate: v['day']),
);

void showLimitForm(BuildContext context, FinanceController fin, String category, double? limit) => showMoneyForm(
  context,
  title: '$category limit',
  items: [AmountItem('limit', 'At most per month', limit, help: 'Leave it empty for no limit.')],
  onSave: (v) => fin.setCategoryLimits({category: v['limit']}),
  deleteLabel: 'Remove limit',
  onDelete: limit == null ? null : () => fin.setCategoryLimits({category: null}),
);
