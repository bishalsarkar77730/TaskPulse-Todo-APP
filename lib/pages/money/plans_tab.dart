import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../controllers/money_insights.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'form.dart';
import 'money_ui.dart';

class PlansTab extends StatelessWidget {
  const PlansTab(this.fin, this.month, {super.key});
  final FinanceController fin;
  final String month;

  @override
  Widget build(BuildContext context) {
    final (bills, subscriptions, savings, billRows, savingRows) = fin.db.cached(
      ('plans', month),
      () => (
        byName([...fin.bills().where((b) => !isSubscription(b))], 'where'),
        byName(fin.subscriptions(), 'where'),
        byName(fin.savings(), 'title'),
        fin.billStatusesIn(month),
        fin.savingStatusesIn(month),
      ),
    );
    final due = bills.fold(0.0, (sum, b) => sum + FinanceController.billCost(b, month));
    final toSave = savings.fold(0.0, (sum, s) => sum + toDouble(s['amount']));
    final yearly = subscriptions.fold(0.0, (sum, s) => sum + yearlyCost(s));
    final subsMonthly = (yearly / 12).roundToDouble(), c = context.colors;
    final committed = due + subsMonthly + toSave;
    final parts = <SplitPart>[
      (label: 'Bills', amount: due, color: c.chart[0]),
      (label: 'Subscriptions', amount: subsMonthly, color: c.chart[1]),
      (label: 'Savings', amount: toSave, color: c.chart[2]),
    ];
    return PageBody(
      key: const PageStorageKey('plans'),
      children: [
        if (committed > 0) ...[
          MoneyHero(
            label: 'Set aside in ${monthLabel(month).split(' ').first}',
            amount: money(committed),
            caption: 'Bills, subscriptions and savings together',
          ),
          PlainCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SplitBar(parts),
                const SizedBox(height: 8),
                for (final part in parts)
                  if (part.amount > 0)
                    LegendRow(
                      color: part.color,
                      label: part.label,
                      amount: money(part.amount),
                      share: '${(part.amount / committed * 100).round()}%',
                    ),
              ],
            ),
          ),
        ],
        MoneySection(
          subscriptions.isEmpty
              ? 'Subscriptions'
              : 'Subscriptions · ${money((yearly / 12).roundToDouble())} a month · ${money(yearly)} a year',
          action: SectionAction(
            'Add subscription',
            onPressed: () => showBillForm(context, fin, month, subscription: true),
          ),
        ),
        rowsOr(
          context,
          'No subscriptions yet. Add Netflix, Spotify, phone recharge and similar.',
          subscriptions,
          (b) => _subscription(context, b, FinanceController.statusIn(billRows, b['id'])),
        ),
        MoneySection('Fixed bills', total: bills.isEmpty ? null : '${money(due)} this month'),
        rowsOr(
          context,
          'No bills yet. Add rent, utilities and other regular payments.',
          bills,
          (b) => _bill(context, b, FinanceController.billCost(b, month), FinanceController.statusIn(billRows, b['id'])),
        ),
        MoneySection(
          'Savings and SIPs',
          action: SectionAction('Add saving', onPressed: () => showSavingForm(context, fin, month)),
        ),
        rowsOr(
          context,
          'No savings yet. Add SIPs, deposits and other money you set aside each month.',
          savings,
          (s) => _saving(context, s, FinanceController.statusIn(savingRows, s['id'])),
        ),
        if (savings.isNotEmpty) Note('${money(toSave)} a month.'),
        const Note(
          'Paid takes the amount off the account and adds it to the month\'s expenses. '
          'Changing it back reverses both.',
        ),
      ],
    );
  }

  Widget _bill(BuildContext context, Json bill, double cost, String status) {
    final id = '${bill['id']}', cyclic = bill['tenure'] == 'Cyclic', lastPaid = '${bill['last_paid'] ?? ''}';
    return MoneyRow(
      leading: const RowGlyph(Icons.receipt_long_outlined),
      title: '${bill['where'] ?? ''}',
      details: [
        if (!cyclic) 'Monthly' else 'Every ${bill['cycle'] ?? 1} days',
        if (cyclic && lastPaid.isNotEmpty) 'last paid ${shortDate(lastPaid)}',
        if (cyclic && cost == 0) 'not due this month',
        if ('${bill['source'] ?? ''}'.isNotEmpty) '${bill['source']}',
      ].join(' · '),
      amount: money(bill['amount']),
      actions: [
        StatusMenu(status: status, options: billStatuses, onChanged: (status) => fin.setBillStatus(id, month, status)),
      ],
      onTap: () => showBillForm(context, fin, month, bill: bill),
    );
  }

  Widget _subscription(BuildContext context, Json bill, String status) {
    final id = '${bill['id']}', renews = fin.renewal(bill), source = '${bill['source'] ?? ''}';
    return MoneyRow(
      leading: const RowGlyph(Icons.autorenew),
      title: '${bill['where'] ?? ''}',
      details: [
        '${money(bill['amount'])} every ${cycleLabel(bill)}',
        if (renews != null) 'Renews ${DateFormat('d MMM').format(renews.date)} (${renewDays(renews.days)})',
        if (source.isNotEmpty && source != noAccount) source,
      ].join(' · '),
      actions: [
        StatusMenu(status: status, options: billStatuses, onChanged: (status) => fin.setBillStatus(id, month, status)),
      ],
      onTap: () => showBillForm(context, fin, month, bill: bill),
    );
  }

  Widget _saving(BuildContext context, Json saving, String status) {
    final id = '${saving['id']}', goal = fin.savingGoal(saving), c = context.colors;
    return MoneyRow(
      leading: const RowGlyph(Icons.savings_outlined),
      title: '${saving['title'] ?? ''}',
      tag: goal?.reached == true ? const Tag('Goal reached', tone: Tone.positive, icon: Icons.flag_outlined) : null,
      details: ['Monthly', if ('${saving['source'] ?? ''}'.isNotEmpty) '${saving['source']}'].join(' · '),
      amount: money(saving['amount']),
      below: goal == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                UsageBar(goal.saved / goal.goal, color: c.positive),
                const SizedBox(height: 6),
                Text(
                  [
                    '${money(goal.saved)} of ${money(goal.goal)}',
                    if (goal.reached)
                      'Goal reached'
                    else if (goal.perMonth != null)
                      '${money(goal.perMonth!.ceilToDouble())} a month to reach it by ${DateFormat('MMM yyyy').format(DateTime.parse('${goal.by}-01'))}',
                  ].join(' · '),
                  style: context.text.bodySmall?.copyWith(color: c.muted),
                ),
              ],
            ),
      actions: [
        StatusMenu(
          status: status,
          options: savingStatuses,
          onChanged: (status) => fin.setSavingStatus(id, month, status),
        ),
      ],
      onTap: () => showSavingForm(context, fin, month, saving: saving),
    );
  }
}

