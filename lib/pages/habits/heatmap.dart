import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/theme.dart';

const _gap = 3.0, _minCell = 13.0, _maxCell = 20.0;

class Heatmap extends StatelessWidget {
  const Heatmap({super.key, required this.counts, this.peak = 1});
  final Map<DateTime, int> counts;
  final int peak;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = context.text.bodySmall!.copyWith(fontSize: 11, height: 1.2, color: c.faint);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final levels = [
      c.stroke,
      for (final t in const [.3, .5, .75, 1.0]) Color.lerp(c.surface, c.accent, t)!,
    ];

    return LayoutBuilder(
      builder: (context, size) {
        final left = scaler.scale(30), top = scaler.scale(17);
        final weeks = (counts.length / 7).ceil();
        final room = size.maxWidth - left + _gap;
        final shown = max(1, min(weeks, (room / (_minCell + _gap)).floor()));
        final step = min(room / shown, _maxCell + _gap), cell = step - _gap;
        final days = counts.keys.skip((weeks - shown) * 7).toList();
        final done = days.where((d) => counts[d]! > 0).length;
        final caption = shown >= 52
            ? 'Last 12 months'
            : shown >= 9
            ? 'Last ${max(2, (shown / 4.35).round())} months'
            : 'Last $shown weeks';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(caption, style: context.text.bodySmall?.copyWith(color: c.muted)),
                ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 3,
                    children: [
                      if (peak > 1) Flexible(child: Text('Less', style: style)),
                      for (final color in peak > 1 ? levels : [levels.last])
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                        ),
                      Flexible(child: Text(peak > 1 ? 'More' : 'Done', style: style)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Semantics(
              label: '$caption: checked in on $done of ${days.length} days',
              child: CustomPaint(
                size: Size(left + shown * step - _gap, top + 7 * step - _gap),
                painter: _HeatmapPainter(
                  cell: cell,
                  step: step,
                  counts: counts,
                  days: days,
                  peak: peak,
                  levels: levels,
                  today: c.text,
                  style: style,
                  scaler: scaler,
                  left: left,
                  top: top,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  _HeatmapPainter({
    required this.cell,
    required this.step,
    required this.counts,
    required this.days,
    required this.peak,
    required this.levels,
    required this.today,
    required this.style,
    required this.scaler,
    required this.left,
    required this.top,
  });

  final Map<DateTime, int> counts;
  final List<DateTime> days;
  final int peak;
  final List<Color> levels;
  final Color today;
  final TextStyle style;
  final TextScaler scaler;
  final double left, top, cell, step;

  @override
  void paint(Canvas canvas, Size size) {
    void label(String text, Offset at) {
      TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )
        ..layout()
        ..paint(canvas, at);
    }

    for (final (row, name) in const [(0, 'Mon'), (2, 'Wed'), (4, 'Fri')]) {
      label(name, Offset(0, top + row * step + (cell - 14) / 2 - 1));
    }
    for (final (i, day) in days.indexed) {
      final rect = Rect.fromLTWH(left + i ~/ 7 * step, top + i % 7 * step, cell, cell);
      if (i % 7 == 0 && day.day <= 7 && rect.left + 24 < size.width) {
        label(DateFormat('MMM').format(day), Offset(rect.left, 0));
      }
      final count = counts[day]!, box = RRect.fromRectAndRadius(rect, Radius.circular(cell / 4.5));
      canvas.drawRRect(box, Paint()..color = levels[count <= 0 ? 0 : (count / peak * 4).ceil().clamp(1, 4)]);
      if (i == days.length - 1) {
        final outline = Paint()
          ..color = today
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke;
        canvas.drawRRect(box.inflate(1), outline);
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) => true;
}
