/// Small pieces shared by the money tabs.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';

const accountKindLabels = {'bank': 'Bank account', 'cash': 'Cash', 'card': 'Card', 'investment': 'Investment'};

String monthLabel(String month) => DateFormat('MMMM yyyy').format(DateTime.parse('$month-01'));

/// "5 Dec" for a stored date; whatever was stored if it isn't one.
String shortDate(Object? day) {
  final date = DateTime.tryParse('${day ?? ''}');
  if (date == null) return '${day ?? ''}';
  return DateFormat(date.year == DateTime.now().year ? 'd MMM' : 'd MMM yyyy').format(date);
}

/// For chart labels: `₹12.4k`.
String shortMoney(double value) {
  final (number, unit) = switch (value.abs()) {
    >= 1000000 => (value / 1000000, 'm'),
    >= 1000 => (value / 1000, 'k'),
    _ => (value, ''),
  };
  return '$currencySymbol${NumberFormat('0.#', 'en_US').format(number)}$unit';
}

/// Reads an amount as people type it: "1,234.50", "1,00,000", "₹ 50", and
/// "12,5" from keyboards that have a comma for the decimals. Null if it isn't one.
double? parseAmount(String text) {
  var digits = text.replaceAll(currencySymbol.trim(), '').replaceAll(RegExp(r'\s'), '');
  final decimalComma = RegExp(r'^-?\d*,\d{1,2}$').hasMatch(digits) || RegExp(r'^-?[\d.]*\.\d{3},\d+$').hasMatch(digits);
  digits = decimalComma ? digits.replaceAll('.', '').replaceAll(',', '.') : digits.replaceAll(',', '');
  if (!RegExp(r'^-?(\d+\.?\d*|\.\d+)$').hasMatch(digits)) return null;
  return (double.parse(digits) * 100).roundToDouble() / 100;
}

/// An amount as the start of an edit; nothing for zero.
String amountText(Object? value) {
  final amount = toDouble(value);
  if (amount == 0) return '';
  return amount.toStringAsFixed(amount == amount.roundToDouble() ? 0 : 2);
}

/// Records are stored in no particular order.
List<Json> byName(List<Json> records, String field) =>
    records..sort((a, b) => '${a[field]}'.toLowerCase().compareTo('${b[field]}'.toLowerCase()));

/// The phone's font is so large that amounts need a line of their own.
bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 14;

/// Name and details on the left, an amount on the right, or below when the
/// font is large.
class MoneyRow extends StatelessWidget {
  const MoneyRow({
    super.key,
    required this.title,
    this.details = '',
    this.amount,
    this.amountColor,
    this.tag,
    this.leading,
    this.actions = const [],
    this.below,
    this.onTap,
  });

  final String title, details;
  final String? amount;
  final Color? amountColor;
  final Widget? tag, leading, below;

  /// Buttons under the text, e.g. the status.
  final List<Widget> actions;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final value = amount == null
        ? null
        : Text(amount!,
            style: context.text.titleSmall
                ?.copyWith(color: amountColor, fontFeatures: const [FontFeature.tabularFigures()]));
    final beside = largeText(context) ? null : value, under = largeText(context) ? value : null;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 11, 14, actions.isEmpty || largeText(context) ? 11 : 3),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(title, style: context.text.bodyLarge?.copyWith(fontSize: 15)),
                  ?tag,
                ]),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(details, style: context.text.bodySmall?.copyWith(color: context.colors.muted)),
                ],
                if (under != null) ...[const SizedBox(height: 4), under],
              ]),
            ),
            if (beside != null) ...[const SizedBox(width: 12), beside],
          ]),
          if (below != null) ...[const SizedBox(height: 8), below!],
          if (actions.isNotEmpty) Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
        ]),
      ),
    );
  }
}

String statusLabel(String status) => status == 'N/A' || status == 'Not Applicable' ? 'Not applicable' : status;

/// The month's status of a bill, loan and so on; tap to change it.
class StatusMenu extends StatelessWidget {
  const StatusMenu({super.key, required this.status, required this.options, required this.onChanged});
  final String status;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = switch (status) {
      paid || returned => c.positive,
      pending => c.warning,
      'Partial' => c.accent,
      _ => c.muted,
    };
    return PopupMenuButton<String>(
      tooltip: 'Change status',
      initialValue: status,
      onSelected: (value) {
        if (value != status) onChanged(value);
      },
      itemBuilder: (_) => [
        for (final option in {...options, status}) PopupMenuItem(value: option, child: Text(statusLabel(option))),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 4, 5, 4),
            decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(6)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text(statusLabel(status),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
              ),
              const SizedBox(width: 2),
              Icon(Icons.arrow_drop_down, size: 18, color: c.muted),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A thin bar for how much of something is used or done.
class UsageBar extends StatelessWidget {
  const UsageBar(this.ratio, {super.key, this.color});
  final double ratio;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
      child: LinearProgressIndicator(value: ratio.clamp(0, 1), color: color ?? context.colors.chart[1]));
}

/// Rows, or a plain line saying there are none.
class RowsOr extends StatelessWidget {
  const RowsOr(this.empty, this.rows, {super.key});
  final String empty;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => rows.isNotEmpty
      ? RowGroup(children: rows)
      : Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(empty, style: TextStyle(color: context.colors.muted)),
          ),
        );
}

/// A section title with a total or a button beside it, or below it when the
/// font is large.
class MoneySection extends StatelessWidget {
  const MoneySection(this.title, {super.key, this.total, this.action});
  final String title;
  final String? total;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final trailing = total == null
        ? action
        : Text(total!, style: context.text.titleSmall?.copyWith(color: context.colors.muted));
    if (!largeText(context) || trailing == null) return SectionTitle(title, trailing: trailing);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(title),
      Padding(padding: const EdgeInsets.only(bottom: 8), child: trailing),
    ]);
  }
}

/// A quiet button beside a section title.
class SectionAction extends StatelessWidget {
  const SectionAction(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) =>
      TextButton.icon(onPressed: onPressed, icon: const Icon(Icons.add, size: 18), label: Text(label));
}

/// Small print under a list.
class Note extends StatelessWidget {
  const Note(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(text, style: context.text.bodySmall?.copyWith(color: context.colors.faint)),
      );
}
