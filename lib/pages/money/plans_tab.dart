import 'package:flutter/material.dart';

import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'form.dart';

class PlansTab extends StatelessWidget {
  const PlansTab(this.fin, this.month, {super.key});
  final FinanceController fin;
  final String month;

  @override
  Widget build(BuildContext context) {
    final (bills, savings, billRows, savingRows) = fin.db.cached(
      ('plans', month),
      () => (
        byName(fin.bills(), 'where'),
        byName(fin.savings(), 'title'),
        fin.billStatusesIn(month),
        fin.savingStatusesIn(month),
      ),
    );
    final due = bills.fold(0.0, (sum, b) => sum + FinanceController.billCost(b, month));
    final toSave = savings.fold(0.0, (sum, s) => sum + toDouble(s['amount']));
    return PageBody(
      key: const PageStorageKey('plans'),
      children: [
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

  Widget _saving(BuildContext context, Json saving, String status) {
    final id = '${saving['id']}';
    return MoneyRow(
      title: '${saving['title'] ?? ''}',
      details: ['Monthly', if ('${saving['source'] ?? ''}'.isNotEmpty) '${saving['source']}'].join(' · '),
      amount: money(saving['amount']),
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

void showBillForm(BuildContext context, FinanceController fin, String month, {Json? bill}) {
  bool cyclic(Values v) => v['tenure'] == 'Cyclic';
  final id = bill?['id'] as String?, lastPaid = '${bill?['last_paid'] ?? ''}';
  showMoneyForm(
    context,
    title: bill == null ? 'Add bill' : 'Edit bill',
    items: [
      TextItem('where', 'Name', bill?['where'], hint: 'Rent, phone, internet'),
      AmountItem('amount', 'Amount', bill?['amount']),
      AccountItem('source', 'Paid from', bill?['source'] ?? fin.defaultAccount(), fin.accountChoices()),
      ChoiceItem(
        'tenure',
        'Repeats',
        bill?['tenure'] ?? tenures.first,
        tenures,
        labelOf: (tenure) => tenure == 'Cyclic' ? 'Every few days' : tenure,
      ),
      NumberItem(
        'cycle',
        'Every (days)',
        bill?['tenure'] == 'Cyclic' ? bill!['cycle'] : 30,
        least: 1,
        help: 'Counted from the last paid date.',
        visible: cyclic,
      ),
      DateItem('last_paid', 'Last paid', lastPaid.isEmpty ? dateKey(fin.clock()) : lastPaid, visible: cyclic),
    ],
    validate: (v) => v['where'] == '' ? 'Give the bill a name.' : null,
    onSave: (v) => fin.saveBill(
      month,
      v['where'],
      v['amount'],
      v['source'],
      tenure: v['tenure'],
      cycle: cyclic(v) ? v['cycle'] : 1,
      lastPaid: v['last_paid'],
      id: id,
    ),
    deleteLabel: 'Delete bill',
    onDelete: id == null ? null : () => _delete(context, bill!['where'], () => fin.deleteBill(id)),
  );
}

void showSavingForm(BuildContext context, FinanceController fin, String month, {Json? saving}) {
  final id = saving?['id'] as String?;
  final status = fin.savingStatusesIn(month)[id]?['status'] ?? pending;
  showMoneyForm(
    context,
    title: saving == null ? 'Add saving' : 'Edit saving',
    items: [
      TextItem('title', 'Name', saving?['title'], hint: 'SIP, recurring deposit'),
      AmountItem('amount', 'Monthly amount', saving?['amount']),
      AccountItem('source', 'Paid from', saving?['source'] ?? fin.defaultAccount(), fin.accountChoices()),
      ChoiceItem('status', 'Status for ${monthLabel(month)}', status, savingStatuses, labelOf: statusLabel),
    ],
    validate: (v) => v['title'] == '' ? 'Give the saving a name.' : null,
    onSave: (v) => fin.saveSaving(month, v['title'], v['amount'], v['source'], status: v['status'], id: id),
    deleteLabel: 'Delete saving',
    onDelete: id == null ? null : () => _delete(context, saving!['title'], () => fin.deleteSaving(id)),
  );
}
