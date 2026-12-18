import 'package:flutter/material.dart';

import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../controllers/money_insights.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'budget_tab.dart';
import 'charts.dart';
import 'common.dart';
import 'summary_page.dart';

class OverviewTab extends StatelessWidget {
  const OverviewTab(this.fin, this.month, {super.key});
  final FinanceController fin;
  final String month;

  static const _rules = [
    ('needs', 'Needs', 'Rent, bills, EMIs, food, health, education'),
    ('wants', 'Wants', 'Shopping, travel, entertainment, extras'),
    ('savings', 'Savings', 'SIPs, deposits and other savings'),
  ];

  @override
  Widget build(BuildContext context) {
    final o = fin.db.cached(('overview', month), () => fin.overview(month)), c = context.colors;
    final salary = o['salary'] as double, spent = o['spent'] as double, used = o['budget_used'] as double;
    final extras = o['extras_count'] as int;
    final categories = {...o['categories'] as Map<String, double>}..remove(savingCategory);
    final limits = [...(o['limits'] as List<Json>).where((l) => l['state'] != 'ok')];
    final accounts = (o['accounts'] as Map<String, double>).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final names = {for (final name in fin.walletNames()) name.toUpperCase(): name, 'N/A': 'No account', '': 'Unknown'};
    final worth = fin.db.cached('net worth', fin.netWorthTrend);
    final insights = month == fin.currentMonth ? fin.db.cached('insights', fin.spendingInsights) : const <String>[];

    return PageBody(
      key: const PageStorageKey('overview'),
      children: [
        const SizedBox(height: 8),
        TileGrid(
          children: [
            StatTile(
              label: 'Spent',
              value: money(spent),
              hint: o['saved'] > 0 ? '${money(o['saved'])} saved besides' : null,
            ),
            StatTile(
              label: 'Budget left',
              value: salary > 0 ? money(salary - spent) : '–',
              hint: salary > 0 ? '${used.round()}% of ${money(salary)} used' : 'Set your salary under Budget',
              color: used > 100
                  ? c.negative
                  : used > 85
                  ? c.warning
                  : null,
            ),
            StatTile(label: 'Liquid cash', value: money(o['liquid']), hint: 'Bank and cash accounts'),
            StatTile(
              label: 'Extras',
              value: money(o['extras']),
              hint: extras == 0 ? 'Nothing unplanned' : '$extras unplanned',
            ),
          ],
        ),
        if (insights.isNotEmpty) ...[
          const SectionTitle('Insights'),
          RowGroup(
            children: [
              for (final insight in insights)
                MoneyRow(
                  leading: Icon(Icons.lightbulb_outline, size: 20, color: c.muted),
                  title: insight,
                ),
            ],
          ),
        ],
        if (limits.isNotEmpty) ...[
          const SectionTitle('Near or over a limit'),
          RowGroup(children: [for (final limit in limits) _limit(context, limit)]),
        ],
        if (o['total_usage'] == 0)
          EmptyState(
            icon: Icons.insights_outlined,
            title: 'Nothing recorded in ${monthLabel(month)}',
            message: 'Add an expense to see where your money goes.',
          )
        else ...[
          if (categories.isNotEmpty) ...[
            const SectionTitle('By category'),
            CategoryChart(categories),
            const SectionTitle('By day'),
            DailyChart(
              month: month,
              daily: o['daily'] as Map<int, double>,
              days: o['days_in_month'] as int,
              today: o['is_current'] == true ? o['today'] as int : null,
            ),
          ],
          if (salary > 0) ...[
            const SectionTitle('50/30/20 split of your salary'),
            RowGroup(
              children: [for (final (key, name, what) in _rules) _rule(context, name, what, o['rule'][key] as Json)],
            ),
          ],
          if (accounts.length > 1) ...[
            const SectionTitle('By account'),
            RowGroup(
              children: [
                for (final e in accounts)
                  MoneyRow(
                    title: names[e.key] ?? e.key,
                    amount: money(e.value),
                    below: UsageBar(e.value / accounts.first.value),
                  ),
              ],
            ),
          ],
          const SectionTitle('In numbers'),
          RowGroup(
            children: [
              MoneyRow(title: 'Largest expense', amount: money(o['max_spend'])),
              MoneyRow(
                title: 'Daily average',
                details: 'Without bills and EMIs',
                amount: money(_whole(o['daily_avg'])),
              ),
              if (o['is_current'] == true)
                MoneyRow(
                  title: 'Expected for the month',
                  details: 'If it goes on like this',
                  amount: money(_whole(o['projected'])),
                  amountColor: salary > 0 && o['projected'] > salary ? c.negative : null,
                ),
              if (salary > 0) MoneyRow(title: 'Saved', amount: '${(o['savings_ratio'] as double).toStringAsFixed(1)}%'),
            ],
          ),
        ],
        MoneySection(
          'Net worth',
          action: TextButton.icon(
            onPressed: () => openMonthSummary(context, fin),
            icon: const Icon(Icons.summarize_outlined, size: 18),
            label: const Text('Monthly summary'),
          ),
        ),
        _netWorth(context, worth),
      ],
    );
  }

  Widget _netWorth(BuildContext context, ({double value, double? change, List<(String, double)> months}) worth) {
    final c = context.colors, change = worth.change;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                money(worth.value),
                style: context.text.titleLarge?.copyWith(color: worth.value < 0 ? c.negative : null),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              change == null
                  ? 'Accounts, minus loans left, plus money lent out'
                  : '${change >= 0 ? '+' : ''}${money(change)} since last month',
              style: context.text.bodySmall?.copyWith(
                color: change == null || change == 0 ? c.muted : (change > 0 ? c.positive : c.negative),
              ),
            ),
            const SizedBox(height: 14),
            if (worth.months.length < 2)
              Text(
                'Your trend starts this month and fills in month by month.',
                style: context.text.bodySmall?.copyWith(color: c.faint),
              )
            else
              NetWorthChart(worth.months),
          ],
        ),
      ),
    );
  }

  static double _whole(double amount) => amount.roundToDouble();

  Widget _limit(BuildContext context, Json limit) {
    final over = limit['state'] == 'over', color = limitColor(context, limit['state']);
    return MoneyRow(
      title: limit['category'],
      tag: Tag(over ? 'Over' : 'Near limit', tone: over ? Tone.negative : Tone.warning),
      details: '${money(limit['spent'])} of ${money(limit['limit'])}',
      amount: limitLeft(limit),
      amountColor: color,
      below: UsageBar(limit['ratio'], color: color),
    );
  }

  Widget _rule(BuildContext context, String name, String what, Json rule) {
    final over = rule['over'] == true, good = name == 'Savings';
    final left = (rule['target'] as double) - (rule['actual'] as double);
    return MoneyRow(
      title: '$name, ${rule['pct']}%',
      details: '$what\n${money(rule['actual'])} of ${money(rule['target'])}',
      amount: over ? '${money(-left)} ${good ? 'more' : 'over'}' : '${money(left)} ${good ? 'to go' : 'left'}',
      amountColor: over ? (good ? context.colors.positive : context.colors.negative) : null,
      below: UsageBar(rule['ratio'], color: good ? context.colors.positive : (over ? context.colors.negative : null)),
    );
  }
}
