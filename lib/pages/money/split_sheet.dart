import 'package:flutter/material.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'form.dart';

class SplitBillButton extends StatelessWidget {
  const SplitBillButton(this.fin, this.month, {super.key});
  final FinanceController fin;
  final String month;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => showSplitSheet(context, fin, month: month),
    style: TextButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 10)),
    icon: const Icon(Icons.call_split, size: 18),
    label: const Text('Split a bill'),
  );
}

Future<void> showSplitSheet(BuildContext context, FinanceController fin, {String? month, double? amount}) =>
    showFormSheet<void>(
      context,
      title: 'Split a bill',
      builder: (_) => [SplitForm(fin, month: month, amount: amount)],
    );

class SplitForm extends StatefulWidget {
  const SplitForm(this.fin, {super.key, this.month, this.amount});
  final FinanceController fin;
  final String? month;
  final double? amount;

  @override
  State<SplitForm> createState() => _SplitFormState();
}

class _SplitFormState extends State<SplitForm> {
  late final fin = widget.fin;
  late final _title = TextEditingController();
  late final _total = TextEditingController(text: amountText(widget.amount))..addListener(_changed);
  final _person = TextEditingController();
  final _people = <String>[];
  final _shares = <String, TextEditingController>{};
  late String _account = fin.defaultAccount();
  late String _category = 'Food';
  late String _day = widget.month == null || widget.month == fin.currentMonth
      ? dateKey(fin.clock())
      : '${widget.month}-01';
  bool _equal = true;
  String? _error;

  void _changed() => setState(() {});

  @override
  void dispose() {
    for (final c in [_title, _total, _person, ..._shares.values]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _totalAmount => parseAmount(_total.text) ?? 0;

  Map<String, double> get _friendShares {
    if (_equal) {
      final each = (_totalAmount / (_people.length + 1) * 100).floorToDouble() / 100;
      return {for (final p in _people) p: each};
    }
    return {for (final p in _people) p: parseAmount(_shares[p]!.text) ?? 0};
  }

  double get _mine => ((_totalAmount - _friendShares.values.fold(0.0, (a, b) => a + b)) * 100).roundToDouble() / 100;

  void _add(String name) {
    name = name.trim();
    if (name.isEmpty || _people.any((p) => p.toLowerCase() == name.toLowerCase())) return;
    setState(() {
      _people.add(name);
      _shares[name] = TextEditingController()..addListener(_changed);
      _person.clear();
    });
  }

  void _remove(String name) => setState(() {
    _people.remove(name);
    _shares.remove(name)?.dispose();
  });

  void _save() {
    String? problem;
    if (_title.text.trim().isEmpty) {
      problem = 'Give the bill a name.';
    } else if (_totalAmount <= 0) {
      problem = 'Enter an amount above zero.';
    } else if (_people.isEmpty) {
      problem = 'Add at least one person to split with.';
    } else if (_mine < 0) {
      problem = 'The shares add up to more than the total.';
    } else if (_friendShares.values.any((share) => share <= 0)) {
      problem = 'Every share must be above zero.';
    }
    if (problem != null) return setState(() => _error = problem);
    Navigator.pop(context);
    fin.splitBill(_day, _title.text, _account, _category, _mine, _friendShares);
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = fin.givenNames().where((n) => !_people.contains(n)).take(8).toList();
    final shares = _friendShares;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          'What was it',
          child: TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'Dinner, trip, groceries'),
          ),
        ),
        Field('Total amount', child: AmountField(controller: _total)),
        Field(
          'People',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _person,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(hintText: 'Name'),
                      onSubmitted: _add,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Add person',
                    icon: const Icon(Icons.person_add_alt),
                    onPressed: () => _add(_person.text),
                  ),
                ],
              ),
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final name in suggestions) ActionChip(label: Text(name), onPressed: () => _add(name)),
                  ],
                ),
              ],
              if (_people.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final name in _people)
                      InputChip(
                        label: Text(name),
                        onDeleted: () => _remove(name),
                        deleteButtonTooltipMessage: 'Remove',
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Split equally'),
          subtitle: const Text('You are included.'),
          value: _equal,
          onChanged: (on) => setState(() => _equal = on),
        ),
        if (!_equal)
          for (final name in _people)
            Field(
              '$name\'s share',
              key: ValueKey('share $name'),
              child: AmountField(controller: _shares[name]!),
            ),
        if (_people.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              [
                'Your share ${money(_mine)}',
                if (_equal) '${money(shares.values.first)} each for the others',
              ].join(' · '),
              style: context.text.bodyMedium?.copyWith(
                color: _mine < 0 ? context.colors.negative : context.colors.muted,
              ),
            ),
          ),
        Field(
          'Category',
          child: ChoiceChips(
            options: everydayCategories,
            value: _category,
            onChanged: (v) => setState(() => _category = v),
          ),
        ),
        Field(
          'Paid from',
          child: AccountMenu(
            accounts: fin.accountChoices(),
            value: _account,
            onChanged: (v) => setState(() => _account = v),
          ),
        ),
        Field(
          'Date',
          child: DateField(day: _day, onChanged: (v) => setState(() => _day = v)),
        ),
        const HelpText(
          'Your share becomes an expense. Each person\'s share goes to Loans & lending as money owed to you.',
        ),
        const SizedBox(height: 14),
        FormButtons(error: _error, saveLabel: 'Split', onSave: _save),
      ],
    );
  }
}
