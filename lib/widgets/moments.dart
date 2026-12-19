import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/stakes.dart';
import '../core/theme.dart';
import 'glass.dart';

bool hasMotion(BuildContext context) => !MediaQuery.disableAnimationsOf(context);

Duration motion(BuildContext context, int milliseconds) =>
    Duration(milliseconds: hasMotion(context) ? milliseconds : 0);

class CheckCircle extends StatefulWidget {
  const CheckCircle({super.key, required this.label, required this.checked, required this.onTap, this.size = 64});
  final String label;
  final bool checked;
  final VoidCallback onTap;
  final double size;

  @override
  State<CheckCircle> createState() => _CheckCircleState();
}

class _CheckCircleState extends State<CheckCircle> with SingleTickerProviderStateMixin {
  late final _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
    value: widget.checked ? 1 : 0,
  );

  @override
  void didUpdateWidget(CheckCircle old) {
    super.didUpdateWidget(old);
    if (old.checked == widget.checked) return;
    if (widget.checked && hasMotion(context)) {
      _draw.forward(from: 0);
    } else {
      _draw.value = widget.checked ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      checked: widget.checked,
      child: Tooltip(
        message: widget.label,
        child: InkResponse(
          radius: widget.size / 2 + 6,
          onTap: () {
            widget.checked ? HapticFeedback.selectionClick() : HapticFeedback.lightImpact();
            widget.onTap();
          },
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: _CheckPainter(_draw, fill: c.accent, check: c.onAccent, line: c.lineStrong, hint: c.faint),
          ),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.draw, {required this.fill, required this.check, required this.line, required this.hint})
    : super(repaint: draw);
  final Animation<double> draw;
  final Color fill, check, line, hint;

  @override
  void paint(Canvas canvas, Size size) {
    final t = draw.value, center = size.center(Offset.zero), radius = size.width / 2 - 2;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawCircle(
      center,
      radius,
      stroke
        ..color = t > 0 ? fill : line
        ..strokeWidth = 1.5,
    );
    if (t > 0) {
      final grow = Curves.easeOutBack.transform(min(1, t / .6));
      canvas.drawCircle(center, radius * grow, Paint()..color = fill);
    }
    final path = Path()
      ..moveTo(size.width * .33, size.height * .52)
      ..lineTo(size.width * .45, size.height * .63)
      ..lineTo(size.width * .68, size.height * .38);
    final metric = path.computeMetrics().first, drawn = t == 0 ? 1.0 : ((t - .35) / .65).clamp(0.0, 1.0);
    canvas.drawPath(
      metric.extractPath(0, metric.length * drawn),
      stroke
        ..color = t == 0 ? hint : check
        ..strokeWidth = size.width * .055,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.fill != fill || old.line != line;
}

class NumberRing extends StatefulWidget {
  const NumberRing({
    super.key,
    required this.from,
    required this.to,
    required this.whole,
    this.unit = '',
    this.caption = '',
    this.size = 148,
    this.celebrate = false,
  });

  final int from, to, whole;
  final String unit, caption;
  final double size;
  final bool celebrate;

  @override
  State<NumberRing> createState() => _NumberRingState();
}

class _NumberRingState extends State<NumberRing> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.celebrate ? 1500 : 2000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!hasMotion(context)) {
      _move.value = 1;
    } else if (_move.isDismissed) {
      _move.forward();
    }
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, w = widget, losesAll = w.to == 0 && w.from > 0, small = w.size < 80;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: w.size,
        child: AnimatedBuilder(
          animation: _move,
          builder: (context, _) {
            final t = w.celebrate
                ? Curves.easeOutCubic.transform(min(1, _move.value / .7))
                : Curves.easeInOut.transform(((_move.value - .15) / .85).clamp(0, 1));
            final now = w.from + (w.to - w.from) * t;
            final number = Text(
              '${losesAll ? w.from : now.round()}${w.unit}',
              style: context.text.headlineSmall?.copyWith(
                fontSize: w.size * (small ? .34 : .27),
                color: losesAll ? Color.lerp(c.text, c.faint, t) : c.text,
              ),
            );
            return CustomPaint(
              painter: _RingPainter(
                share: now / max(1, w.whole),
                rays: w.celebrate ? ((_move.value - .6) / .4).clamp(0, 1) : 0,
                width: w.size * .06,
                track: c.line,
                color: w.celebrate ? c.positive : c.accent,
              ),
              child: Padding(
                padding: EdgeInsets.all(w.size * (small ? .16 : .18)),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: w.caption.isEmpty
                      ? number
                      : Column(
                          children: [
                            number,
                            Text(w.caption, style: TextStyle(fontSize: 13, color: c.muted)),
                          ],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.share,
    required this.rays,
    required this.width,
    required this.track,
    required this.color,
  });
  final double share, rays, width;
  final Color track, color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), radius = size.width / 2 - width * 1.9;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = track;
    canvas.drawCircle(center, radius, paint);
    paint
      ..color = color
      ..strokeCap = StrokeCap.round;
    if (share > 0) {
      canvas.drawArc(Rect.fromCircle(center: center, radius: radius), -pi / 2, 2 * pi * min(1, share), false, paint);
    }
    if (rays > 0) {
      paint.strokeWidth = width * .35;
      for (var i = 0; i < 16; i++) {
        final way = Offset.fromDirection(i * pi / 8), from = radius + width * .95;
        canvas.drawLine(center + way * from, center + way * (from + width * .8 * rays), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.share != share || old.rays != rays || old.color != color;
}

final _agreed = <String, DateTime>{};

Future<bool> askStakes(
  BuildContext context, {
  required String key,
  required String title,
  required Stakes stakes,
  required String? go,
  String unit = '',
  String caption = '',
  String why = '',
}) async {
  if (justNow(_agreed[key])) return true;
  final sure = await _show(
    context,
    title: title,
    ring: NumberRing(from: stakes.before, to: stakes.after, whole: stakes.whole, unit: unit, caption: caption),
    text: stakes.text,
    why: why,
    main: 'Keep it',
    other: go,
  );
  if (sure) _agreed[key] = DateTime.now();
  return sure;
}

Future<void> celebrate(
  BuildContext context, {
  required String title,
  required int number,
  required String text,
  String unit = '',
  String caption = '',
  String why = '',
}) {
  HapticFeedback.heavyImpact();
  return _show(
    context,
    title: title,
    ring: NumberRing(from: 0, to: number, whole: number, unit: unit, caption: caption, size: 176, celebrate: true),
    text: text,
    why: why,
    main: 'Carry on',
  );
}

Future<bool> _show(
  BuildContext context, {
  required String title,
  required Widget ring,
  required String text,
  required String why,
  required String main,
  String? other,
}) async =>
    await showGlassDialog<bool>(
      context: context,
      builder: (context) => Dialog(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ring,
              const SizedBox(height: 16),
              Text(title, style: context.text.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                text,
                style: TextStyle(color: context.colors.muted),
                textAlign: TextAlign.center,
              ),
              if (why.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Why it matters: $why', textAlign: TextAlign.center),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: () => Navigator.pop(context, false), child: Text(main)),
              ),
              const SizedBox(height: 4),
              if (other != null)
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 46), foregroundColor: context.colors.muted),
                    child: Text(other, textAlign: TextAlign.center),
                  ),
                ),
            ],
          ),
        ),
      ),
    ) ??
    false;