Future<void> _delete(BuildContext context, Object? name, VoidCallback delete) async {
  if (await confirm(
    context,
    title: 'Delete $name?',
    message: 'Every month it was marked paid is refunded to its account and removed from expenses.',
    action: 'Delete',
    destructive: true,
  )) {
    delete();
  }
}

String renewDays(int days) => switch (days) {
  0 => 'today',
  1 => '1 day',
  _ => '$days days',
};

void showBillForm(BuildContext context, FinanceController fin, String month, {Json? bill, bool subscription = false}) {
  bool sub(Values v) => v['subscription'] == true;
  bool monthly(Values v) => v['every'] == everyMonth;
  bool cyclic(Values v) => !sub(v) && v['tenure'] == 'Cyclic';
  bool dated(Values v) => cyclic(v) || sub(v) && !monthly(v);
  final id = bill?['id'] as String?, lastPaid = '${bill?['last_paid'] ?? ''}';
  final isSub = bill == null ? subscription : isSubscription(bill);
  final days = toDouble(bill?['cycle']).toInt(), renewDay = toDouble(bill?['renew_day']).toInt();
  showMoneyForm(
    context,
    title: bill != null ? (isSub ? 'Edit subscription' : 'Edit bill') : (isSub ? 'Add subscription' : 'Add bill'),
    items: [
      TextItem(
        'where',
        'Name',
        bill?['where'],
        hint: isSub ? 'Netflix, Spotify, phone recharge' : 'Rent, phone, internet',
      ),
      AmountItem('amount', 'Amount', bill?['amount']),
      AccountItem('source', 'Paid from', bill?['source'] ?? fin.defaultAccount(), fin.accountChoices()),
      SwitchItem('subscription', 'This is a subscription', isSub),
      ChoiceItem(
        'tenure',
        'Repeats',
        bill?['tenure'] ?? tenures.first,
        tenures,
        labelOf: (tenure) => tenure == 'Cyclic' ? 'Every few days' : tenure,
        visible: (v) => !sub(v),
      ),
      NumberItem(
        'cycle',
        'Every (days)',
        bill?['tenure'] == 'Cyclic' ? days : 30,
        least: 1,
        help: 'Counted from the last paid date.',
        visible: cyclic,
      ),
      ChoiceItem('every', 'Renews', bill == null ? everyMonth : cycleChoice(bill), [
        ...subscriptionCycles.keys,
        customDays,
      ], visible: sub),
      NumberItem(
        'custom_days',
        'Every (days)',
        bill?['tenure'] == 'Cyclic' ? days : 30,
        least: 1,
        visible: (v) => sub(v) && v['every'] == customDays,
      ),
      NumberItem(
        'renew_day',
        'Renews on day',
        renewDay >= 1 && renewDay <= 31 ? renewDay : null,
        most: 31,
        help: 'Optional, 1 to 31.',
        visible: (v) => sub(v) && monthly(v),
      ),
      DateItem('last_paid', 'Last paid', lastPaid.isEmpty ? dateKey(fin.clock()) : lastPaid, visible: dated),
    ],
    validate: (v) => v['where'] == '' ? 'Give the ${sub(v) ? 'subscription' : 'bill'} a name.' : null,
    onSave: (v) {
      final every = sub(v) ? (v['every'] == customDays ? v['custom_days'] as int : subscriptionCycles[v['every']]!) : 0;
      final tenure = sub(v) ? (every == 0 ? 'Monthly' : 'Cyclic') : v['tenure'] as String;
      fin.saveBill(
        month,
        v['where'],
        v['amount'],
        v['source'],
        tenure: tenure,
        cycle: sub(v) ? (every == 0 ? 1 : every) : (cyclic(v) ? v['cycle'] : 1),
        lastPaid: tenure == 'Cyclic' ? v['last_paid'] : lastPaid,
        id: id,
        subscription: sub(v) || isSub ? sub(v) : null,
        renewDay: sub(v) && every == 0 ? v['renew_day'] as int : (isSub ? 0 : null),
      );
    },
    deleteLabel: isSub ? 'Delete subscription' : 'Delete bill',
    onDelete: id == null ? null : () => _delete(context, bill!['where'], () => fin.deleteBill(id)),
  );
}

