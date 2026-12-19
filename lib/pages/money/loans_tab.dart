import 'package:flutter/material.dart';

import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'emi_fields.dart';
import 'emi_timeline.dart';
import 'form.dart';
import 'money_ui.dart';

class LoansTab extends StatelessWidget {
  const LoansTab(this.fin, this.month, {super.key});
  final FinanceController fin;
  final String month;

  @override
  Widget build(BuildContext context) {
    final (loans, given, statuses) = fin.db.cached((
      'loans',
      month,
    ), () => (byName(fin.loans(), 'where'), byName(fin.given(month: month), 'person'), fin.emiStatusesIn(month)));
    final running = [
      for (final l in loans)
        if (!FinanceController.loanPaidOff(l) && FinanceController.emiStarted(l, month)) l,
    ];
    final monthly = running.fold(0.0, (sum, l) => sum + toDouble(l['monthly_pay']));
    final remaining = running.fold(0.0, (sum, l) => sum + toDouble(l['amount_rem']));
    final timeline = [for (final l in loans) (loan: l, stage: _stage(l, FinanceController.statusIn(statuses, l['id'])))]
      ..sort((a, b) => _order(a).compareTo(_order(b)));
    final owed = given.fold(0.0, (sum, g) => sum + FinanceController.outstanding(g));
    final splits = <String, List<Json>>{};
    for (final g in given) {
      if ('${g['split_id'] ?? ''}'.isNotEmpty) (splits['${g['split_id']}'] ??= []).add(g);
    }
    final single = [
      for (final g in given)
        if ('${g['split_id'] ?? ''}'.isEmpty) g,
    ];
    return PageBody(
      key: const PageStorageKey('loans'),
      children: [
        if (loans.isNotEmpty)
          MoneyHero(
            label: 'EMIs this month',
            amount: money(monthly),
            unit: ' a month',
            caption: running.isEmpty
                ? 'Nothing to pay this month'
                : '${running.length} running · ${money(remaining)} left to repay',
          ),
        const MoneySection('Loans and EMIs'),
        if (timeline.isEmpty)
          const EmptyLine('No loans. Add an EMI to track its monthly payment.')
        else
          LazyRows(
            count: timeline.length,
            card: false,
            keyOf: (i) => ValueKey('loan ${timeline[i].loan['id']}'),
            row: (context, i) => TimelineTile(
              stage: timeline[i].stage,
              first: i == 0,
              last: i == timeline.length - 1,
              child: Card(
                child: _loan(context, timeline[i].loan, FinanceController.statusIn(statuses, timeline[i].loan['id'])),
              ),
            ),
          ),
        MoneySection(
          'Money lent',
          action: SectionAction('Add entry', onPressed: () => showGivenForm(context, fin, month)),
        ),
        rowsOr(
          context,
          splits.isEmpty
              ? 'Nothing lent out. Entries stay listed until the money is returned.'
              : 'Nothing else lent out.',
          single,
          (entry) => _given(context, entry),
        ),
        if (splits.isNotEmpty) ...[
          const SectionTitle('Split bills'),
          for (final MapEntry(key: id, value: people) in splits.entries)
            Padding(
              key: ValueKey('split $id'),
              padding: const EdgeInsets.only(bottom: 10),
              child: RowGroup(children: [_split(context, people), for (final g in people) _given(context, g)]),
            ),
        ],
        if (owed > 0) Note('${money(owed)} still owed to you.'),
      ],
    );
  }

  EmiStage _stage(Json loan, String status) {
    if (FinanceController.loanPaidOff(loan)) return EmiStage.done;
    if (!FinanceController.emiStarted(loan, month)) return EmiStage.waiting;
    return switch (status) {
      paid => EmiStage.paid,
      pending => EmiStage.due,
      _ => EmiStage.waiting,
    };
  }

  static String _order(({Json loan, EmiStage stage}) item) {
    final months = toDouble(item.loan['month_rem']).toInt(), name = '${item.loan['where'] ?? ''}'.toLowerCase();
    final group = switch (item.stage) {
      EmiStage.paid || EmiStage.due => '0 ${months.toString().padLeft(4, '0')}',
      EmiStage.waiting => '1 ${item.loan['start_month'] ?? ''}',
      EmiStage.done => '2',
    };
    return '$group $name';
  }

