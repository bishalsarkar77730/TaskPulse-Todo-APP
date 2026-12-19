import 'package:flutter/material.dart';

import '../../controllers/finance.dart';
import '../../controllers/money_insights.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'form.dart';
import 'money_ui.dart';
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
    final c = context.colors, remaining = plan['remaining'] as double;
    final parts = <SplitPart>[
      (label: 'Fixed bills due', amount: plan['fixed'] as double, color: c.chart[0]),
      (label: 'Savings and SIPs', amount: plan['savings'] as double, color: c.chart[2]),
      (label: 'EMIs', amount: plan['emis'] as double, color: c.chart[1]),
      if (plan['extras'] > 0) (label: 'Extras spent', amount: plan['extras'] as double, color: c.chart[3]),
    ];
    return PageBody(
      key: const PageStorageKey('budget'),
      children: [
        MoneyHero(
          label: salary > 0 ? 'Monthly salary' : 'Set your monthly salary',
          amount: salary > 0 ? money(salary) : money(0),
          amountColor: salary > 0 ? null : c.faint,
          caption: salary > 0
              ? 'Arrives on day ${fin.salaryDate}'
              : 'For your budget, the 50/30/20 split and this month\'s plan',
          trailing: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Icon(Icons.edit_outlined, size: 18, color: c.text2),
          ),
          onTap: () => showSalaryForm(context, fin),
        ),
        SectionTitle('Plan for ${monthLabel(month)}'),
        PlainCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SplitBar(parts, capacity: salary > 0 ? salary : null),
              const SizedBox(height: 8),
              for (final part in parts) LegendRow(color: part.color, label: part.label, amount: money(part.amount)),
              const SizedBox(height: 6),
              const Divider(),
              const SizedBox(height: 4),
              LegendRow(color: null, label: 'Planned in total', amount: money(plan['core']), strong: true),
              if (salary > 0) Padding(padding: const EdgeInsets.only(top: 6), child: _LeftRow(remaining)),
            ],
          ),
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
          ],
        ),
        const SizedBox(height: 12),
        RowGroup(
          children: [
            for (final category in allCategories)
              if (category != savingCategory) _limit(context, category, spent[category] ?? 0, limits[category]),
          ],
        ),
      ],
    );
  }

  Widget _limit(BuildContext context, String category, double spent, Json? limit) {
    final color = limitColor(context, limit?['state']), state = limit?['state'];
    return MoneyRow(
      leading: RowGlyph(categoryIcon(category)),
      title: category,
      tag: state == 'over' || state == 'warning'
          ? Icon(
              state == 'over' ? Icons.error_outline : Icons.warning_amber_rounded,
              size: 16,
              color: color,
              semanticLabel: state == 'over' ? 'Over its limit' : 'Close to its limit',
            )
          : null,
      details: limit == null
          ? (spent > 0 ? '${money(spent)} spent' : '')
          : '${money(spent)} of ${money(limit['limit'])}',
      amount: limit == null ? 'No limit' : limitLeft(limit),
      amountColor: limit == null ? null : color,
      quietAmount: limit == null,
      below: limit == null ? null : UsageBar(limit['ratio'], color: color),
      onTap: () => showLimitForm(context, fin, category, limit?['limit']),
    );
  }
}

class _LeftRow extends StatelessWidget {
  const _LeftRow(this.remaining);
  final double remaining;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, color = remaining < 0 ? c.negative : c.positive;
    final label = Text('Left after the plan', style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600));
    final value = Text(
      money(remaining),
      style: context.text.titleMedium?.copyWith(color: color, fontFeatures: tabular),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 18,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Icon(remaining < 0 ? Icons.south_east : Icons.north_east, size: 14, color: color),
          ),
        ),
        if (largeText(context))
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [label, value]),
          )
        else ...[
          Expanded(child: label),
          const SizedBox(width: 12),
          value,
        ],
      ],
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
