import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/theme.dart';

class FocusRing extends StatelessWidget {
  const FocusRing({super.key, required this.share, this.size = 220, this.child});
  final double share;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _Ring(share.clamp(0, 1), context.colors.line, context.colors.accent, size / 22),
      child: child == null ? null : Center(child: child),
    ),
  );
}

class _Ring extends CustomPainter {
  const _Ring(this.share, this.track, this.color, this.width);
  final double share, width;
  final Color track, color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    final bounds = (Offset.zero & size).deflate(width / 2);
    canvas.drawArc(bounds, 0, 2 * pi, false, line..color = track);
    if (share > 0) canvas.drawArc(bounds, -pi / 2, 2 * pi * share, false, line..color = color);
  }

  @override
  bool shouldRepaint(_Ring old) => old.share != share || old.track != track || old.color != color || old.width != width;
}

class FinishedMark extends StatelessWidget {
  const FinishedMark({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: TweenAnimationBuilder(
      tween: Tween<double>(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 1100),
      builder: (context, t, _) => FocusRing(
        size: 88,
        share: Curves.easeInOut.transform((t / .7).clamp(0, 1)),
        child: Transform.scale(
          scale: Curves.easeOutBack.transform(((t - .6) / .4).clamp(0, 1)),
          child: Icon(Icons.check, size: 40, color: context.colors.accent),
        ),
      ),
    ),
  );
}
