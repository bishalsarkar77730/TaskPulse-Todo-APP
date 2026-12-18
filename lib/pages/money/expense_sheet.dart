import 'package:flutter/material.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'emi_fields.dart';
import 'form.dart';
import 'saved_notes_row.dart';
import 'split_sheet.dart';

Future<void> showExpenseSheet(
  BuildContext context,
  FinanceController fin, {
  Json? spend,
  String? month,
  Json? draft,
  VoidCallback? onSaved,
}) => showFormSheet<void>(
  context,
  title: spend == null ? 'Add expense' : 'Edit expense',
  builder: (_) => [
    ExpenseForm(
      fin,
      spend: spend,
      month: month,
      draft: draft,
      onSaved: onSaved,
      onDelete: () => deleteExpense(context, fin, spend!),
    ),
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
  const ExpenseForm(this.fin, {super.key, this.spend, this.month, this.draft, this.onSaved, required this.onDelete});
  final FinanceController fin;
  final Json? spend, draft;
  final VoidCallback? onSaved;
  final String? month;
  final VoidCallback onDelete;

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  late final fin = widget.fin;
  late final spend = widget.spend;
  late final _seed = spend ?? widget.draft;
  late final _amount = TextEditingController(text: amountText(_seed?['amount']))..addListener(_amountChanged);
  late final _where = TextEditingController(text: '${_seed?['where'] ?? ''}');
  late String _category = '${_seed?['category'] ?? 'General'}';
  late String _account = spend != null
      ? '${spend!['source'] ?? ''}'
      : widget.draft?['source'] as String? ?? fin.defaultAccount();
  late String _day = '${_seed?['date'] ?? _firstDay()}';
  String? _error, _whereError;
  final _whereFocus = FocusNode();
  final _emi = EmiInput();

  bool get _canEmi =>
      _category != extrasCategory &&
      fin.kindOf(_account) == 'card' &&
      (spend == null || (fin.canConvertToEmi(spend!) && _account == spend!['source']));

  bool get _onEmi => _canEmi && _emi.on;

  void _amountChanged() => setState(() {});

  String? _overLimit() {
    if (_category == extrasCategory) return null;
    final over = fin.cardOverBy(_account, parseAmount(_amount.text) ?? 0, replacing: spend);
    if (over <= 0) return null;
    final card = _account.toLowerCase().endsWith('card') ? _account : '$_account card';
    return 'This goes over the $card limit by ${money(over)}.';
  }

  String _firstDay() =>
      widget.month == null || widget.month == fin.currentMonth ? dateKey(fin.clock()) : '${widget.month}-01';

  @override
  void dispose() {
    _amount.dispose();
    _where.dispose();
    _whereFocus.dispose();
    _emi.dispose();
    super.dispose();
  }

  void _save() {
    final amount = parseAmount(_amount.text);
    final missing = _category == 'General' && _where.text.trim().isEmpty;
    setState(() {
      _error = amount == null || amount <= 0 ? 'Enter an amount above zero.' : (_onEmi ? _emi.problem : null);
      _whereError = missing ? 'Say what it was for' : null;
    });
    if (missing) _whereFocus.requestFocus();
    if (amount == null || _error != null || missing) return;
    final where = _where.text.trim().isEmpty ? _category : _where.text.trim();
    Navigator.pop(context);
    final emi = _onEmi, months = _emi.months ?? 1, rate = _emi.yearly ?? 0, fee = _emi.charge ?? 0;
    if (spend == null) {
      if (emi) {
        fin.addCardEmi(_day, where, amount, _account, category: _category, months: months, rate: rate, fee: fee);
      } else {
        fin.addSpend(_day, where, amount, _account, category: _category);
      }
      widget.onSaved?.call();
    } else {
      final id = '${spend!['id']}';
      fin.updateSpend(id, where, amount, _account, _category, day: _day);
      if (emi) fin.convertToEmi(id, months: months, rate: rate, fee: fee);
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _where,
                focusNode: _whereFocus,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(hintText: 'Shop, item or service', errorText: _whereError),
              ),
              SavedNotesRow(db: fin.db, controller: _where),
            ],
          ),
        ),
        Field(
          'Paid from',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AccountMenu(
                accounts: fin.accountChoices(),
                value: _account.isEmpty ? noAccount : _account,
                onChanged: (v) => setState(() => _account = v),
              ),
              if (_overLimit() case final warning?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(warning, style: context.text.bodySmall?.copyWith(color: context.colors.warning)),
                ),
              if (spend?['emi_id'] != null && '${spend!['emi_id']}'.isNotEmpty)
                const HelpText('Paid in monthly EMIs. You can follow them in Loans.'),
            ],
          ),
        ),
        if (_canEmi) EmiFields(input: _emi, amount: parseAmount(_amount.text), onChanged: () => setState(() {})),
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
        if (spend == null && widget.draft == null) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () {
              final navigator = Navigator.of(context), amount = parseAmount(_amount.text);
              navigator.pop();
              showSplitSheet(navigator.context, fin, month: widget.month, amount: amount);
            },
            icon: const Icon(Icons.call_split, size: 18),
            label: const Text('Split a bill'),
          ),
        ],
      ],
    );
  }
}
