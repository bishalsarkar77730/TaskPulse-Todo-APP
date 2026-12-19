import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'expense_sheet.dart';
import 'form.dart';
import 'money_ui.dart';
import 'sms_debits.dart';
import 'split_sheet.dart';

class ExpensesTab extends StatefulWidget {
  const ExpensesTab(this.fin, this.month, {super.key});
  final FinanceController fin;
  final String month;

  @override
  State<ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends State<ExpensesTab> {
  final _search = TextEditingController();
  String? _category;

  List<Json> get _rows => widget.fin.db.cached(
    ('expenses', widget.month),
    () => widget.fin.spends(month: widget.month)
      ..sort((a, b) {
        final byDay = '${b['date']}'.compareTo('${a['date']}');
        return byDay != 0 ? byDay : '${a['where']}'.compareTo('${b['where']}');
      }),
  );

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _categoryOf(Json spend) => '${spend['category'] ?? 'General'}';
  static double _total(Iterable<Json> rows) => rows.fold(0, (sum, s) => sum + toDouble(s['amount']));

  bool _matches(Json spend, List<String> words) {
    if (_category != null && _categoryOf(spend) != _category) return false;
    final text = '${spend['where']} ${_categoryOf(spend)} ${spend['source']} ${amountText(spend['amount'])}';
    return words.every(text.toLowerCase().contains);
  }

  @override
  Widget build(BuildContext context) {
    final words = _search.text.toLowerCase().split(' ');
    final days = <String, List<Json>>{};
    for (final s in _rows.where((s) => _matches(s, words))) {
      days.putIfAbsent('${s['date']}', () => []).add(s);
    }
    return PageBody(
      key: const PageStorageKey('expenses'),
      children: [
        SmsDebitsSection(widget.fin),
        _header(context, days.values.expand((d) => d)),
        for (final MapEntry(key: day, value: rows) in days.entries) ...[
          _DayHeader(day, money(_total(rows)), now: widget.fin.clock()),
          LazyRows(
            count: rows.length,
            keyOf: (i) => ValueKey('${rows[i]['id']}'),
            row: (context, i) => _row(context, rows[i]),
          ),
        ],
      ],
    );
  }

  Widget _header(BuildContext context, Iterable<Json> shown) {
    if (_rows.isEmpty) {
      return EmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'No expenses in ${monthLabel(widget.month)}',
        message: 'What you spend is listed here, day by day.',
        action: SplitBillButton(widget.fin, widget.month),
      );
    }
    final present = {for (final s in _rows) _categoryOf(s), ?_category};
    final count = shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search expenses',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            spacing: 8,
            children: [
              PickChip('All', selected: _category == null, onTap: () => setState(() => _category = null)),
              for (final category in {...allCategories, ...present})
                if (present.contains(category))
                  PickChip(
                    category,
                    selected: _category == category,
                    onTap: () => setState(() => _category = category),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(
              count == 0
                  ? 'Nothing matches.'
                  : '$count ${count == 1 ? 'expense' : 'expenses'}, ${money(_total(shown))}',
              style: context.text.bodyMedium?.copyWith(color: context.colors.text2, fontFeatures: tabular),
            ),
            SplitBillButton(widget.fin, widget.month),
          ],
        ),
      ],
    );
  }

  Widget _row(BuildContext context, Json spend) {
    final fin = widget.fin, id = '${spend['id']}', source = '${spend['source'] ?? ''}';
    return Dismissible(
      key: ValueKey(id),
      direction: DismissDirection.endToStart,
      background: ColoredBox(
        color: context.colors.negative,
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 20),
            child: Icon(Icons.delete_outline, color: context.colors.onAccent),
          ),
        ),
      ),
      confirmDismiss: (_) async {
        if (fin.paymentOf(id) == null) return true;
        await deleteExpense(this.context, fin, spend);
        return false;
      },
      onDismissed: (_) => deleteExpense(this.context, fin, spend),
      child: MoneyRow(
        leading: RowGlyph(categoryIcon(_categoryOf(spend))),
        title: '${spend['where'] ?? ''}',
        details: [_categoryOf(spend), if (source.isNotEmpty && source != noAccount) source].join(' · '),
        amount: money(spend['amount']),
        onTap: () => showExpenseSheet(this.context, fin, spend: spend),
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader(this.day, this.total, {required this.now});
  final String day, total;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, date = DateTime.tryParse(day);
    final name = date == null ? 'No date' : friendlyDate(date, now: now);
    final relative = date != null && const ['Today', 'Yesterday', 'Tomorrow'].contains(name);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Semantics(header: true, child: Text(name, style: context.text.titleSmall?.copyWith(fontSize: 15))),
                if (relative)
                  Text(
                    DateFormat('EEE d MMM').format(date),
                    style: context.text.bodySmall?.copyWith(color: c.faint, fontSize: 13),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            total,
            style: context.text.titleSmall?.copyWith(color: c.text2, fontFeatures: tabular),
          ),
        ],
      ),
    );
  }
}
