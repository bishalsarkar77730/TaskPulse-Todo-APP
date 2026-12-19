import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';

const accountKindLabels = {'bank': 'Bank account', 'cash': 'Cash', 'card': 'Credit card', 'investment': 'Investment'};

String ordinal(int day) {
  final suffix = day % 100 >= 11 && day % 100 <= 13
      ? 'th'
      : switch (day % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$day$suffix';
}

String cardBalance(Object? balance) {
  final amount = toDouble(balance);
  return amount > 0 ? '${money(amount)} credit' : '${money(-amount)} owed';
}

String monthLabel(String month) => DateFormat('MMMM yyyy').format(DateTime.parse('$month-01'));

String shortDate(Object? day) {
  final date = DateTime.tryParse('${day ?? ''}');
  if (date == null) return '${day ?? ''}';
  return DateFormat(date.year == DateTime.now().year ? 'd MMM' : 'd MMM yyyy').format(date);
}

String shortMoney(double value) {
  final (number, unit) = switch (value.abs()) {
    >= 1000000 => (value / 1000000, 'm'),
    >= 1000 => (value / 1000, 'k'),
    _ => (value, ''),
  };
  return '$currencySymbol${NumberFormat('0.#', 'en_US').format(number)}$unit';
}

double? parseAmount(String text) {
  var digits = text.replaceAll(currencySymbol.trim(), '').replaceAll(RegExp(r'\s'), '');
  final decimalComma = RegExp(r'^-?\d*,\d{1,2}$').hasMatch(digits) || RegExp(r'^-?[\d.]*\.\d{3},\d+$').hasMatch(digits);
  digits = decimalComma ? digits.replaceAll('.', '').replaceAll(',', '.') : digits.replaceAll(',', '');
  if (!RegExp(r'^-?(\d+\.?\d*|\.\d+)$').hasMatch(digits)) return null;
  return (double.parse(digits) * 100).roundToDouble() / 100;
}

String amountText(Object? value) {
  final amount = toDouble(value);
  if (amount == 0) return '';
  return amount.toStringAsFixed(amount == amount.roundToDouble() ? 0 : 2);
}

List<Json> byName(List<Json> records, String field) =>
    records..sort((a, b) => '${a[field]}'.toLowerCase().compareTo('${b[field]}'.toLowerCase()));

bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 14;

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
    this.muted = false,
    this.quietAmount = false,
  });

  final String title, details;
  final String? amount;
  final Color? amountColor;
  final Widget? tag, leading, below;
  final List<Widget> actions;
  final VoidCallback? onTap;
  final bool muted, quietAmount;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, large = largeText(context);
    final value = amount == null
        ? null
        : Text(
            amount!,
            style: quietAmount
                ? context.text.bodyMedium?.copyWith(fontSize: 14, color: amountColor ?? c.faint)
                : context.text.titleSmall?.copyWith(
                    fontSize: 15,
                    color: amountColor ?? (muted ? c.text2 : null),
                    fontFeatures: tabular,
                  ),
          );
    final side = !large && actions.length == 1 && value != null;
    final bottom = side ? const <Widget>[] : actions;
    final beside = large
        ? null
        : side
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(padding: const EdgeInsets.only(top: 1), child: value),
              actions.single,
            ],
          )
        : value;
    final under = large ? value : null;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, actions.isEmpty ? 12 : 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                crossAxisAlignment: side ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 14)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              title,
                              style: context.text.bodyLarge?.copyWith(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w500,
                                color: muted ? c.text2 : null,
                              ),
                            ),
                            ?tag,
                          ],
                        ),
                        if (details.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(details, style: context.text.bodySmall?.copyWith(color: c.text2, fontSize: 13)),
                        ],
                        if (under != null) ...[const SizedBox(height: 4), under],
                      ],
                    ),
                  ),
                  if (beside != null) ...[const SizedBox(width: 16), beside],
                ],
              ),
              if (below != null) ...[SizedBox(height: side ? 4 : 10), below!, if (side) const SizedBox(height: 8)],
              if (bottom.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: bottom,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String statusLabel(String status) => status == 'N/A' || status == 'Not Applicable' ? 'Not applicable' : status;

class StatusMenu extends StatelessWidget {
  const StatusMenu({super.key, required this.status, required this.options, required this.onChanged});
  final String status;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (color, fill, icon) = switch (status) {
      paid || returned => (c.positive, c.positiveSoft, Icons.check_circle_outline),
      pending => (c.warning, c.warningSoft, Icons.schedule),
      'Partial' => (c.info, c.infoSoft, Icons.timelapse),
      _ => (c.text2, c.fill, Icons.remove_circle_outline),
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
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 5, 4, 5),
            decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(Radii.pill)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    statusLabel(status),
                    style: context.text.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: color),
                  ),
                ),
                const SizedBox(width: 1),
                Icon(Icons.expand_more, size: 16, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class UsageBar extends StatelessWidget {
  const UsageBar(this.ratio, {super.key, this.color});
  final double ratio;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: ratio.clamp(0, 1),
        minHeight: 4,
        color: color ?? context.colors.faint,
        backgroundColor: context.colors.stroke,
      ),
    ),
  );
}

Widget rowsOr(BuildContext context, String empty, List<Json> records, Widget Function(Json record) row) =>
    records.isNotEmpty
    ? LazyRows(count: records.length, keyOf: (i) => ValueKey(records[i]['id'] ?? i), row: (_, i) => row(records[i]))
    : EmptyLine(empty);

class EmptyLine extends StatelessWidget {
  const EmptyLine(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: c.strokeStrong),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Text(text, style: context.text.bodyMedium?.copyWith(color: c.text2)),
      ),
    );
  }
}

class MoneySection extends StatelessWidget {
  const MoneySection(this.title, {super.key, this.total, this.action});
  final String title;
  final String? total;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final trailing = total == null
        ? action
        : Text(
            total!,
            style: context.text.titleSmall?.copyWith(color: context.colors.text2, fontFeatures: tabular),
          );
    if (!largeText(context) || trailing == null) return SectionTitle(title, trailing: trailing);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title),
        Padding(padding: const EdgeInsets.only(bottom: 8), child: trailing),
      ],
    );
  }
}

class SectionAction extends StatelessWidget {
  const SectionAction(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onPressed,
    style: TextButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 10)),
    icon: const Icon(Icons.add, size: 18),
    label: Text(label),
  );
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
    child: Text(text, style: context.text.bodySmall?.copyWith(color: context.colors.faint, fontSize: 13)),
  );
}
