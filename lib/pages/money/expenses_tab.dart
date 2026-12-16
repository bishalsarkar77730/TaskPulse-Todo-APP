/// Every expense of the month, by day.
library;

import 'package:flutter/material.dart';

import '../../controllers/finance.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/refresh.dart';
import '../../widgets/widgets.dart';
import 'common.dart';
import 'expense_sheet.dart';
import 'form.dart';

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
  late List<Json> _rows = _load();

  List<Json> _load() => widget.fin.spends(month: widget.month)
    ..sort((a, b) {
      final byDay = '${b['date']}'.compareTo('${a['date']}');
      return byDay != 0 ? byDay : '${a['where']}'.compareTo('${b['where']}');
    });

  // The page rebuilds when any data changes; typing only redraws this tab.
  @override
  void didUpdateWidget(ExpensesTab old) {
    super.didUpdateWidget(old);
    _rows = _load();
  }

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
    final keys = days.keys.toList();
    return LayoutBuilder(builder: (context, size) {
      final side = ((size.maxWidth - 720) / 2).clamp(0.0, double.infinity);
      return PullToRefresh(
          child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        key: const PageStorageKey('expenses'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: pagePadding + EdgeInsets.symmetric(horizontal: side),
        itemCount: keys.length + 1,
        itemBuilder: (context, i) =>
            i == 0 ? _header(context, days.values.expand((d) => d)) : _day(context, keys[i - 1], days[keys[i - 1]]!),
      ));
    });
  }

  Widget _header(BuildContext context, Iterable<Json> shown) {
    if (_rows.isEmpty) {
      return EmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'No expenses in ${monthLabel(widget.month)}',
        message: 'What you spend is listed here, day by day.',
      );
    }
    final present = {for (final s in _rows) _categoryOf(s), ?_category};
    final count = shown.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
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
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(spacing: 8, children: [
          PickChip('All', selected: _category == null, onTap: () => setState(() => _category = null)),
          for (final category in {...allCategories, ...present})
            if (present.contains(category))
              PickChip(category, selected: _category == category, onTap: () => setState(() => _category = category)),
        ]),
      ),
      const SizedBox(height: 4),
      Text(
        count == 0 ? 'Nothing matches.' : '$count ${count == 1 ? 'expense' : 'expenses'}, ${money(_total(shown))}',
        style: context.text.bodySmall?.copyWith(color: context.colors.muted),
      ),
    ]);
  }

  Widget _day(BuildContext context, String day, List<Json> rows) {
    final date = DateTime.tryParse(day);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MoneySection(
        date == null ? 'No date' : friendlyDate(date, now: widget.fin.clock()),
        total: money(_total(rows)),
      ),
      RowGroup(children: [for (final s in rows) _row(context, s)]),
    ]);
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
            child: Icon(Icons.delete_outline, color: context.colors.surface),
          ),
        ),
      ),
      confirmDismiss: (_) async {
        if (fin.paymentOf(id) == null) return true;
        await deleteExpense(this.context, fin, spend); // asks first
        return false;
      },
      onDismissed: (_) => deleteExpense(this.context, fin, spend),
      child: MoneyRow(
        title: '${spend['where'] ?? ''}',
        details: [_categoryOf(spend), if (source.isNotEmpty && source != noAccount) source].join(' · '),
        amount: money(spend['amount']),
        onTap: () => showExpenseSheet(this.context, fin, spend: spend),
      ),
    );
  }
}
