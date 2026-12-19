import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/finance.dart';
import '../../controllers/money_insights.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../services/money_watch.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'money_ui.dart';

void openMonthSummary(BuildContext context, FinanceController fin, {String? month}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => MonthSummaryPage(fin, month ?? shiftMonth(fin.currentMonth, -1)),
  ),
);

void openMonthSummaryWhenDue(BuildContext context) {
  final db = context.read<AppDatabase>();
  var done = false;
  late final VoidCallback check;
  check = () {
    if (done) return;
    if (!context.mounted || db.userId == null) {
      done = true;
      db.sync.removeListener(check);
      return;
    }
    if (!financeSettled(db)) return;
    done = true;
    db.sync.removeListener(check);
    final fin = FinanceController(db), month = fin.summaryDue();
    if (month == null) return;
    fin.markSummarySeen(month);
    openMonthSummary(context, fin, month: month);
  };
  db.sync.addListener(check);
  check();
}

class MonthSummaryPage extends StatefulWidget {
  const MonthSummaryPage(this.fin, this.month, {super.key});
  final FinanceController fin;
  final String month;

  @override
  State<MonthSummaryPage> createState() => _MonthSummaryPageState();
}

class _MonthSummaryPageState extends State<MonthSummaryPage> {
  late String _month = widget.month;
  FinanceController get fin => widget.fin;

  @override
  Widget build(BuildContext context) {
    context.watch<AppDatabase>();
    final s = fin.monthSummary(_month), c = context.colors;
    final spent = s['spent'] as double, budget = s['budget'] as double?;
    final top = s['top'] as List<Json>, paidBills = s['paid'] as List<Json>;
    final cards = s['cards'] as List<Json>, emis = s['emis'] as List<Json>;
    final worth = s['net_worth'] as double?, change = s['net_worth_change'] as double?;
    return Scaffold(
      body: PageBody(
        bar: GlassAppBar(
          large: false,
          title: FittedBox(fit: BoxFit.scaleDown, child: Text('Summary for ${monthLabel(_month)}')),
          actions: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(() => _month = shiftMonth(_month, -1)),
            ),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right),
              onPressed: _month.compareTo(fin.currentMonth) >= 0
                  ? null
                  : () => setState(() => _month = shiftMonth(_month, 1)),
            ),
          ],
        ),
        children: [
          MoneyHero(
            label: 'Spent in ${monthLabel(_month)}',
            amount: money(spent),
            caption: budget == null
                ? null
                : spent > budget
                ? '${money(spent - budget)} over the ${money(budget)} budget'
                : '${money(budget - spent)} left of ${money(budget)}',
            captionColor: budget != null && spent > budget ? c.negative : null,
            badge: budget == null || budget <= 0
                ? null
                : Tag(
                    '${(spent / budget * 100).round()}% of budget',
                    tone: spent > budget
                        ? Tone.negative
                        : spent > budget * .85
                        ? Tone.warning
                        : Tone.neutral,
                    icon: spent > budget
                        ? Icons.error_outline
                        : spent > budget * .85
                        ? Icons.warning_amber_rounded
                        : null,
                  ),
            progress: budget == null || budget <= 0 ? null : spent / budget,
            progressColor: budget == null
                ? c.text2
                : spent > budget
                ? c.negative
                : spent > budget * .85
                ? c.warning
                : c.text2,
          ),
          if (worth != null)
            FigureStrip([
              (
                label: _month == fin.currentMonth ? 'Net worth' : 'Net worth at month end',
                value: money(worth),
                hint: change == null ? null : '${change >= 0 ? '+' : ''}${money(change)} on the month before',
                color: change == null || change == 0 ? null : (change > 0 ? c.positive : c.negative),
              ),
            ]),
          const SectionTitle('Top categories'),
          if (top.isEmpty)
            _empty(context, 'Nothing spent in ${monthLabel(_month)}.')
          else
            RowGroup(
              children: [
                for (final t in top)
                  MoneyRow(
                    leading: RowGlyph(categoryIcon('${t['category']}')),
                    title: '${t['category']}',
                    details: '${((t['share'] as double) * 100).round()}% of spending',
                    amount: money(t['amount']),
                    below: UsageBar(t['share'] as double),
                  ),
              ],
            ),
          const SectionTitle('Bills and subscriptions paid'),
          if (paidBills.isEmpty)
            _empty(context, 'None marked paid.')
          else
            RowGroup(
              children: [
                for (final b in paidBills)
                  MoneyRow(
                    title: '${b['name']}',
                    leading: RowGlyph(b['subscription'] == true ? Icons.autorenew : Icons.receipt_long_outlined),
                    tag: b['subscription'] == true ? const Tag('Subscription') : null,
                    amount: money(b['amount']),
                  ),
              ],
            ),
          if (cards.isNotEmpty) ...[
            const SectionTitle('Credit cards'),
            RowGroup(
              children: [
                for (final card in cards)
                  MoneyRow(
                    leading: const RowGlyph(Icons.credit_card),
                    title: '${card['name']}',
                    details: card['available'] == null ? 'No limit set' : 'Available ${money(card['available'])}',
                    amount: '${money(card['owed'])} owed',
                  ),
              ],
            ),
          ],
          if (emis.isNotEmpty) ...[
            const SectionTitle('EMIs'),
            RowGroup(
              children: [
                for (final emi in emis)
                  MoneyRow(
                    leading: const RowGlyph(Icons.event_repeat_outlined),
                    title: '${emi['name']}',
                    details: [
                      '${emi['months_left']} ${emi['months_left'] == 1 ? 'month' : 'months'} left',
                      '${money(emi['amount_left'])} remaining',
                    ].join(' · '),
                    amount: '${money(emi['monthly'])} a month',
                  ),
              ],
            ),
          ],
          if (cards.isNotEmpty || emis.isNotEmpty) const Note('Cards and EMIs show where they stand today.'),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context, String text) => EmptyLine(text);
}