  Widget _loan(BuildContext context, Json loan, String status) {
    final id = '${loan['id']}', paidOff = FinanceController.loanPaidOff(loan), months = loan['month_rem'];
    final progress = paidOff ? 1.0 : fin.db.cached(('loan', id), () => fin.loanProgress(loan));
    final source = '${loan['source'] ?? ''}', card = source.isNotEmpty && fin.kindOf(source) == 'card';
    final waiting = !paidOff && !FinanceController.emiStarted(loan, month);
    return MoneyRow(
      muted: paidOff,
      title: '${loan['where'] ?? ''}',
      tag: paidOff || card || waiting
          ? Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (paidOff) const Tag('Paid off', tone: Tone.positive, icon: Icons.check),
                if (card) const Tag('Card'),
                if (waiting) Tag(startsLabel('${loan['start_month']}'), tone: Tone.info, icon: Icons.event_outlined),
              ],
            )
          : null,
      details: [
        if (FinanceController.isCardEmi(loan)) ...[
          cardEmiDetails(loan),
          if (!paidOff) '${money(loan['amount_rem'])} left',
        ] else ...[
          if (!paidOff) '${money(loan['amount_rem'])} left',
          if (!paidOff && months != null) '$months ${months == 1 ? 'month' : 'months'} to go',
        ],
        if (source.isNotEmpty) source,
      ].join(' · '),
      amount: money(loan['monthly_pay']),
      below: progress == null || waiting ? null : UsageBar(progress, color: context.colors.positive),
      actions: [
        if (!waiting && (!paidOff || status == paid))
          StatusMenu(status: status, options: emiStatuses, onChanged: (status) => fin.setEmiStatus(id, month, status)),
      ],
      onTap: () => showLoanForm(context, fin, loan: loan),
    );
  }

  Widget _split(BuildContext context, List<Json> people) {
    final total = people.fold(0.0, (sum, g) => sum + toDouble(g['amount']));
    final left = people.fold(0.0, (sum, g) => sum + FinanceController.outstanding(g));
    return MoneyRow(
      leading: const RowGlyph(Icons.call_split),
      title: '${people.first['split_title'] ?? 'Split bill'}',
      tag: left <= 0 ? const Tag('Settled', tone: Tone.positive) : null,
      details: '${money(total - left)} of ${money(total)} back',
    );
  }

  Widget _given(BuildContext context, Json entry) {
    final id = '${entry['id']}', left = FinanceController.outstanding(entry), purpose = '${entry['purpose'] ?? ''}';
    final amount = toDouble(entry['amount']);
    return MoneyRow(
      leading: InitialGlyph('${entry['person'] ?? ''}'),
      title: '${entry['person'] ?? ''}',
      details: [
        if (purpose.isNotEmpty) purpose,
        shortDate(entry['date']),
        if (left > 0 && left < amount) '${money(amount - left)} of ${money(amount)} returned',
      ].join(' · '),
      amount: money(left > 0 ? left : amount),
      amountColor: left > 0 ? null : context.colors.faint,
      actions: [
        StatusMenu(
          status: '${entry['status'] ?? pending}',
          options: givenStatuses,
          onChanged: (status) => fin.setGivenStatus(id, month, status),
        ),
      ],
      onTap: () => showGivenForm(context, fin, month, entry: entry),
    );
  }
}

void showLoanForm(BuildContext context, FinanceController fin, {Json? loan, String? source}) {
  final id = loan?['id'] as String?;
  showMoneyForm(
    context,
    title: loan != null
        ? 'Edit loan'
        : source != null
        ? 'Add EMI'
        : 'Add loan',
    items: [
      TextItem('where', 'Name', loan?['where'], hint: 'Lender or purpose'),
      AmountItem('monthly_pay', 'Monthly payment', loan?['monthly_pay']),
      AmountItem('amount_rem', 'Amount remaining', loan?['amount_rem']),
      NumberItem(
        'month_rem',
        'Months left',
        loan?['month_rem'],
        help: 'Marking a month paid counts this and the amount down.',
      ),
      AccountItem('source', 'Paid from', loan?['source'] ?? source ?? fin.defaultAccount(), fin.accountChoices()),
    ],
    validate: (v) => v['where'] == ''
        ? 'Give the loan a name.'
        : v['amount_rem'] > 0 && v['month_rem'] == 0
        ? 'Enter how many months are left.'
        : null,
    onSave: (v) => fin.saveLoan(v['where'], v['amount_rem'], v['month_rem'], v['monthly_pay'], v['source'], id: id),
    deleteLabel: 'Delete loan',
    onDelete: id == null
        ? null
        : () async {
            if (await confirm(
              context,
              title: 'Delete ${loan!['where']}?',
              message: FinanceController.isCardEmi(loan)
                  ? 'Every month it was marked paid is refunded to its account. The purchase stays in your expenses.'
                  : 'Every month it was marked paid is refunded to its account.',
              action: 'Delete',
              destructive: true,
            )) {
              fin.deleteLoan(id);
            }
          },
  );
}

void showGivenForm(BuildContext context, FinanceController fin, String month, {Json? entry}) {
  final id = entry?['id'] as String?;
  showMoneyForm(
    context,
    title: entry == null ? 'Record money lent' : 'Edit money lent',
    items: [
      TextItem('person', 'Person', entry?['person']),
      AmountItem('amount', 'Amount', entry?['amount']),
      AmountItem(
        'returned',
        'Returned so far',
        entry?['returned'],
        help: 'When the full amount is back, the entry is marked returned.',
      ),
      TextItem('purpose', 'Purpose', entry?['purpose'], hint: 'Optional'),
      AccountItem(
        'source',
        'Given from',
        entry?['source'] ?? fin.defaultAccount(),
        fin.accountChoices(),
        help: 'For your records; the balance doesn\'t change.',
      ),
      ChoiceItem('status', 'Status', entry?['status'] ?? pending, givenStatuses),
    ],
    validate: (v) => v['person'] == '' ? 'Enter who you gave it to.' : null,
    onSave: (v) => fin.saveGiven(
      month,
      v['person'],
      v['amount'],
      v['returned'],
      v['purpose'],
      v['source'],
      status: v['status'],
      id: id,
    ),
    deleteLabel: 'Delete entry',
    onDelete: id == null
        ? null
        : () async {
            if (await confirm(
              context,
              title: 'Delete entry?',
              message: 'The record of what ${entry!['person']} owes you is removed.',
              action: 'Delete',
              destructive: true,
            )) {
              fin.deleteGiven(id);
            }
          },
  );
}