void showSavingForm(BuildContext context, FinanceController fin, String month, {Json? saving}) {
  final id = saving?['id'] as String?;
  final status = fin.savingStatusesIn(month)[id]?['status'] ?? pending;
  final goalDate = '${saving?['goal_date'] ?? ''}';
  showMoneyForm(
    context,
    title: saving == null ? 'Add saving' : 'Edit saving',
    items: [
      TextItem('title', 'Name', saving?['title'], hint: 'SIP, recurring deposit'),
      AmountItem('amount', 'Monthly amount', saving?['amount']),
      AccountItem('source', 'Paid from', saving?['source'] ?? fin.defaultAccount(), fin.accountChoices()),
      ChoiceItem('status', 'Status for ${monthLabel(month)}', status, savingStatuses, labelOf: statusLabel),
      AmountItem(
        'goal_amount',
        'Goal (optional)',
        saving?['goal_amount'],
        help: 'A target to save up to, such as a bike or a trip.',
      ),
      DateItem(
        'goal_date',
        'Target month',
        RegExp(r'^\d{4}-\d\d$').hasMatch(goalDate) ? '$goalDate-01' : '${shiftMonth(fin.currentMonth, 12)}-01',
      ),
      AmountItem(
        'saved_start',
        'Already saved',
        saving?['saved_start'],
        help: 'Saved before you started tracking it here.',
      ),
    ],
    validate: (v) => v['title'] == '' ? 'Give the saving a name.' : null,
    onSave: (v) => fin.saveSaving(
      month,
      v['title'],
      v['amount'],
      v['source'],
      status: v['status'],
      id: id,
      goalAmount: v['goal_amount'] as double,
      goalDate: '${v['goal_date']}'.substring(0, 7),
      savedStart: v['saved_start'] as double,
    ),
    deleteLabel: 'Delete saving',
    onDelete: id == null ? null : () => _delete(context, saving!['title'], () => fin.deleteSaving(id)),
  );
}
