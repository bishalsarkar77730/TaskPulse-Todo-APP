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
          const SizedBox(height: 8),
          TileGrid(
            children: [
              StatTile(label: 'In all accounts', value: money(total)),
              StatTile(label: 'Liquid cash', value: money(liquid), hint: 'Bank and cash accounts'),
            ],
          ),
          if (cards.isNotEmpty) ...[
            const SectionTitle('Credit cards'),
            for (final card in cards)
              Padding(
                key: ValueKey('card ${card['id']}'),
                padding: const EdgeInsets.only(bottom: 10),
                child: RowGroup(children: [_creditCard(context, card)]),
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
      leading: Icon(_icons[kind], size: 22, color: context.colors.muted),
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
    final bill = fin.nextBill(card), due = fin.nextDue(card);
    final small = context.text.bodySmall?.copyWith(color: c.muted);
    Widget line(String text, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(text, style: style ?? small),
    );
    final dueSoon = due != null && due.days <= 3 && used > 0;
    return MoneyRow(
      leading: Icon(_icons['card'], size: 22, color: c.muted),
      title: name,
      details: limit > 0 ? '${money(used)} of ${money(limit)} used' : '${money(used)} used · no limit set',
      amount: available == null ? null : 'Available ${money(available)}',
      amountColor: state == 'ok' ? null : cardColor(context, state),
      below: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (limit > 0) UsageBar(ratio, color: cardColor(context, state)),
          if (used > 0) line('Minimum due ${money(FinanceController.minimumDue(used))} (estimate)'),
          if (emis.isNotEmpty) ...[
            line('EMI ${money(blocked)} blocked · ${emis.length} ${emis.length == 1 ? 'EMI' : 'EMIs'}'),
            for (final emi in emis)
              line(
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
          ],
          if (bill != null || due != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    if (bill != null) TextSpan(text: 'Bill on ${ordinal(toDouble(card['bill_day']).toInt())}'),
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
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => payCardBill(context, fin, card, month), child: const Text('Pay bill')),
        TextButton(
          onPressed: () => showLoanForm(context, fin, source: name),
          child: const Text('Add EMI'),
        ),
      ],
      onTap: () => showAccountForm(context, fin, wallet: card),
    );
  }

  Widget _transfer(BuildContext context, Json transfer, Map<String, Json> statuses) {
    final id = '${transfer['id']}', note = '${transfer['note'] ?? ''}';
    return MoneyRow(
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
  _ => context.colors.accent,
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
