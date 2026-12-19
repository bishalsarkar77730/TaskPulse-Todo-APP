import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../controllers/account_digits.dart';
import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'emi_fields.dart';
import 'form.dart';
import 'loans_tab.dart';
import 'money_ui.dart';

const _icons = {
  'bank': Icons.account_balance_outlined,
  'cash': Icons.payments_outlined,
  'card': Icons.credit_card,
  'investment': Icons.trending_up,
};

class AccountsTab extends StatelessWidget {
  const AccountsTab(this.fin, this.month, {super.key});
  final FinanceController fin;
  final String month;

  @override
  Widget build(BuildContext context) {
    final (wallets, cards, transfers, statuses, total, liquid) = fin.db.cached(
      ('accounts', month),
      () => (
        byName(fin.wallets(), 'id'),
        byName(fin.cards(), 'id'),
        fin.transfers(month: month),
        fin.transferStatusesIn(month),
        fin.totalBalance(),
        fin.liquidBalance(),
      ),
    );
    return PageBody(
      key: const PageStorageKey('accounts'),
      children: [
        if (wallets.isEmpty)
          const EmptyState(
            icon: Icons.account_balance_outlined,
            title: 'No accounts yet',
            message: 'Add the bank accounts, cards and cash you spend from.',
          )
        else ...[
          MoneyHero(
            label: 'In all accounts',
            amount: money(total),
            amountColor: total < 0 ? context.colors.negative : null,
            caption: 'Liquid cash ${money(liquid)} · bank and cash accounts',
          ),
          if (cards.isNotEmpty) ...[
            const SectionTitle('Credit cards'),
            for (final card in cards)
              Padding(
                key: ValueKey('card ${card['id']}'),
                padding: const EdgeInsets.only(bottom: 12),
                child: _creditCard(context, card),
              ),
          ],
          const SectionTitle('Accounts'),
          rowsOr(context, '', wallets, (w) => _account(context, w)),
          MoneySection(
            'Transfers in ${monthLabel(month)}',
            action: SectionAction('Transfer', onPressed: () => addTransfer(context, fin, month)),
          ),
          rowsOr(
            context,
            'No transfers yet. A transfer repeats every month and only moves money in the months you mark it paid.',
            transfers,
            (t) => _transfer(context, t, statuses),
          ),
        ],
      ],
    );
  }

  Widget _account(BuildContext context, Json wallet) {
    final kind = FinanceController.accountKind(wallet), balance = toDouble(wallet['balance']);
    return MoneyRow(
      leading: RowGlyph(_icons[kind]!),
      title: '${wallet['id']}',
      details: accountKindLabels[kind]!,
      amount: kind == 'card' ? cardBalance(balance) : money(balance),
      amountColor: balance < 0 ? context.colors.negative : null,
      onTap: () => showAccountForm(context, fin, wallet: wallet),
    );
  }

