import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import 'common.dart';

Widget _steadyText(Widget child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child);

class CategoryChart extends StatelessWidget {
  const CategoryChart(this.categories, {super.key});
  final Map<String, double> categories;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sorted = categories.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final named = sorted.length <= c.chart.length ? sorted : sorted.take(c.chart.length - 1).toList();
    final rest = sorted.skip(named.length).fold(0.0, (sum, e) => sum + e.value);
    final total = sorted.fold(0.0, (sum, e) => sum + e.value);
    final parts = [
      for (final (i, e) in named.indexed) (name: e.key, amount: e.value, color: c.chart[i]),
      if (rest > 0) (name: 'Everything else', amount: rest, color: c.faint),
    ];

    final ring = SizedBox.square(
      dimension: 170,
      child: ExcludeSemantics(
        child: Stack(
          alignment: Alignment.center,
          children: [
            PieChart(
              PieChartData(
                startDegreeOffset: -90,
                sectionsSpace: parts.length > 1 ? 2 : 0,
                centerSpaceRadius: 58,
                sections: [
                  for (final part in parts)
                    PieChartSectionData(value: part.amount, color: part.color, radius: 22, showTitle: false),
                ],
              ),
            ),
            SizedBox(
              width: 104,
              child: _steadyText(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Spent', style: context.text.bodySmall?.copyWith(color: c.muted)),
                    FittedBox(child: Text(money(total), style: context.text.titleMedium)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final list = Column(
      children: [
        for (final part in parts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: part.color, borderRadius: BorderRadius.circular(3)),
                    child: const SizedBox.square(dimension: 10),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    children: [
                      Text(part.name),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: money(part.amount),
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            TextSpan(
                              text: '  ${_percent(part.amount / total)}',
                              style: TextStyle(color: c.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    return _ChartCard(
      child: LayoutBuilder(
        builder: (context, size) => size.maxWidth >= 420 && !largeText(context)
            ? Row(
                spacing: 24,
                children: [
                  ring,
                  Expanded(child: list),
                ],
              )
            : Column(spacing: 14, children: [ring, list]),
      ),
    );
  }

  static String _percent(double share) => share < .01 ? '<1%' : '${(share * 100).round()}%';
}

class DailyChart extends StatelessWidget {
  const DailyChart({super.key, required this.month, required this.daily, required this.days, this.today});
  final String month;
  final Map<int, double> daily;
  final int days;
  final int? today;

  static double _step(double most) {
    final power = pow(10, (log(most / 2) / ln10).floor()).toDouble();
    return [5 * power, 2 * power, power].firstWhere((step) => most / step >= 2, orElse: () => power);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final most = daily.values.fold(0.0, max), step = most > 0 ? _step(most) : 1.0;
    final labels = context.text.bodySmall?.copyWith(color: c.muted, fontSize: 11);
    final first = DateTime.parse('$month-01'), dayName = DateFormat('EEE d MMM');
    final top = daily.entries.where((e) => e.value == most).firstOrNull;

    return _ChartCard(
      child: Semantics(
        label: top == null || most == 0
            ? 'Nothing spent'
            : 'Spending by day. Most on ${dayName.format(addDays(first, top.key - 1))}: ${money(most)}',
        child: ExcludeSemantics(
          child: _steadyText(
            SizedBox(
              height: 190,
              child: LayoutBuilder(
                builder: (context, size) => BarChart(
                  BarChartData(
                    maxY: (most / step).ceil() * step,
                    alignment: BarChartAlignment.spaceBetween,
                    borderData: FlBorderData(show: false),
                    gridData: FlGridData(
                      drawVerticalLine: false,
                      horizontalInterval: step,
                      getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1),
                    ),
                    barTouchData: BarTouchData(
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipColor: (_) => c.text,
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                          '${dayName.format(addDays(first, group.x - 1))}\n${money(rod.toY)}',
                          TextStyle(color: c.background, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(),
                      rightTitles: const AxisTitles(),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 46,
                          interval: step,
                          getTitlesWidget: (value, meta) => SideTitleWidget(
                            meta: meta,
                            space: 6,
                            child: Text(shortMoney(value), style: labels, maxLines: 1),
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 24,
                          getTitlesWidget: (value, meta) => value % 7 == 1
                              ? SideTitleWidget(
                                  meta: meta,
                                  space: 6,
                                  child: Text('${value.toInt()}', style: labels),
                                )
                              : const SizedBox(),
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var day = 1; day <= days; day++)
                        BarChartGroupData(
                          x: day,
                          barRods: [
                            BarChartRodData(
                              toY: daily[day] ?? 0,
                              width: ((size.maxWidth - 46) / days * .68).clamp(2, 14),
                              color: day == today ? c.accent : c.chart[1],
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NetWorthChart extends StatelessWidget {
  const NetWorthChart(this.months, {super.key});
  final List<(String, double)> months;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final high = months.fold(0.0, (most, m) => max(most, m.$2)), low = months.fold(0.0, (least, m) => min(least, m.$2));
    final span = high - low, step = span > 0 ? DailyChart._step(span) : 1.0;
    final labels = context.text.bodySmall?.copyWith(color: c.muted, fontSize: 11);
    final name = DateFormat('MMM'), full = DateFormat('MMM yyyy');
    DateTime date(int i) => DateTime.parse('${months[i].$1}-01');
    return Semantics(
      label: 'Net worth by month. ${full.format(date(months.length - 1))}: ${money(months.last.$2)}',
      child: ExcludeSemantics(
        child: _steadyText(
          SizedBox(
            height: 170,
            child: LayoutBuilder(
              builder: (context, size) => BarChart(
                BarChartData(
                  maxY: high > 0 ? (high / step).ceil() * step : 0,
                  minY: low < 0 ? (low / step).floor() * step : 0,
                  alignment: BarChartAlignment.spaceAround,
                  borderData: FlBorderData(show: false),
                  gridData: FlGridData(
                    drawVerticalLine: false,
                    horizontalInterval: step,
                    getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => c.text,
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                        '${full.format(date(group.x))}\n${money(rod.toY)}',
                        TextStyle(color: c.background, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 46,
                        interval: step,
                        getTitlesWidget: (value, meta) => SideTitleWidget(
                          meta: meta,
                          space: 6,
                          child: Text(shortMoney(value), style: labels, maxLines: 1),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        getTitlesWidget: (value, meta) => SideTitleWidget(
                          meta: meta,
                          space: 6,
                          child: Text(name.format(date(value.toInt())), style: labels),
                        ),
                      ),
                    ),
                  ),
                  barGroups: [
                    for (final (i, (_, value)) in months.indexed)
                      BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(
                            toY: value,
                            width: ((size.maxWidth - 46) / months.length * .5).clamp(4, 22),
                            color: i == months.length - 1 ? c.accent : (value < 0 ? c.negative : c.chart[1]),
                            borderRadius: BorderRadius.vertical(
                              top: value >= 0 ? const Radius.circular(3) : Radius.zero,
                              bottom: value < 0 ? const Radius.circular(3) : Radius.zero,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );
}
