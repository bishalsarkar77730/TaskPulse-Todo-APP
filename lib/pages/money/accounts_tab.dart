import 'package:flutter/material.dart';

import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'form.dart';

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
    final (wallets, transfers, statuses, total, liquid) = fin.db.cached(
      ('accounts', month),
      () => (
        byName(fin.wallets(), 'id'),
        fin.transfers(),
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
      amount: money(balance),
      amountColor: balance < 0 ? context.colors.negative : null,
      onTap: () => showAccountForm(context, fin, wallet: wallet),
    );
  }

  Widget _transfer(BuildContext context, Json transfer, Map<String, Json> statuses) {
    final id = '${transfer['id']}', note = '${transfer['note'] ?? ''}';
    return MoneyRow(
      title: '${transfer['from_acc']} to ${transfer['to_acc']}',
      details: [
        transfer['kind'] == 'withdraw' ? 'Withdrawal' : 'Transfer',
        'since ${shortDate(transfer['date'])}',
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
              message: 'Every month it was marked paid is reversed.',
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

void showAccountForm(BuildContext context, FinanceController fin, {Json? wallet}) {
  final original = wallet?['id'] as String?;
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
        help: 'Below zero for money you owe, such as on a card.',
      ),
    ],
    validate: (v) {
      if (v['name'] == '') return 'Give the account a name.';
      if (v['name'] != original && fin.walletNames().contains(v['name'])) {
        return 'You already have an account called ${v['name']}.';
      }
      return null;
    },
    onSave: (v) {
      final opened = toDouble(wallet?['balance']), entered = v['balance'] as double;
      final same = original != null && amountText(opened) == amountText(entered);
      fin.saveWallet(v['name'], same ? fin.balanceOf(original) : entered, original: original, kind: v['kind']);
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
