import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../widgets/widgets.dart';
import 'common.dart';

typedef Values = Map<String, dynamic>;

sealed class FormItem {
  const FormItem(this.key, this.label, this.value, {this.help, this.visible});
  final String key, label;
  final Object? value;
  final String? help;
  final bool Function(Values values)? visible;
}

class TextItem extends FormItem {
  const TextItem(super.key, super.label, super.value, {this.hint});
  final String? hint;
}

class AmountItem extends FormItem {
  const AmountItem(
    super.key,
    super.label,
    super.value, {
    this.negative = false,
    this.quick = const [],
    super.help,
    super.visible,
  });
  final bool negative;
  final List<(String, double)> quick;
}

class NumberItem extends FormItem {
  const NumberItem(super.key, super.label, super.value, {this.least = 0, this.most = 1000, super.help, super.visible});
  final int least, most;
}

class ChoiceItem extends FormItem {
  const ChoiceItem(super.key, super.label, super.value, this.options, {this.labelOf, super.visible});
  final List<String> options;
  final String Function(String option)? labelOf;
}

class AccountItem extends FormItem {
  const AccountItem(super.key, super.label, super.value, this.accounts, {super.help});
  final List<String> accounts;
}

class DateItem extends FormItem {
  const DateItem(super.key, super.label, super.value, {super.visible});
}

class SwitchItem extends FormItem {
  const SwitchItem(super.key, super.label, bool super.value, {super.help, super.visible});
}

Future<void> showMoneyForm(
  BuildContext context, {
  required String title,
  required List<FormItem> items,
  String? Function(Values values)? validate,
  required void Function(Values values) onSave,
  String saveLabel = 'Save',
  String? deleteLabel,
  VoidCallback? onDelete,
}) => showFormSheet<void>(
  context,
  title: title,
  builder: (_) => [
    MoneyForm(
      items: items,
      validate: validate,
      onSave: onSave,
      saveLabel: saveLabel,
      deleteLabel: deleteLabel,
      onDelete: onDelete,
    ),
  ],
);

class MoneyForm extends StatefulWidget {
  const MoneyForm({
    super.key,
    required this.items,
    this.validate,
    required this.onSave,
    this.saveLabel = 'Save',
    this.deleteLabel,
    this.onDelete,
  });
  final List<FormItem> items;
  final String? Function(Values values)? validate;
  final void Function(Values values) onSave;
  final String saveLabel;
  final String? deleteLabel;
  final VoidCallback? onDelete;

  @override
  State<MoneyForm> createState() => _MoneyFormState();
}

class _MoneyFormState extends State<MoneyForm> {
  late final Values _values = {for (final item in widget.items) item.key: item.value};
  late final _texts = {
    for (final item in widget.items)
      if (item is TextItem || item is AmountItem || item is NumberItem)
        item.key: TextEditingController(text: item is AmountItem ? amountText(item.value) : '${item.value ?? ''}'),
  };
  String? _error;

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }

  Iterable<FormItem> get _shown => widget.items.where((item) => item.visible?.call(_values) ?? true);

  String? _read() {
    for (final item in _shown) {
      final text = _texts[item.key]?.text.trim() ?? '';
      switch (item) {
        case TextItem():
          _values[item.key] = text;
        case AmountItem():
          final amount = text.isEmpty ? 0.0 : parseAmount(text);
          if (amount == null || (amount < 0 && !item.negative)) {
            return '${item.label}: enter a number such as 1,234.50.';
          }
          _values[item.key] = amount;
        case NumberItem():
          final number = text.isEmpty ? 0 : int.tryParse(text);
          if (number == null || number < item.least || number > item.most) {
            return '${item.label}: enter a number from ${item.least} to ${item.most}.';
          }
          _values[item.key] = number;
        case ChoiceItem() || AccountItem() || DateItem() || SwitchItem():
      }
    }
    return widget.validate?.call(_values);
  }

  void _save() {
    final error = _read();
    if (error != null) return setState(() => _error = error);
    Navigator.pop(context);
    widget.onSave(_values);
  }

  Widget _input(FormItem item) {
    void change(String value) => setState(() => _values[item.key] = value);
    final text = _texts[item.key], value = '${_values[item.key] ?? ''}';
    return switch (item) {
      TextItem() => TextField(
        controller: text,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(hintText: item.hint),
      ),
      AmountItem(quick: []) => AmountField(controller: text!, negative: item.negative),
      AmountItem() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final (label, amount) in item.quick)
                PickChip(
                  label,
                  selected: parseAmount(text!.text) == amount,
                  onTap: () => setState(() => text.text = amountText(amount)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          AmountField(controller: text!, negative: item.negative),
        ],
      ),
      NumberItem() => TextField(
        controller: text,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      ),
      ChoiceItem() => ChoiceChips(options: item.options, labelOf: item.labelOf, value: value, onChanged: change),
      AccountItem() => AccountMenu(accounts: item.accounts, value: value, onChanged: change),
      DateItem() => DateField(day: value, onChanged: change),
      SwitchItem() => const SizedBox(),
    };
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final item in _shown)
        if (item is SwitchItem)
          Padding(
            key: ValueKey(item.key),
            padding: const EdgeInsets.only(bottom: 8),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.label),
              subtitle: item.help == null ? null : Text(item.help!),
              value: _values[item.key] == true,
              onChanged: (on) => setState(() => _values[item.key] = on),
            ),
          )
        else
          Field(
            item.label,
            key: ValueKey(item.key),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [_input(item), if (item.help != null) HelpText(item.help!)],
            ),
          ),
      FormButtons(
        error: _error,
        saveLabel: widget.saveLabel,
        onSave: _save,
        deleteLabel: widget.deleteLabel,
        onDelete: widget.onDelete,
      ),
    ],
  );
}

