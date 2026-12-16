import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/theme.dart';

const _cell = 14.0, _step = _cell + 3;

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
      c.raised,
      for (final t in const [.3, .5, .75, 1.0]) Color.lerp(c.surface, c.accent, t)!,
    ];

    return LayoutBuilder(
      builder: (context, size) {
        final left = scaler.scale(30), top = scaler.scale(17);
        final weeks = (counts.length / 7).ceil();
        final shown = min(weeks, ((size.maxWidth - left + _step - _cell) / _step).floor());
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
                      if (peak > 1) Text('Less', style: style),
                      for (final color in peak > 1 ? levels : [levels.last])
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                        ),
                      Text(peak > 1 ? 'More' : 'Done', style: style),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Semantics(
              label: '$caption: checked in on $done of ${days.length} days',
              child: CustomPaint(
                size: Size(left + shown * _step - (_step - _cell), top + 7 * _step - (_step - _cell)),
                painter: _HeatmapPainter(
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
  final double left, top;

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
      label(name, Offset(0, top + row * _step - 1));
    }
    for (final (i, day) in days.indexed) {
      final rect = Rect.fromLTWH(left + i ~/ 7 * _step, top + i % 7 * _step, _cell, _cell);
      if (i % 7 == 0 && day.day <= 7 && rect.left + 24 < size.width) {
        label(DateFormat('MMM').format(day), Offset(rect.left, 0));
      }
      final count = counts[day]!, box = RRect.fromRectAndRadius(rect, const Radius.circular(3));
      canvas.drawRRect(box, Paint()..color = levels[count <= 0 ? 0 : (count / peak * 4).ceil().clamp(1, 4)]);
      if (i == days.length - 1) {
        final outline = Paint()
          ..color = today
          ..style = PaintingStyle.stroke;
        canvas.drawRRect(box.deflate(.5), outline);
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) => true;
}
