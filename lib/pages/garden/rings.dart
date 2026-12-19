import 'dart:math';

import 'package:flutter/material.dart';

import '../../controllers/garden/rings.dart';
import '../../core/theme.dart';

class WoodTones {
  const WoodTones({
    required this.early,
    required this.strong,
    required this.late,
    required this.scar,
    required this.bark,
    required this.cambium,
    required this.pith,
  });

  final Color early, strong, late, scar, bark, cambium, pith;

  static const light = WoodTones(
    early: Color(0xFFEFDCBC),
    strong: Color(0xFFE6C796),
    late: Color(0xFFB98D5E),
    scar: Color(0xFF6E4527),
    bark: Color(0xFF7E5538),
    cambium: Color(0xFFC49866),
    pith: Color(0xFF8A603E),
  );

  static const dark = WoodTones(
    early: Color(0xFF3F3328),
    strong: Color(0xFF54412F),
    late: Color(0xFF7A6047),
    scar: Color(0xFF17110C),
    bark: Color(0xFF2A211A),
    cambium: Color(0xFF5E4A37),
    pith: Color(0xFF8D6E50),
  );

  static WoodTones of(AppColors c) => c.isDark ? dark : light;
}

class RingLayout {
  RingLayout(this.rings, double size) : radius = size / 2 {
    final unit = radius * .085, weights = [for (final r in rings) .32 + .68 * r.strength];
    final total = weights.fold(0.0, (a, b) => a + b);
    final room = radius * .86 - pith - bark;
    final wanted = total * unit;
    final scale = wanted > room ? room / max(wanted, 1e-6) : 1.0;
    final widths = [for (final w in weights) w * unit * scale];
    final minimum = radius * .62 - pith - bark;
    final grow = rings.isEmpty || wanted * scale >= minimum ? 1.0 : minimum / max(wanted * scale, 1e-6);
    var r = pith;
    for (final w in widths) {
      final inner = r;
      r += w * grow;
      bands.add((inner, r));
    }
    disc = r;
  }

  final List<GrowthRing> rings;
  final double radius;
  final bands = <(double, double)>[];
  late final double disc;

  double get pith => radius * .055;
  double get bark => radius * .07;
  double get outer => disc + bark;

  int? ringAt(double distance) {
    for (var i = 0; i < bands.length; i++) {
      if (distance >= bands[i].$1 - 1 && distance < bands[i].$2 + 1) return i;
    }
    if (distance >= disc && distance <= outer + 6 && bands.isNotEmpty) return bands.length - 1;
    return null;
  }
}

double _wobble(double angle, double r, double radius) {
  final k = (r / radius).clamp(0.0, 1.0);
  return 1 + k * (.028 * sin(3 * angle + .7) + .016 * sin(5 * angle + 2.1) + .009 * sin(9 * angle + .3));
}

Path _ring(Offset center, double r, double radius) {
  const steps = 96;
  final path = Path();
  for (var i = 0; i <= steps; i++) {
    final a = i / steps * 2 * pi, rr = r * _wobble(a, r, radius);
    final p = center + Offset(cos(a) * rr, sin(a) * rr);
    i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
  }
  return path..close();
}

class RingsPainter extends CustomPainter {
  RingsPainter(this.rings, this.tones, {this.selected, this.highlight});

