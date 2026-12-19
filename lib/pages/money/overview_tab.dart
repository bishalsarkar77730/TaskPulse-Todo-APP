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
import 'money_ui.dart';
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

    final tone = salary <= 0
        ? Tone.neutral
        : used > 100
        ? Tone.negative
        : used > 85
        ? Tone.warning
        : Tone.neutral;
    final toneColor = switch (tone) {
      Tone.negative => c.negative,
      Tone.warning => c.warning,
      _ => null,
    };

    return PageBody(
      key: const PageStorageKey('overview'),
      children: [
        MoneyHero(
          label: 'Spent in ${monthLabel(month).split(' ').first}',
          amount: money(spent),
          badge: salary > 0
              ? Tag(
                  '${used.round()}% of budget',
                  tone: tone,
                  icon: switch (tone) {
                    Tone.negative => Icons.error_outline,
                    Tone.warning => Icons.warning_amber_rounded,
                    _ => null,
                  },
                )
              : null,
          caption: salary <= 0
              ? 'Set your salary under Budget'
              : spent > salary
              ? '${money(spent - salary)} over the ${money(salary)} budget'
              : '${money(salary - spent)} left of ${money(salary)}',
          captionColor: tone == Tone.negative ? c.negative : null,
          progress: salary > 0 ? used / 100 : null,
          progressColor: toneColor ?? c.text2,
          footer: o['saved'] > 0
              ? Text(
                  '${money(o['saved'])} saved besides',
                  style: context.text.bodySmall?.copyWith(color: c.faint, fontSize: 13),
                )
              : null,
        ),
        FigureStrip([
          (label: 'Liquid cash', value: money(o['liquid']), hint: 'Bank and cash', color: null),
          (
            label: 'Extras',
            value: money(o['extras']),
            hint: extras == 0 ? 'Nothing unplanned' : '$extras unplanned',
            color: null,
          ),
          if (salary > 0)
            (label: 'Budget left', value: money(salary - spent), hint: '${used.round()}% used', color: toneColor),
        ]),
        if (insights.isNotEmpty) ...[
          const SectionTitle('Insights'),
          RowGroup(
            children: [
              for (final insight in insights)
                MoneyRow(leading: const RowGlyph(Icons.lightbulb_outline), title: insight),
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
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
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
    final tone = change == null || change == 0 ? Tone.neutral : (change > 0 ? Tone.positive : Tone.negative);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                money(worth.value),
                style: heroNumber(context, size: 28, color: worth.value < 0 ? c.negative : null),
              ),
            ),
            const SizedBox(height: 8),
            if (change == null)
              Text(
                'Accounts, minus loans left, plus money lent out',
                style: context.text.bodySmall?.copyWith(color: c.text2, fontSize: 13),
              )
            else
              Tag(
                '${change >= 0 ? '+' : ''}${money(change)} since last month',
                tone: tone,
                icon: switch (tone) {
                  Tone.positive => Icons.north_east,
                  Tone.negative => Icons.south_east,
                  _ => Icons.east,
                },
              ),
            const SizedBox(height: 16),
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
      leading: RowGlyph(categoryIcon('${limit['category']}')),
      title: limit['category'],
      tag: Tag(
        over ? 'Over' : 'Near limit',
        tone: over ? Tone.negative : Tone.warning,
        icon: over ? Icons.error_outline : Icons.warning_amber_rounded,
      ),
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
