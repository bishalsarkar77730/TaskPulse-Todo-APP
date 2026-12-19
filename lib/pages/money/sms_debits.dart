import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../services/bank_sms.dart';
import '../../services/sms_spending.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'expense_sheet.dart';
import 'money_ui.dart';

class SmsDebitsSection extends StatelessWidget {
  const SmsDebitsSection(this.fin, {super.key});
  final FinanceController fin;

  @override
  Widget build(BuildContext context) {
    final sms = context.watch<SmsSpending?>();
    if (sms == null || !sms.available || !sms.on) return const SizedBox.shrink();
    final debits = sms.debits;
    if (debits.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoneySection('From SMS', total: '${debits.length} new'),
        RowGroup(children: [for (final debit in debits.take(20)) _row(context, sms, debit)]),
      ],
    );
  }

  Widget _row(BuildContext context, SmsSpending sms, SmsDebit debit) {
    final account = sms.accountFor(fin, debit);
    final digits = debit.digits == null ? null : '${debit.card ? 'Card' : 'A/c'} ${debit.digits}';
    final details = [
      friendlyDate(debit.date, now: fin.clock()),
      account ?? digits ?? 'Choose an account',
      if (sms.maybeAdded(fin, debit)) 'Maybe added already',
    ].join(' · ');
    void add() => showExpenseSheet(context, fin, draft: sms.draftFor(fin, debit), onSaved: () => sms.handled(debit.id));
    return MoneyRow(
      key: ValueKey('sms-${debit.id}'),
      leading: RowGlyph(Icons.sms_outlined, color: context.colors.accentText, background: context.colors.accentSoft),
      title: debit.merchant ?? 'Bank debit',
      details: details,
      amount: money(debit.amount),
      onTap: add,
      actions: [
        TextButton.icon(onPressed: add, icon: const Icon(Icons.add, size: 18), label: const Text('Add')),
        TextButton(
          onPressed: () => sms.handled(debit.id),
          style: TextButton.styleFrom(foregroundColor: context.colors.muted),
          child: const Text('Dismiss'),
        ),
      ],
    );
  }
}

class ReadSmsRow extends StatelessWidget {
  const ReadSmsRow({super.key, this.icon});
  final IconData? icon;

  static bool isShown(BuildContext context) => context.watch<SmsSpending?>()?.available ?? false;

  Future<void> _switch(BuildContext context, bool on) async {
    final sms = context.read<SmsSpending>();
    if (!on) return sms.turnOff();
    if (!await sms.turnOn() && context.mounted) {
      notify(context, 'TaskPulse needs permission to read SMS. You can allow it in the phone\'s app settings.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final sms = context.watch<SmsSpending>();
    return SwitchListTile(
      secondary: icon == null ? null : Icon(icon),
      title: const Text('Read bank SMS'),
      subtitle: Text(
        'Finds bank and card debit messages so you can add them in one tap. Messages never leave this phone.',
        style: TextStyle(color: context.colors.muted),
      ),
      value: sms.on && sms.allowed,
      onChanged: (on) => _switch(context, on),
    );
  }
}
