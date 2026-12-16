import 'package:flutter/material.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'form.dart';

Future<void> showExpenseSheet(BuildContext context, FinanceController fin, {Json? spend, String? month}) =>
    showFormSheet<void>(
      context,
      title: spend == null ? 'Add expense' : 'Edit expense',
      builder: (_) => [
        ExpenseForm(fin, spend: spend, month: month, onDelete: () => deleteExpense(context, fin, spend!)),
      ],
    );

Future<void> deleteExpense(BuildContext context, FinanceController fin, Json spend) async {
  final id = '${spend['id']}', payment = fin.paymentOf(id);
  if (payment == null) {
    fin.deleteSpend(id);
    return notify(context, 'Expense deleted', action: 'Undo', onAction: () => fin.undoDeleteSpend(id));
  }
  if (await confirm(
    context,
    title: 'Set ${payment.name} back to pending?',
    message:
        'This expense was added when ${payment.name} was marked paid for ${monthLabel(payment.month)}. '
        'The expense goes away and the amount returns to its account.',
    action: 'Set to pending',
  )) {
    (payment.isBill ? fin.setBillStatus : fin.setSavingStatus)(payment.id, payment.month, pending);
  }
}

class ExpenseForm extends StatefulWidget {
  const ExpenseForm(this.fin, {super.key, this.spend, this.month, required this.onDelete});
  final FinanceController fin;
  final Json? spend;
  final String? month;
  final VoidCallback onDelete;

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  late final fin = widget.fin;
  late final spend = widget.spend;
  late final _amount = TextEditingController(text: amountText(spend?['amount']));
  late final _where = TextEditingController(text: '${spend?['where'] ?? ''}');
  late String _category = '${spend?['category'] ?? 'General'}';
  late String _account = spend == null ? fin.defaultAccount() : '${spend!['source'] ?? ''}';
  late String _day = '${spend?['date'] ?? _firstDay()}';
  String? _error, _whereError;
  final _whereFocus = FocusNode();

  String _firstDay() =>
      widget.month == null || widget.month == fin.currentMonth ? dateKey(fin.clock()) : '${widget.month}-01';

  @override
  void dispose() {
    _amount.dispose();
    _where.dispose();
    _whereFocus.dispose();
    super.dispose();
  }

  void _save() {
    final amount = parseAmount(_amount.text);
    final missing = _category == 'General' && _where.text.trim().isEmpty;
    setState(() {
      _error = amount == null || amount <= 0 ? 'Enter an amount above zero.' : null;
      _whereError = missing ? 'Say what it was for' : null;
    });
    if (missing) _whereFocus.requestFocus();
    if (amount == null || _error != null || missing) return;
    final where = _where.text.trim().isEmpty ? _category : _where.text.trim();
    Navigator.pop(context);
    if (spend == null) {
      fin.addSpend(_day, where, amount, _account, category: _category);
    } else {
      fin.updateSpend('${spend!['id']}', where, amount, _account, _category, day: _day);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = spend == null ? allCategories : {...everydayCategories, _category}.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field('Amount', child: AmountField(controller: _amount, large: true)),
        Field(
          'Category',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ChoiceChips(options: categories, value: _category, onChanged: (v) => setState(() => _category = v)),
              if (_category == extrasCategory)
                const HelpText('Extras count towards your budget but aren\'t taken off an account.'),
            ],
          ),
        ),
        Field(
          'Description',
          child: TextField(
            controller: _where,
            focusNode: _whereFocus,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(hintText: 'Shop, item or service', errorText: _whereError),
          ),
        ),
        Field(
          'Paid from',
          child: AccountMenu(
            accounts: fin.accountChoices(),
            value: _account.isEmpty ? noAccount : _account,
            onChanged: (v) => setState(() => _account = v),
          ),
        ),
        Field(
          'Date',
          child: DateField(day: _day, onChanged: (v) => setState(() => _day = v)),
        ),
        FormButtons(
          error: _error,
          saveLabel: spend == null ? 'Add expense' : 'Save',
          onSave: _save,
          deleteLabel: 'Delete expense',
          onDelete: spend == null ? null : widget.onDelete,
        ),
      ],
    );
  }
}