  final List<GrowthRing> rings;
  final WoodTones tones;
  final int? selected;
  final Color? highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final side = min(size.width, size.height), layout = RingLayout(rings, side);
    final center = size.center(Offset.zero), radius = layout.radius;
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: tones == WoodTones.dark ? .35 : .12)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawPath(_ring(center + const Offset(0, 3), layout.outer, radius), shadow);
    canvas.drawPath(_ring(center, layout.outer, radius), Paint()..color = tones.bark);
    final barkLines = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = Color.lerp(tones.bark, Colors.black, .25)!;
    for (var i = 0; i < 34; i++) {
      final a = i / 34 * 2 * pi + sin(i * 1.7) * .05;
      final w = _wobble(a, layout.outer, radius);
      final from = center + Offset(cos(a), sin(a)) * (layout.disc + 1) * _wobble(a, layout.disc, radius);
      final to = center + Offset(cos(a), sin(a)) * (layout.outer - .5) * w;
      canvas.drawLine(from, to, barkLines);
    }
    canvas.drawPath(_ring(center, layout.disc + 1.2, radius), Paint()..color = tones.cambium);

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = layout.bands.length - 1; i >= 0; i--) {
      final (inner, outer) = layout.bands[i];
      final ring = rings[i];
      final fill = Color.lerp(tones.early, tones.strong, ring.strength)!;
      canvas.drawPath(_ring(center, outer, radius), Paint()..color = fill);
      final band = outer - inner;
      final lateWood = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(.9, band * .22)
        ..color = tones.late.withValues(alpha: .55);
      canvas.drawPath(_ring(center, outer - lateWood.strokeWidth / 2, radius), lateWood);
      canvas.drawPath(
        _ring(center, outer, radius),
        line
          ..strokeWidth = .9
          ..color = tones.late,
      );
      if (ring.comeback) {
        canvas.drawPath(
          _ring(center, outer - band * .45, radius),
          line
            ..strokeWidth = max(1.6, band * .16)
            ..color = tones.scar.withValues(alpha: .9),
        );
      }
    }

    final rays = Paint()
      ..strokeWidth = .6
      ..color = tones.late.withValues(alpha: .22);
    for (var i = 0; i < 22; i++) {
      final a = i / 22 * 2 * pi + .13;
      final start = layout.pith * 2 + (i % 3) * layout.disc * .12;
      if (start >= layout.disc * .92) continue;
      canvas.drawLine(
        center + Offset(cos(a), sin(a)) * start,
        center + Offset(cos(a), sin(a)) * layout.disc * .92 * _wobble(a, layout.disc, radius),
        rays,
      );
    }
    if (layout.bands.length > 3) {
      final crack = Path()..moveTo(center.dx + layout.pith, center.dy);
      const a = -.62;
      for (var t = 0.0; t <= 1; t += .1) {
        final r = layout.pith + t * layout.disc * .52;
        final bend = a + sin(t * 9) * .035;
        crack.lineTo(center.dx + cos(bend) * r, center.dy + sin(bend) * r);
      }
      canvas.drawPath(
        crack,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..strokeCap = StrokeCap.round
          ..color = tones.scar.withValues(alpha: .35),
      );
    }

    canvas.drawCircle(center, layout.pith, Paint()..color = tones.pith);
    canvas.drawCircle(center, layout.pith * .45, Paint()..color = Color.lerp(tones.pith, Colors.black, .3)!);

    if (selected != null && selected! < layout.bands.length && highlight != null) {
      final (inner, outer) = layout.bands[selected!];
      canvas.drawPath(
        _ring(center, (inner + outer) / 2, radius),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(2.0, outer - inner)
          ..color = highlight!.withValues(alpha: .28),
      );
      canvas.drawPath(
        _ring(center, outer, radius),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = highlight!,
      );
    }
  }

  @override
  bool shouldRepaint(RingsPainter old) =>
      old.tones != tones || old.selected != selected || old.highlight != highlight || !_same(old.rings, rings);

  static bool _same(List<GrowthRing> a, List<GrowthRing> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class GrowthRings extends StatefulWidget {
  const GrowthRings(this.rings, {super.key, this.size = 140, this.caption = true});

  final List<GrowthRing> rings;
  final double size;
  final bool caption;

  @override
  State<GrowthRings> createState() => _GrowthRingsState();
}

class _GrowthRingsState extends State<GrowthRings> {
  int? _selected;

  @override
  void didUpdateWidget(GrowthRings old) {
    super.didUpdateWidget(old);
    if (_selected != null && _selected! >= widget.rings.length) _selected = null;
  }

  void _tap(Offset at) {
    final layout = RingLayout(widget.rings, widget.size);
    final i = layout.ringAt((at - Offset(widget.size / 2, widget.size / 2)).distance);
    setState(() => _selected = i == _selected ? null : i);
  }

  String get _summary {
    final rings = widget.rings;
    if (rings.isEmpty) return 'The first ring is still forming';
    final comebacks = rings.where((r) => r.comeback).length;
    return [
      '${rings.length} ring${rings.length == 1 ? '' : 's'}, one for each month',
      if (comebacks > 0) '$comebacks comeback${comebacks == 1 ? '' : 's'}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, rings = widget.rings;
    final picked = _selected == null || _selected! >= rings.length ? null : rings[_selected!];
    final caption = picked?.shortLabel ?? (rings.isEmpty ? null : 'Tap a ring to see its month');
    final disc = Semantics(
      label: [
        'Growth rings. $_summary.',
        if (rings.isNotEmpty) 'Latest ${rings.last.shortLabel}.',
        if (picked != null) 'Selected ${picked.label}.',
      ].join(' '),
      button: rings.isNotEmpty,
      onTap: rings.isEmpty
          ? null
          : () => setState(() => _selected = ((_selected ?? rings.length) - 1) % rings.length),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: rings.isEmpty ? null : (d) => _tap(d.localPosition),
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: RingsPainter(rings, WoodTones.of(c), selected: _selected, highlight: c.accent),
          ),
        ),
      ),
    );
    if (!widget.caption) return disc;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        disc,
        const SizedBox(height: Space.sm),
        ExcludeSemantics(
          child: AnimatedSwitcher(
            duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 160),
            child: Text(
              caption ?? _summary,
              key: ValueKey(caption ?? _summary),
              textAlign: TextAlign.center,
              style: (picked == null ? context.text.bodySmall : context.text.labelLarge)?.copyWith(
                color: picked == null ? c.text2 : c.text,
              ),
            ),
          ),
        ),
        if (picked?.comeback ?? false)
          ExcludeSemantics(
            child: Text('A comeback month', style: context.text.bodySmall?.copyWith(color: c.text2)),
          ),
      ],
    );
  }
}
