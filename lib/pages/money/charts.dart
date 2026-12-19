import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import 'common.dart';
import 'money_ui.dart';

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
    final parts = <SplitPart>[
      for (final (i, e) in named.indexed) (label: e.key, amount: e.value, color: c.chart[i]),
      if (rest > 0) (label: 'Everything else', amount: rest, color: c.faint),
    ];
    return _ChartCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SplitBar(parts, height: 10),
          const SizedBox(height: 10),
          for (final part in parts)
            LegendRow(
              color: part.color,
              label: part.label,
              amount: money(part.amount),
              share: _percent(part.amount / total),
            ),
        ],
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
    final labels = context.text.bodySmall?.copyWith(color: c.faint, fontSize: 11, fontFeatures: tabular);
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
              height: 168,
              child: LayoutBuilder(
                builder: (context, size) => BarChart(
                  BarChartData(
                    maxY: (most / step).ceil() * step,
                    alignment: BarChartAlignment.spaceBetween,
                    borderData: FlBorderData(show: false),
                    gridData: FlGridData(
                      drawVerticalLine: false,
                      horizontalInterval: step,
                      getDrawingHorizontalLine: (_) => FlLine(color: c.stroke, strokeWidth: 1, dashArray: const [2, 4]),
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
                          reservedSize: 42,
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
                          getTitlesWidget: (value, meta) {
                            final day = value.toInt(), isToday = day == today;
                            final tick = day % 7 == 1 && (today == null || (day - today!).abs() > 2);
                            if (!tick && !isToday) return const SizedBox();
                            return SideTitleWidget(
                              meta: meta,
                              space: 6,
                              child: Text(
                                '$day',
                                style: isToday
                                    ? labels?.copyWith(color: c.accentText, fontWeight: FontWeight.w700)
                                    : labels,
                              ),
                            );
                          },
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
                              width: ((size.maxWidth - 42) / days * .5).clamp(2, 7),
                              color: day == today ? c.accent : c.text2.withValues(alpha: .55),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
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
    final labels = context.text.bodySmall?.copyWith(color: c.faint, fontSize: 11, fontFeatures: tabular);
    final name = DateFormat('MMM'), full = DateFormat('MMM yyyy');
    DateTime date(int i) => DateTime.parse('${months[i].$1}-01');
    return Semantics(
      label: 'Net worth by month. ${full.format(date(months.length - 1))}: ${money(months.last.$2)}',
      child: ExcludeSemantics(
        child: _steadyText(
          SizedBox(
            height: 150,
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
                    getDrawingHorizontalLine: (_) => FlLine(color: c.stroke, strokeWidth: 1, dashArray: const [2, 4]),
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
                        reservedSize: 42,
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
                          child: Text(
                            name.format(date(value.toInt())),
                            style: value.toInt() == months.length - 1
                                ? labels?.copyWith(color: c.accentText, fontWeight: FontWeight.w700)
                                : labels,
                          ),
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
                            width: ((size.maxWidth - 42) / months.length * .34).clamp(4, 14),
                            color: i == months.length - 1
                                ? c.accent
                                : (value < 0 ? c.negative : c.text2.withValues(alpha: .55)),
                            borderRadius: BorderRadius.vertical(
                              top: value >= 0 ? const Radius.circular(2) : Radius.zero,
                              bottom: value < 0 ? const Radius.circular(2) : Radius.zero,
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
    child: Padding(padding: const EdgeInsets.fromLTRB(18, 18, 18, 14), child: child),
  );
}