class HelpText extends StatelessWidget {
  const HelpText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(text, style: context.text.bodySmall?.copyWith(color: context.colors.faint)),
  );
}

class FormButtons extends StatelessWidget {
  const FormButtons({
    super.key,
    this.error,
    this.saveLabel = 'Save',
    required this.onSave,
    this.deleteLabel,
    this.onDelete,
  });
  final String? error, deleteLabel;
  final String saveLabel;
  final VoidCallback onSave;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Semantics(
            liveRegion: true,
            child: Text(error!, style: TextStyle(color: context.colors.negative)),
          ),
        ),
      FilledButton(onPressed: onSave, child: Text(saveLabel)),
      if (onDelete != null) ...[
        const SizedBox(height: 8),
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            onDelete!();
          },
          style: TextButton.styleFrom(foregroundColor: context.colors.negative, minimumSize: const Size(0, 46)),
          child: Text(deleteLabel ?? 'Delete'),
        ),
      ],
    ],
  );
}

class AmountField extends StatelessWidget {
  const AmountField({super.key, required this.controller, this.negative = false, this.large = false});
  final TextEditingController controller;
  final bool negative;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final style = large
        ? context.text.headlineMedium?.copyWith(fontSize: 28, letterSpacing: -0.6, fontFeatures: tabular)
        : context.text.bodyLarge?.copyWith(fontFeatures: tabular);
    return TextField(
      controller: controller,
      autofocus: large && controller.text.isEmpty,
      style: style,
      keyboardType: TextInputType.numberWithOptions(decimal: true, signed: negative),
      textInputAction: TextInputAction.next,
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(negative ? r'[\d.,-]' : r'[\d.,]'))],
      decoration: InputDecoration(
        hintText: '0',
        hintStyle: style?.copyWith(color: context.colors.faint),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 14, right: 6),
          child: Text(currencySymbol.trim(), style: style?.copyWith(color: context.colors.muted)),
        ),
        prefixIconConstraints: const BoxConstraints(),
      ),
    );
  }
}

class ChoiceChips extends StatelessWidget {
  const ChoiceChips({super.key, required this.options, required this.value, required this.onChanged, this.labelOf});
  final List<String> options;
  final String value;
  final ValueChanged<String> onChanged;
  final String Function(String option)? labelOf;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final option in options)
        PickChip(labelOf?.call(option) ?? option, selected: option == value, onTap: () => onChanged(option)),
    ],
  );
}

class PickChip extends StatelessWidget {
  const PickChip(this.label, {super.key, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label),
    labelStyle: context.text.bodySmall?.copyWith(color: context.colors.text),
    selected: selected,
    side: BorderSide(color: selected ? context.colors.accent : context.colors.line),
    onSelected: (_) => onTap(),
  );
}

class AccountMenu extends StatelessWidget {
  const AccountMenu({super.key, required this.accounts, required this.value, required this.onChanged});
  final List<String> accounts;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    style: context.text.bodyLarge,
    itemHeight: null,
    items: [
      for (final account in {...accounts, value})
        DropdownMenuItem(
          value: account,
          child: Text(account == noAccount ? 'No account' : account, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (value) => onChanged(value!),
  );
}

class DateField extends StatelessWidget {
  const DateField({super.key, required this.day, required this.onChanged});
  final String day;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse(day) ?? dateOnly(DateTime.now());
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        backgroundColor: context.colors.glass2,
        alignment: Alignment.centerLeft,
        minimumSize: const Size(double.infinity, 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
      icon: Icon(Icons.event, size: 18, color: context.colors.muted),
      label: Text(friendlyDate(date)),
      onPressed: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        );
        if (picked != null) onChanged(dateKey(picked));
      },
    );
  }
}
