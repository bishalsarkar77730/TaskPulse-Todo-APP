import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../widgets/moments.dart';

class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    this.size = 72,
    this.thickness = 6,
    this.color,
    this.child,
    this.duration = 600,
  });

  final double value, size, thickness;
  final Color? color;
  final Widget? child;
  final int duration;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox.square(
      dimension: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0.0, 1.0)),
        duration: motion(context, duration),
        curve: Curves.easeOutCubic,
        builder: (context, shown, child) => CustomPaint(
          painter: _RingPainter(shown, thickness, color ?? c.accent, c.isDark ? c.strokeStrong : c.stroke),
          child: child,
        ),
        child: child == null
            ? null
            : Padding(
                padding: EdgeInsets.all(thickness + size * .1),
                child: Center(
                  child: FittedBox(fit: BoxFit.scaleDown, child: child),
                ),
              ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value, this.thickness, this.color, this.track);
  final double value, thickness;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(thickness / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    if (value <= 0) return;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value, false, paint..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track || old.thickness != thickness;
}

class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, this.color, this.height = 6, this.duration = 700});
  final double value, height;
  final Color? color;
  final int duration;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      value: '${(value.clamp(0.0, 1.0) * 100 + 1e-9).floor()}%',
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0.0, 1.0)),
        duration: motion(context, duration),
        curve: Curves.easeInOut,
        builder: (context, shown, _) => Container(
          height: height,
          decoration: BoxDecoration(
            color: c.isDark ? c.strokeStrong : c.stroke,
            borderRadius: BorderRadius.circular(height),
          ),
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: shown,
            child: shown <= 0
                ? null
                : DecoratedBox(
                    decoration: BoxDecoration(color: color ?? c.accent, borderRadius: BorderRadius.circular(height)),
                    child: const SizedBox.expand(),
                  ),
          ),
        ),
      ),
    );
  }
}
