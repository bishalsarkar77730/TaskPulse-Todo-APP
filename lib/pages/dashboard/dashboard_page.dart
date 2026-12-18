import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/tasks.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';
import '../today/weekly_review_page.dart';

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  var _period = 'month';
  late DateTimeRange _custom = DateTimeRange(
    start: addDays(dateOnly(DateTime.now()), -30),
    end: dateOnly(DateTime.now()),
  );

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _custom,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 5, 12, 31),
    );
    if (picked != null) setState(() => _custom = picked);
  }

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), tasks = TaskController(db);
    final (start, end) = periodRange(_period, custom: (dateKey(_custom.start), dateKey(_custom.end)));
    final (s, activity) = db.cached(('dashboard', start, end), () {
      final statuses = start == null
          ? tasks.statuses()
          : tasks.statusesBetween(addDays(parseDate(start), -7), parseDate(end!));
      return (tasks.summary(start, end, statuses), tasks.activity(start, end, statuses));
    });
    final streak = db.cached('streak', () => computeStreak(tasks.statusOn));
    final now = tasks.statusOn(today()) ?? DayStatus.empty, left = now.tasks - now.tasksDone;
    final most = s.byWeekday.reduce(max);
    final best = [
      for (final (i, n) in s.byWeekday.indexed)
        if (n > 0 && n == most) weekdayLong[i],
    ];
    final weekly = activity.first.label.contains(' ');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          IconButton(
            tooltip: 'Weekly review',
            icon: const Icon(Icons.event_note_outlined),
            onPressed: () => openWeeklyReview(context),
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 1000,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final MapEntry(:key, :value) in periods.entries)
                  ChoiceChip(
                    label: Text(value),
                    selected: key == _period,
                    onSelected: (_) => setState(() => _period = key),
                  ),
              ],
            ),
          ),
          if (_period == 'custom')
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.date_range_outlined, size: 18),
                  label: Text('${friendlyDate(_custom.start)} to ${friendlyDate(_custom.end)}'),
                  onPressed: _pickRange,
                ),
              ),
            ),
          const SizedBox(height: 12),
          TileGrid(
            minWidth: MediaQuery.textScalerOf(context).scale(140),
            children: [
              StatTile(label: 'Tasks', value: '${s.tasks}', hint: '${s.tasksDone} done, ${s.tasks - s.tasksDone} open'),
              StatTile(label: 'Completion rate', value: percent(s.rate), hint: '${_plural(s.days, 'day')} planned'),
              StatTile(label: 'Current streak', value: _plural(streak, 'day'), hint: 'Fully done in a row'),
              StatTile(label: 'Left today', value: '$left', hint: left == 0 ? 'Nothing open today' : 'Still open'),
              StatTile(
                label: 'Subtasks done',
                value: percent(s.subtaskRate),
                hint: '${s.subtasksDone} of ${s.subtasks}',
              ),
              StatTile(
                label: 'Days fully done',
                value: '${s.daysDone}',
                hint: '${s.daysMissed} missed, ${s.daysOpen} in progress',
              ),
            ],
          ),
          const SizedBox(height: 16),
          _BarCard(
            title: 'Activity',
            summary:
                '${activity.fold(0, (sum, p) => sum + p.done)} of '
                '${_plural(activity.fold(0, (sum, p) => sum + p.total), 'task')} completed over '
                '${activity.length} ${weekly ? 'weeks' : 'days'}',
            legend: true,
            bars: [
              for (final p in activity)
                (
                  label: p.label,
                  tooltip: '${weekly ? '7 days to ' : ''}${p.label}\n${p.done} of ${p.total} done',
                  total: p.total,
                  done: p.done,
                ),
            ],
          ),
          const SizedBox(height: 16),
          _BarCard(
            title: 'Completed by weekday',
            summary: best.isEmpty ? 'No completed tasks yet' : 'Most on ${best.join(', ')}',
            details: [for (final (i, n) in s.byWeekday.indexed) '${weekdayLong[i]} $n'].join(', '),
            bars: [
              for (final (i, n) in s.byWeekday.indexed)
                (label: weekdayShort[i], tooltip: '${weekdayLong[i]}\n$n completed', total: n, done: n == most ? n : 0),
            ],
          ),
        ],
      ),
    );
  }
}

typedef _Bar = ({String label, String tooltip, int total, int done});

class _BarCard extends StatelessWidget {
  const _BarCard({required this.title, required this.summary, required this.bars, this.details, this.legend = false});
  final String title, summary;
  final List<_Bar> bars;
  final String? details;
  final bool legend;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final small = context.text.bodySmall?.copyWith(color: c.muted);
    Widget key(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 6),
        Text(label, style: small),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(title, style: context.text.titleSmall)),
            const SizedBox(height: 2),
            Text(summary, style: small),
            if (legend) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 16, runSpacing: 4, children: [key(c.accent, 'Completed'), key(c.lineStrong, 'Planned')]),
            ],
            const SizedBox(height: 16),
            Semantics(
              label: '$title chart. ${details ?? summary}',
              excludeSemantics: true,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: SizedBox(height: 200, child: LayoutBuilder(builder: _chart)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chart(BuildContext context, BoxConstraints size) {
    final c = context.colors;
    final style = TextStyle(fontSize: 12, color: c.muted);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final most = bars.fold(0, (m, b) => b.total > m ? b.total : m);
    final interval = niceInterval(most), top = ((most / interval).ceil() * interval).clamp(interval, double.infinity);
    final slot = (size.maxWidth - 32 * scale) / bars.length;
    final labelWidth = bars.fold(0, (m, b) => b.label.length > m ? b.label.length : m) * 7.5 * scale + 6;
    final every = (labelWidth / slot).ceil();
    return BarChart(
      duration: const Duration(milliseconds: 200),
      BarChartData(
        maxY: top.toDouble(),
        alignment: BarChartAlignment.spaceAround,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: interval.toDouble(),
          getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32 * scale,
              interval: interval.toDouble(),
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text('${value.round()}', style: style),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26 * scale,
              getTitlesWidget: (value, meta) => (bars.length - 1 - value.round()) % every == 0
                  ? SideTitleWidget(
                      meta: meta,
                      fitInside: SideTitleFitInsideData.fromTitleMeta(meta, distanceFromEdge: 0),
                      child: Text(bars[value.round()].label, style: style, softWrap: false),
                    )
                  : const SizedBox(),
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => c.text,
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItem: (_, index, _, _) =>
                BarTooltipItem(bars[index].tooltip, TextStyle(fontSize: 12, color: c.background)),
          ),
        ),
        barGroups: [
          for (final (i, bar) in bars.indexed)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: bar.total.toDouble(),
                  width: (slot * .62).clamp(3.0, 28.0),
                  color: c.lineStrong,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                  rodStackItems: [
                    BarChartRodStackItem(0, bar.done.toDouble(), c.accent),
                    BarChartRodStackItem(bar.done.toDouble(), bar.total.toDouble(), c.lineStrong),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }
}

int niceInterval(int most) {
  for (var power = 1; ; power *= 10) {
    for (final step in [1, 2, 5]) {
      if (step * power * 5 >= most) return step * power;
    }
  }
}
