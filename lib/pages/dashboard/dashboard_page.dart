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
import '../today/focal_card.dart';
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

    final open = s.tasks - s.tasksDone;
    final trend = [
      for (final p in activity)
        if (p.total > 0) p.done / p.total,
    ];
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final activityCard = _BarCard(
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
    );
    final weekdayCard = _BarCard(
      title: 'Completed by weekday',
      summary: best.isEmpty ? 'No completed tasks yet' : 'Most on ${best.join(', ')}',
      details: [for (final (i, n) in s.byWeekday.indexed) '${weekdayLong[i]} $n'].join(', '),
      bars: [
        for (final (i, n) in s.byWeekday.indexed)
          (label: weekdayShort[i], tooltip: '${weekdayLong[i]}\n$n completed', total: n, done: n == most ? n : 0),
      ],
    );

    final hero = _Hero(
      rate: percent(s.rate),
      share: s.tasks == 0 ? 0 : s.tasksDone / s.tasks,
      tasks: _plural(s.tasks, 'task'),
      split: '${s.tasksDone} done, $open open',
      planned: '${_plural(s.days, 'day')} planned',
      trend: trend,
    );
    final pulse = TileGrid(
      minWidth: MediaQuery.textScalerOf(context).scale(140),
      children: [
        _Pulse(
          icon: Icons.local_fire_department_outlined,
          label: 'Current streak',
          value: _plural(streak, 'day'),
          hint: 'Fully done in a row',
          lit: streak > 0,
        ),
        _Pulse(
          icon: Icons.radio_button_unchecked,
          label: 'Left today',
          value: '$left',
          hint: left == 0 ? 'Nothing open today' : 'Still open',
        ),
      ],
    );
    final metrics = RowGroup(
      children: [
        _Metric(label: 'Subtasks done', value: percent(s.subtaskRate), hint: '${s.subtasksDone} of ${s.subtasks}'),
        _Metric(
          label: 'Days fully done',
          value: '${s.daysDone}',
          hint: '${s.daysMissed} missed, ${s.daysOpen} in progress',
        ),
      ],
    );

    return Scaffold(
      body: PageBody(
        bar: GlassAppBar(
          title: const Text('Dashboard'),
          actions: [
            IconButton(
              tooltip: 'Weekly review',
              icon: const Icon(Icons.event_note_outlined),
              onPressed: () => openWeeklyReview(context),
            ),
          ],
        ),
        maxWidth: 1000,
        padding: const EdgeInsets.fromLTRB(Space.page, 8, Space.page, 32),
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
          const SizedBox(height: Space.lg),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Space.md,
              children: [
                Expanded(flex: 5, child: hero),
                Expanded(
                  flex: 4,
                  child: Column(
                    children: [
                      pulse,
                      const SizedBox(height: Space.md),
                      metrics,
                    ],
                  ),
                ),
              ],
            )
          else ...[
            hero,
            const SizedBox(height: Space.md),
            pulse,
            const SizedBox(height: Space.md),
            metrics,
          ],
          const SizedBox(height: Space.section),
          if (wide)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Space.md,
                children: [
                  Expanded(flex: 3, child: activityCard),
                  Expanded(flex: 2, child: weekdayCard),
                ],
              ),
            )
          else ...[
            activityCard,
            const SizedBox(height: Space.md),
            weekdayCard,
          ],
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.rate,
    required this.share,
    required this.tasks,
    required this.split,
    required this.planned,
    required this.trend,
  });
  final String rate, tasks, split, planned;
  final double share;
  final List<double> trend;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FocalCard(
      padding: const EdgeInsets.fromLTRB(Space.xl, 18, Space.xl, Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Space.md,
            runSpacing: Space.xs,
            children: [
              Text('Completion rate', style: context.text.labelMedium?.copyWith(color: c.faint)),
              Text(planned, style: context.text.bodySmall?.copyWith(color: c.text2)),
            ],
          ),
          const SizedBox(height: Space.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(rate, style: context.text.displayLarge?.copyWith(fontSize: 46, letterSpacing: -1.2)),
                ),
              ),
              if (trend.length > 1) ...[
                const SizedBox(width: Space.xl),
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: ExcludeSemantics(
                          child: CustomPaint(
                            size: const Size(double.infinity, 36),
                            painter: Sparkline(trend, c.accent),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: Space.lg),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: share, minHeight: 6, backgroundColor: c.stroke, color: c.accent),
            ),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(tasks, style: context.text.titleSmall),
              Text(split, style: context.text.bodyMedium?.copyWith(color: c.text2)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pulse extends StatelessWidget {
  const _Pulse({required this.icon, required this.label, required this.value, required this.hint, this.lit = false});
  final IconData icon;
  final String label, value, hint;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: lit ? c.accentText : c.faint),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(label, style: context.text.labelMedium?.copyWith(color: c.faint)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: context.text.headlineMedium?.copyWith(letterSpacing: -0.6)),
            ),
            const SizedBox(height: 2),
            Text(hint, style: context.text.bodySmall?.copyWith(color: c.text2)),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.hint});
  final String label, value, hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 18, 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(hint, style: context.text.bodySmall?.copyWith(color: context.colors.text2)),
            ],
          ),
        ),
        const SizedBox(width: Space.md),
        Text(value, style: context.text.titleLarge),
      ],
    ),
  );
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
