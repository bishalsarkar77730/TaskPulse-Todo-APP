import 'package:flutter/material.dart';

import '../../core/theme.dart';

enum EmiStage { paid, due, waiting, done }

class TimelineTile extends StatelessWidget {
  const TimelineTile({super.key, required this.stage, required this.first, required this.last, required this.child});
  final EmiStage stage;
  final bool first, last;
  final Widget child;

  static const rail = 22.0, gap = 10.0, node = 30.0;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Rail(stage, first, last, context.colors),
    child: Padding(
      padding: EdgeInsets.only(left: rail + 12, bottom: last ? 0 : gap),
      child: child,
    ),
  );
}

class _Rail extends CustomPainter {
  const _Rail(this.stage, this.first, this.last, this.c);
  final EmiStage stage;
  final bool first, last;
  final AppColors c;

  @override
  void paint(Canvas canvas, Size size) {
    const x = TimelineTile.rail / 2, y = TimelineTile.node, r = 7.0;
    final line = Paint()
      ..color = c.strokeStrong
      ..strokeWidth = 1.5;
    if (!first) canvas.drawLine(const Offset(x, 0), const Offset(x, y - r - 4), line);
    if (!last) {
      if (stage == EmiStage.waiting) {
        for (var top = y + r + 4; top < size.height; top += 6) {
          canvas.drawLine(Offset(x, top), Offset(x, (top + 3).clamp(0, size.height)), line);
        }
      } else {
        canvas.drawLine(Offset(x, y + r + 4), Offset(x, size.height), line);
      }
    }
    const center = Offset(x, y);
    switch (stage) {
      case EmiStage.paid || EmiStage.done:
        canvas.drawCircle(center, r, Paint()..color = stage == EmiStage.paid ? c.positive : c.faint);
        final tick = Path()
          ..moveTo(x - 3.2, y + .2)
          ..lineTo(x - .8, y + 2.6)
          ..lineTo(x + 3.4, y - 2.2);
        canvas.drawPath(
          tick,
          Paint()
            ..color = c.isDark ? const Color(0xFF0E0F12) : Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      case EmiStage.due:
        canvas.drawCircle(center, r + 3, Paint()..color = c.accentSoft);
        canvas.drawCircle(
          center,
          r - 1,
          Paint()
            ..color = c.accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      case EmiStage.waiting:
        final dash = Paint()
          ..color = c.faint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5;
        for (var i = 0; i < 8; i++) {
          canvas.drawArc(Rect.fromCircle(center: center, radius: r - 1), i * 0.785, 0.45, false, dash);
        }
    }
  }

  @override
  bool shouldRepaint(_Rail old) => old.stage != stage || old.first != first || old.last != last || old.c != c;
}