  Widget _creditCard(BuildContext context, Json card) {
    final name = '${card['id']}', usage = fin.cardUsage(card), c = context.colors;
    final (:used, :limit, :blocked, :available, :ratio, :state, :emis) = usage;
    final bill = fin.nextBill(card), due = fin.nextDue(card), balance = toDouble(card['balance']);
    final small = context.text.bodySmall?.copyWith(color: c.text2, fontSize: 13);
    final dueSoon = due != null && due.days <= 3 && used > 0;
    final credit = used <= 0 && balance > 0;
    Widget line(IconData icon, Widget text, {Color? color}) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 16, color: color ?? c.faint),
          ),
          const SizedBox(width: 10),
          Expanded(child: text),
        ],
      ),
    );
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: state == 'ok' ? c.strokeStrong : cardColor(context, state).withValues(alpha: .45)),
      ),
      child: InkWell(
        onTap: () => showAccountForm(context, fin, wallet: card),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: context.text.titleSmall?.copyWith(fontSize: 15.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (state != 'ok') ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Tag(
                          state == 'over' ? 'Over limit' : 'Near limit',
                          tone: state == 'over' ? Tone.negative : Tone.warning,
                          icon: state == 'over' ? Icons.error_outline : Icons.warning_amber_rounded,
                        ),
                      ),
                    ],
                    const SizedBox(width: 10),
                    Icon(Icons.credit_card, size: 22, color: c.text2),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 8,
                children: [
                  Text(money(credit ? balance : used), style: heroNumber(context, size: 28)),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      credit ? 'in credit' : 'owed',
                      style: context.text.bodyMedium?.copyWith(color: c.text2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (limit > 0) ...[UsageBar(ratio, color: cardColor(context, state)), const SizedBox(height: 8)],
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        Text(
                          limit > 0 ? '${money(used)} of ${money(limit)} used' : '${money(used)} used · no limit set',
                          style: small?.copyWith(fontFeatures: tabular),
                        ),
                        if (available != null)
                          Text(
                            'Available ${money(available)}',
                            style: context.text.bodySmall?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              fontFeatures: tabular,
                              color: state == 'ok' ? c.text : cardColor(context, state),
                            ),
                          ),
                      ],
                    ),
                    if (bill != null || due != null || used > 0 || emis.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Divider(),
                      const SizedBox(height: 2),
                    ],
                    if (bill != null || due != null)
                      line(
                        dueSoon ? Icons.schedule : Icons.event_outlined,
                        Text.rich(
                          TextSpan(
                            children: [
                              if (bill != null)
                                TextSpan(text: 'Bill on ${ordinal(toDouble(card['bill_day']).toInt())}'),
                              if (bill != null && due != null) const TextSpan(text: ' · '),
                              if (due != null)
                                TextSpan(
                                  text: 'Due ${DateFormat('d MMM').format(due.date)} (${dayCount(due.days)})',
                                  style: dueSoon ? TextStyle(color: c.warning, fontWeight: FontWeight.w600) : null,
                                ),
                            ],
                          ),
                          style: small,
                        ),
                        color: dueSoon ? c.warning : null,
                      ),
                    if (used > 0)
                      line(
                        Icons.payments_outlined,
                        Text('Minimum due ${money(FinanceController.minimumDue(used))} (estimate)', style: small),
                      ),
                    if (emis.isNotEmpty)
                      line(
                        Icons.event_repeat_outlined,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'EMI ${money(blocked)} blocked · ${emis.length} ${emis.length == 1 ? 'EMI' : 'EMIs'}',
                              style: small,
                            ),
                            for (final emi in emis)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  [
                                    '${emi['where'] ?? ''}',
                                    if (FinanceController.isCardEmi(emi))
                                      cardEmiDetails(emi)
                                    else ...[
                                      '${money(emi['monthly_pay'])} a month',
                                      if (emi['month_rem'] != null)
                                        '${emi['month_rem']} ${emi['month_rem'] == 1 ? 'month' : 'months'} left',
                                    ],
                                  ].join(' · '),
                                  style: small?.copyWith(color: c.faint),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: () => showLoanForm(context, fin, source: name),
                    child: const Text('Add EMI'),
                  ),
                  TextButton.icon(
                    onPressed: () => payCardBill(context, fin, card, month),
                    icon: const Icon(Icons.north_east, size: 16),
                    label: const Text('Pay bill'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _transfer(BuildContext context, Json transfer, Map<String, Json> statuses) {
    final id = '${transfer['id']}', note = '${transfer['note'] ?? ''}';
    return MoneyRow(
      leading: RowGlyph(transfer['kind'] == cardPayment ? Icons.credit_score_outlined : Icons.sync_alt),
      title: '${transfer['from_acc']} to ${transfer['to_acc']}',
      details: [
        switch (transfer['kind']) {
          'withdraw' => 'Withdrawal',
          cardPayment => 'Card bill',
          _ => 'Transfer',
        },
        '${FinanceController.isOnce(transfer) ? 'on' : 'since'} ${shortDate(transfer['date'])}',
        if (note.isNotEmpty) note,
      ].join(' · '),
      amount: money(transfer['amount']),
      actions: [
        StatusMenu(
          status: FinanceController.statusIn(statuses, id),
          options: transferStatuses,
          onChanged: (status) => fin.setTransferStatus(id, month, status),
        ),
        IconButton(
          tooltip: 'Delete transfer',
          icon: Icon(Icons.delete_outline, size: 20, color: context.colors.muted),
          onPressed: () async {
            if (await confirm(
              context,
              title: 'Delete transfer?',
              message: FinanceController.isOnce(transfer)
                  ? 'If it was paid, the money goes back.'
                  : 'Every month it was marked paid is reversed.',
              action: 'Delete',
              destructive: true,
            )) {
              fin.deleteTransfer(id);
            }
          },
        ),
      ],
    );
  }
}

Color cardColor(BuildContext context, String state) => switch (state) {
  'over' => context.colors.negative,
  'warning' => context.colors.warning,
  _ => context.colors.text2,
};

String dayCount(int days) => switch (days) {
  0 => 'today',
  1 => '1 day',
  _ => '$days days',
};

void showAccountForm(BuildContext context, FinanceController fin, {Json? wallet}) {
  final original = wallet?['id'] as String?, balance = toDouble(wallet?['balance']);
  bool isCard(Values v) => v['kind'] == 'card';
  int? day(Object? value) {
    final number = toDouble(value).toInt();
    return number >= 1 && number <= 31 ? number : null;
  }

  showMoneyForm(
    context,
    title: wallet == null ? 'Add account' : 'Edit account',
    items: [
      TextItem('name', 'Name', original, hint: 'Salary account, wallet'),
      ChoiceItem(
        'kind',
        'Type',
        wallet == null ? 'bank' : FinanceController.accountKind(wallet),
        accountKinds,
        labelOf: (kind) => accountKindLabels[kind]!,
      ),
      AmountItem(
        'balance',
        'Current balance',
        wallet?['balance'],
        negative: true,
        help: 'Below zero for money you owe.',
        visible: (v) => !isCard(v),
      ),
      AmountItem(
        'used',
        'Amount used now',
        wallet == null ? null : FinanceController.cardUsed(wallet),
        help: balance > 0 ? 'This card is ${money(balance)} in credit.' : null,
        visible: isCard,
      ),
      AmountItem('credit_limit', 'Credit limit', wallet?['credit_limit'], help: 'Optional.', visible: isCard),
      NumberItem(
        'bill_day',
        'Bill day',
        day(wallet?['bill_day']),
        most: 31,
        help: 'Optional, 1 to 31.',
        visible: isCard,
      ),
      NumberItem('due_day', 'Due day', day(wallet?['due_day']), most: 31, help: 'Optional, 1 to 31.', visible: isCard),
      TextItem(
        'digits',
        'Last 4 digits (for SMS)',
        AccountDigits(fin.db).digitsOf(original),
        hint: 'Optional, like 1234',
      ),
    ],
    validate: (v) {
      if (v['name'] == '') return 'Give the account a name.';
      if (v['name'] != original && fin.walletNames().contains(v['name'])) {
        return 'You already have an account called ${v['name']}.';
      }
      if (!validDigits('${v['digits'] ?? ''}'.trim())) return 'Enter the last 4 digits of the card or account number.';
      return null;
    },
    onSave: (v) {
      final card = isCard(v);
      final opened = card ? FinanceController.cardUsed(wallet ?? const {}) : balance;
      final entered = (card ? v['used'] : v['balance']) as double;
      final same = original != null && amountText(opened) == amountText(entered);
      fin.saveWallet(
        v['name'],
        same ? fin.balanceOf(original) : (card ? -entered : entered),
        original: original,
        kind: v['kind'],
        creditLimit: card ? v['credit_limit'] as double : null,
        billDay: card ? day(v['bill_day']) ?? 0 : null,
        dueDay: card ? day(v['due_day']) ?? 0 : null,
      );
      AccountDigits(fin.db).set(original, v['name'], '${v['digits'] ?? ''}'.trim());
    },
    deleteLabel: 'Delete account',
    onDelete: original == null
        ? null
        : () async {
            if (await confirm(
              context,
              title: 'Delete $original?',
              message: 'Expenses that used it keep their records.',
              action: 'Delete',
              destructive: true,
            )) {
              fin.deleteWallet(original);
              AccountDigits(fin.db).forget(original);
            }
          },
  );
}

void addTransfer(BuildContext context, FinanceController fin, String month) {
  final from = fin.defaultAccount(), destinations = fin.transferDestinations();
  final cash = fin.cashAccount() ?? 'Cash';
  final to = cash != from && destinations.contains(cash)
      ? cash
      : destinations.firstWhere((name) => name != from, orElse: () => from);
  showMoneyForm(
    context,
    title: 'Transfer or withdraw',
    items: [
      const AmountItem('amount', 'Amount', null),
      AccountItem('from', 'From', from, fin.walletNames()),
      AccountItem('to', 'To', to, destinations, help: 'Choose a cash account to record a withdrawal.'),
      const TextItem('note', 'Note', '', hint: 'Optional'),
      ChoiceItem('status', 'Status for ${monthLabel(month)}', paid, transferStatuses, labelOf: statusLabel),
    ],
    validate: (v) => v['amount'] <= 0
        ? 'Enter an amount above zero.'
        : v['from'] == v['to']
        ? 'Choose two different accounts.'
        : null,
    onSave: (v) async {
      final have = fin.balanceOf(v['from']), amount = v['amount'] as double;
      if (amount > have &&
          !await confirm(
            context,
            title: 'Low balance',
            message: '${v['from']} has only ${money(have)}. Transfer ${money(amount)} anyway?',
            action: 'Transfer',
          )) {
        return;
      }
      fin.addTransfer(month, v['from'], v['to'], amount, note: v['note'], status: v['status']);
    },
  );
}

void payCardBill(BuildContext context, FinanceController fin, Json card, String month) {
  final name = '${card['id']}', payers = fin.payerChoices();
  showMoneyForm(
    context,
    title: 'Pay $name bill',
    saveLabel: 'Pay',
    items: [
      AccountItem('from', 'From account', fin.billPayer() ?? noAccount, payers),
      AmountItem(
        'amount',
        'Amount',
        FinanceController.cardUsed(card),
        quick: [
          if (FinanceController.cardUsed(card) case final owed when owed > 0) ...[
            ('Full ${money(owed)}', owed),
            ('Minimum ${money(FinanceController.minimumDue(owed))}', FinanceController.minimumDue(owed)),
          ],
        ],
      ),
    ],
    validate: (v) => v['amount'] <= 0
        ? 'Enter an amount above zero.'
        : !payers.contains(v['from'])
        ? 'Add a bank or cash account to pay from.'
        : v['from'] == name
        ? 'Choose two different accounts.'
        : null,
    onSave: (v) async {
      final have = fin.balanceOf(v['from']), amount = v['amount'] as double;
      if (amount > have &&
          !await confirm(
            context,
            title: 'Low balance',
            message: '${v['from']} has only ${money(have)}. Pay ${money(amount)} anyway?',
            action: 'Pay',
          )) {
        return;
      }
      fin.payCardBill(name, v['from'], amount, month);
    },
  );
}
