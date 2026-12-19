import 'dart:math';

import 'package:flutter/material.dart';

import '../controllers/plant.dart';

double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
double ramp(double s, double a, double b) {
  final t = _clamp01((s - a) / (b - a));
  return t * t * (3 - 2 * t);
}

double _lerp(double a, double b, double t) => a + (b - a) * t;
double _hash(int i) {
  final v = sin(i * 12.9898 + 78.233) * 43758.5453;
  return v - v.floorToDouble();
}

double _curve(List<double> points, double s) {
  if (s <= 0) return points.first;
  if (s >= points.length - 1) return points.last;
  final i = s.floor(), t = s - i, e = t * t * (3 - 2 * t);
  return _lerp(points[i], points[i + 1], e);
}

Color _desat(Color c, double amount) {
  final hsl = HSLColor.fromColor(c);
  return hsl.withSaturation(hsl.saturation * (1 - amount)).toColor();
}

Color _shade(Color c, double amount) {
  final hsl = HSLColor.fromColor(c);
  return hsl.withLightness((hsl.lightness + amount).clamp(0.0, 1.0)).toColor();
}

Color _ill(Color c, double v) {
  final tones = [
    Color.lerp(_desat(c, .45), const Color(0xFF5A5030), .72)!,
    Color.lerp(c, const Color(0xFFB08B47), .62)!,
    Color.lerp(_shade(_desat(c, .4), .06), const Color(0xFFB9B26E), .34)!,
    _desat(c, .22),
    c,
  ];
  final i = v.clamp(0.0, 3.999).floor();
  return Color.lerp(tones[i], tones[i + 1], v.clamp(0.0, 4.0) - i)!;
}

enum DayLight { dawn, day, golden, night }

DayLight dayLight(int hour) => hour >= 5 && hour < 8
    ? DayLight.dawn
    : hour >= 8 && hour < 17
    ? DayLight.day
    : hour >= 17 && hour < 19
    ? DayLight.golden
    : DayLight.night;

class PlantLook {
  const PlantLook({
    required this.species,
    required this.stage,
    required this.health,
    this.recovering = false,
    this.dark = false,
    this.hour = 12,
    this.month = 6,
    this.sway = 0,
    this.perk = 0,
    this.water = 0,
    this.rain = 0,
    this.burst = 0,
    this.fall = 0,
    this.flies = -1,
    this.glow = 0,
    this.time = 0,
    this.sag = 1,
    this.weather = true,
  });

  final Species species;
  final double stage, health, sway, perk, water, rain, burst, fall, flies, glow, time, sag;
  final bool recovering, dark, weather;
  final int hour, month;

  bool same(PlantLook o) =>
      o.species == species &&
      o.stage == stage &&
      o.health == health &&
      o.recovering == recovering &&
      o.dark == dark &&
      o.hour == hour &&
      o.month == month &&
      o.sway == sway &&
      o.perk == perk &&
      o.water == water &&
      o.rain == rain &&
      o.burst == burst &&
      o.fall == fall &&
      o.flies == flies &&
      o.glow == glow &&
      o.time == time &&
      o.sag == sag &&
      o.weather == weather;
}

class PlantPainter extends CustomPainter {
  const PlantPainter(this.look);
  final PlantLook look;

  @override
  bool shouldRepaint(PlantPainter old) => !old.look.same(look);

  @override
  void paint(Canvas canvas, Size size) {
    final unit = min(size.width, size.height) / 100;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate((size.width - 100 * unit) / 2, (size.height - 100 * unit) / 2);
    canvas.scale(unit);
    _Scene(canvas, look, unit * 100).draw();
    canvas.restore();
  }
}

class _Stem {
  _Stem(this.points, this.angles);
  final List<Offset> points;
  final List<double> angles;

  Offset at(double t) {
    final f = t.clamp(0.0, 1.0) * (points.length - 1), i = f.floor().clamp(0, points.length - 2);
    return Offset.lerp(points[i], points[i + 1], f - i)!;
  }

  double angle(double t) {
    final f = t.clamp(0.0, 1.0) * (angles.length - 1), i = f.floor().clamp(0, angles.length - 2);
    return _lerp(angles[i], angles[i + 1], f - i);
  }

  Offset get tip => points.last;
}

class _Scene {
  _Scene(this.c, this.look, this.px)
    : s = look.stage.clamp(0.0, 7.0),
      v = look.health.clamp(0.0, 4.0),
      light = dayLight(look.hour),
      detail = px >= 72;

  final Canvas c;
  final PlantLook look;
  final double px, s, v;
  final DayLight light;
  final bool detail;
  final fallen = <(Offset, double, Color)>[];

  static const base = Offset(50, 77);

  double get droop {
    final d = switch (v) {
      >= 3 => (4 - v) * .12,
      >= 2 => .12 + (3 - v) * .3,
      >= 1 => .42 + (2 - v) * .33,
      _ => .75 + (1 - v) * .25,
    };
    return d * look.sag * (1 - .7 * look.perk);
  }

  bool get bonsai => look.species == Species.bonsai;
  bool get night => light == DayLight.night;
  bool get autumn => look.month == 10 || look.month == 11;
  bool get winter => look.month == 12 || look.month == 1;
  double get fold => night && v >= 3 ? .18 * (v - 3) : 0;

  Color lit(Color color) {
    var out = color;
    if (look.weather && v < 1) out = Color.lerp(out, _desat(out, .6), (1 - v) * .5)!;
    out = switch (light) {
      DayLight.dawn => Color.lerp(out, const Color(0xFFFFB48A), .12)!,
      DayLight.day => out,
      DayLight.golden => Color.lerp(out, const Color(0xFFFF9A4A), .14)!,
      DayLight.night => Color.lerp(_shade(out, -.06), const Color(0xFF6F86C8), .2)!,
    };
    if (winter) out = Color.lerp(out, const Color(0xFF9DB4E0), .05)!;
    if (look.glow > 0) out = Color.lerp(out, _shade(out, .12), look.glow)!;
    return out;
  }

  Paint fill(Color color) => Paint()
    ..color = lit(color)
    ..isAntiAlias = true;

  ({Color dark, Color mid, Color light}) get leafHue {
    final (d, m, l) = switch (look.species) {
      Species.oak => (const Color(0xFF2C6A3D), const Color(0xFF468F4C), const Color(0xFF7DB566)),
      Species.mango => (const Color(0xFF1D5A3A), const Color(0xFF2E7D4E), const Color(0xFF55A263)),
      Species.sunflower => (const Color(0xFF3A7B38), const Color(0xFF5C9F44), const Color(0xFF90C45C)),
      Species.cactus => (const Color(0xFF2A6B57), const Color(0xFF468E72), const Color(0xFF7FB898)),
      Species.bonsai => (const Color(0xFF285E3A), const Color(0xFF3C7F48), const Color(0xFF6CA85E)),
    };
    return (dark: _ill(d, v), mid: _ill(m, v), light: _ill(l, v));
  }

  Color get bark => Color.lerp(const Color(0xFF4F3A2B), const Color(0xFF6E4C34), _clamp01(v / 3))!;
  Color get barkLight => _shade(bark, .1);

  void draw() {
    _sky();
    final zoom = detail
        ? _lerp(bonsai ? 1.25 : 1.6, 1.0, ramp(s, 1.2, 5.2))
        : _lerp(bonsai ? 1.45 : 2.0, bonsai ? 1.05 : 1.08, ramp(s, 1.0, 5.5));
    c.save();
    c.translate(50, 97);
    c.scale(zoom);
    c.translate(-50, -97);
    _shadow();
    if (bonsai) {
      _tray();
    } else {
      _pot();
    }
    c.save();
    final perk = look.perk > 0 ? 1 + .035 * sin(look.perk * pi) : 1.0;
    c.translate(base.dx, base.dy);
    c.rotate(look.sway);
    c.scale(perk, perk);
    c.translate(-base.dx, -base.dy);
    switch (look.species) {
      case Species.oak:
        _tree(oak: true);
      case Species.mango:
        _tree(oak: false);
      case Species.sunflower:
        _sunflower();
      case Species.cactus:
        _cactus();
      case Species.bonsai:
        _bonsaiTree();
    }
    c.restore();
    _fallen();
    if (!bonsai) _rim();
    _effects();
    c.restore();
  }

  void _sky() {
    if (!detail || !look.weather) return;
    if (night) {
      final glow = Paint()
        ..shader = RadialGradient(
          colors: [const Color(0xFFDDE6FF).withValues(alpha: look.dark ? .16 : .3), const Color(0x00DDE6FF)],
        ).createShader(Rect.fromCircle(center: const Offset(82, 16), radius: 14));
      c.drawCircle(const Offset(82, 16), 14, glow);
      final moon = Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: const Offset(82, 16), radius: 4.2)),
        Path()..addOval(Rect.fromCircle(center: const Offset(84.4, 14.6), radius: 3.7)),
      );
      c.drawPath(moon, Paint()..color = const Color(0xFFF2F4FF).withValues(alpha: look.dark ? .7 : .95));
    } else if (v >= 3.5 && s >= 5) {
      final warm = light == DayLight.day ? const Color(0xFFFFF1C9) : const Color(0xFFFFC98F);
      final amount = (v - 3.5) * 2 * ramp(s, 4.6, 5.2) * (look.dark ? .1 : .22);
      final origin = light == DayLight.golden ? const Offset(80, 18) : const Offset(20, 18);
      c.drawCircle(
        origin,
        16,
        Paint()
          ..shader = RadialGradient(
            colors: [warm.withValues(alpha: amount * 1.1), warm.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: origin, radius: 16)),
      );
      for (var i = 0; i < 5; i++) {
        final a = (light == DayLight.golden ? 1.95 : .55) + i * .2 + .03 * sin(look.time * .5 + i);
        final ray = Path()
          ..moveTo(origin.dx, origin.dy)
          ..lineTo(origin.dx + cos(a - .06) * 60, origin.dy + sin(a - .06) * 60)
          ..lineTo(origin.dx + cos(a + .06) * 60, origin.dy + sin(a + .06) * 60)
          ..close();
        c.drawPath(
          ray,
          Paint()
            ..shader = RadialGradient(
              colors: [warm.withValues(alpha: amount), warm.withValues(alpha: 0)],
            ).createShader(Rect.fromCircle(center: origin, radius: 56)),
        );
      }
    }
    if (v < 1) {
      final rect = Rect.fromCircle(center: const Offset(50, 40), radius: 36);
      final grey = Paint()
        ..shader = RadialGradient(
          colors: [const Color(0xFF8A8F98).withValues(alpha: (1 - v) * (look.dark ? .1 : .08)), const Color(0x008A8F98)],
        ).createShader(rect);
      c.drawCircle(const Offset(50, 40), 36, grey);
    }
  }

  void _shadow() {
    final (dx, stretch) = switch (light) {
      DayLight.dawn => (7.0, 1.45),
      DayLight.golden => (-7.0, 1.45),
      DayLight.night => (0.0, 1.0),
      DayLight.day => (1.5, 1.0),
    };
    final w = bonsai ? 70.0 : 38.0;
    final rect = Rect.fromCenter(center: Offset(50 + dx, 96.5), width: w * stretch, height: 5);
    c.drawOval(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.black.withValues(alpha: look.dark ? .4 : .16), Colors.black.withValues(alpha: 0)],
        ).createShader(rect),
    );
  }

  Color get glassFill => look.dark ? const Color(0x1FFFFFFF) : const Color(0x8CFFFFFF);
  Color get glassStroke => look.dark ? const Color(0x38FFFFFF) : const Color(0x2414161C);

  Color get soil {
    final dry = Color.lerp(const Color(0xFF8A7055), const Color(0xFF4A3527), ramp(v, 1.5, 3.5))!;
    return Color.lerp(dry, const Color(0xFF2E2017), look.water * .8)!;
  }

  void _pot() {
    final body = Path()
      ..moveTo(31, 78)
      ..lineTo(69, 78)
      ..cubicTo(68.4, 86, 67, 92, 64.6, 95.4)
      ..quadraticBezierTo(63.8, 96.6, 62, 96.6)
      ..lineTo(38, 96.6)
      ..quadraticBezierTo(36.2, 96.6, 35.4, 95.4)
      ..cubicTo(33, 92, 31.6, 86, 31, 78)
      ..close();
    c.save();
    c.clipPath(body);
    c.drawRect(
      const Rect.fromLTWH(20, 77, 60, 9),
      Paint()..color = lit(_shade(soil, -.06)).withValues(alpha: look.dark ? .55 : .42),
    );
    c.restore();
    c.drawPath(body, Paint()..color = glassFill);
    c.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x33FFFFFF), Color(0x00FFFFFF), Color(0x14FFFFFF)],
          stops: [0, .55, 1],
        ).createShader(const Rect.fromLTWH(31, 78, 38, 19)),
    );
    c.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7
        ..color = glassStroke,
    );
    c.drawLine(
      const Offset(34.6, 82),
      const Offset(36.6, 92.5),
      Paint()
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: look.dark ? .22 : .7),
    );
    _soilTop(const Rect.fromLTRB(31.6, 75.7, 68.4, 80.1));
  }

  void _soilTop(Rect r) {
    final top = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -.3),
        radius: .8,
        colors: [lit(_shade(soil, .05)), lit(_shade(soil, -.05))],
      ).createShader(r);
    c.drawOval(r, top);
    if (v < 2.2 && look.water < .3) {
      final crack = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .35
        ..color = lit(_shade(soil, -.16)).withValues(alpha: _clamp01((2.2 - v) / 1.2));
      final mid = r.center;
      c.drawPath(
        Path()
          ..moveTo(mid.dx - 12, mid.dy + .4)
          ..lineTo(mid.dx - 8, mid.dy - .3)
          ..lineTo(mid.dx - 5, mid.dy + .5)
          ..moveTo(mid.dx + 6, mid.dy - .6)
          ..lineTo(mid.dx + 10, mid.dy + .2)
          ..lineTo(mid.dx + 14, mid.dy - .2),
        crack,
      );
    }
    if (detail) {
      for (var i = 0; i < 9; i++) {
        final x = r.left + 4 + _hash(i + 3) * (r.width - 8), y = r.center.dy + (_hash(i + 40) - .5) * r.height * .5;
        c.drawCircle(Offset(x, y), .35 + _hash(i + 9) * .3, Paint()..color = lit(_shade(soil, .1)).withValues(alpha: .8));
      }
    }
    if (look.water > 0) {
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .5
        ..color = Colors.white.withValues(alpha: .35 * (1 - look.water));
      final grow = 1 - look.water;
      c.drawOval(Rect.fromCenter(center: r.center, width: 6 + 28 * grow, height: 1.2 + 3 * grow), ring);
    }
  }

  void _rim() {
    final rim = RRect.fromRectAndRadius(const Rect.fromLTRB(29.5, 75.2, 70.5, 79.4), const Radius.circular(2.1));
    final ring = Path()
      ..addRRect(rim)
      ..addOval(const Rect.fromLTRB(32, 75.9, 68, 79))
      ..fillType = PathFillType.evenOdd;
    c.drawPath(ring, Paint()..color = look.dark ? const Color(0x33FFFFFF) : const Color(0xB3FFFFFF));
    c.drawRRect(
      rim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .6
        ..color = glassStroke,
    );
    c.drawLine(
      const Offset(33, 75.7),
      const Offset(47, 75.4),
      Paint()
        ..strokeWidth = .6
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: look.dark ? .35 : .9),
    );
  }

  void _tray() {
    final body = RRect.fromRectAndCorners(
      const Rect.fromLTRB(15, 80, 85, 90),
      bottomLeft: const Radius.circular(5),
      bottomRight: const Radius.circular(5),
      topLeft: const Radius.circular(1.5),
      topRight: const Radius.circular(1.5),
    );
    c.drawRRect(body, Paint()..color = glassFill);
    c.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7
        ..color = glassStroke,
    );
    for (final x in [24.0, 76.0]) {
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(x - 4, 89.6, x + 4, 92.4), const Radius.circular(1)),
        Paint()..color = look.dark ? const Color(0x24FFFFFF) : const Color(0x1F14161C),
      );
    }
    c.drawLine(
      const Offset(19, 82.5),
      const Offset(40, 82.5),
      Paint()
        ..strokeWidth = .8
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: look.dark ? .25 : .8),
    );
    final soilRect = const Rect.fromLTRB(17, 76.5, 83, 81.5);
    c.drawOval(soilRect, Paint()..color = lit(_shade(soil, -.02)));
    final moss = _ill(const Color(0xFF5E8F3E), v);
    for (var i = 0; i < (detail ? 34 : 12); i++) {
      final x = 20 + _hash(i * 3 + 1) * 60, y = 78.4 + (_hash(i * 7 + 2) - .5) * 2.6;
      final r = .6 + _hash(i + 11) * .8;
      c.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: r * 2.6, height: r * 1.3),
        Paint()..color = lit(i.isEven ? moss : _shade(moss, i % 3 == 0 ? .06 : -.04)).withValues(alpha: .9),
      );
    }
  }

  _Stem stem({
    required double height,
    required double lean,
    double wobble = .08,
    Offset from = base,
    double start = 0,
    int seed = 1,
    double bend = 1,
  }) {
    const n = 14;
    final points = <Offset>[from], angles = <double>[start];
    var p = from, a = start;
    for (var i = 1; i <= n; i++) {
      final t = i / n;
      a = start + lean * pow(t, 1.6) * bend + wobble * sin(t * pi * 1.4 + seed);
      p = p + Offset(sin(a), -cos(a)) * (height / n);
      points.add(p);
      angles.add(a);
    }
    return _Stem(points, angles);
  }

  void taper(_Stem st, double w0, double w1, Color color, {double upTo = 1, Color? shine}) {
    final n = max(2, (st.points.length * upTo).ceil());
    final left = <Offset>[], right = <Offset>[];
    for (var i = 0; i < n; i++) {
      final t = i / (st.points.length - 1), w = _lerp(w0, w1, t / upTo) / 2;
      final a = st.angles[i], normal = Offset(cos(a), sin(a));
      left.add(st.points[i] - normal * w);
      right.add(st.points[i] + normal * w);
    }
    final path = Path()..moveTo(left.first.dx, left.first.dy);
    for (final p in left.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    final end = st.points[n - 1];
    path.quadraticBezierTo(
      end.dx + sin(st.angles[n - 1]) * w1 * .6,
      end.dy - cos(st.angles[n - 1]) * w1 * .6,
      right.last.dx,
      right.last.dy,
    );
    for (final p in right.reversed.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    c.drawPath(path, fill(color));
    if (shine != null && detail && w0 > 1.2) {
      final line = Path()..moveTo(left.first.dx * .7 + st.points[0].dx * .3, left.first.dy);
      for (var i = 1; i < n; i++) {
        final q = Offset.lerp(left[i], st.points[i], .35)!;
        line.lineTo(q.dx, q.dy);
      }
      c.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(.3, w0 * .14)
          ..color = lit(shine).withValues(alpha: .55),
      );
    }
  }

  Path leafPath(double len, double width, {int shape = 0, double curl = 0}) {
    Offset p(double x, double y) => Offset(x, y + curl * x * x / max(1, len));
    final path = Path();
    switch (shape) {
      case 1:
        final o = p(0, 0);
        path.moveTo(o.dx, o.dy);
        const lobes = 4;
        for (var i = 1; i <= lobes * 2; i++) {
          final x = len * i / (lobes * 2 + .6), lobe = i.isOdd ? 1.0 : .62;
          final w = width * lobe * sin(pi * min(1, x / len * 1.05)) * (i.isOdd ? 1 : .9);
          final q = p(x, -w);
          final cp = p(x - len / (lobes * 4), -w * (i.isOdd ? 1.08 : .8));
          path.quadraticBezierTo(cp.dx, cp.dy, q.dx, q.dy);
        }
        final tip = p(len, 0);
        path.quadraticBezierTo(p(len * .98, -width * .2).dx, p(len * .98, -width * .2).dy, tip.dx, tip.dy);
        for (var i = lobes * 2; i >= 1; i--) {
          final x = len * i / (lobes * 2 + .6), lobe = i.isOdd ? 1.0 : .62;
          final w = width * lobe * sin(pi * min(1, x / len * 1.05)) * (i.isOdd ? 1 : .9);
          final q = p(x, w);
          final cp = p(x + len / (lobes * 4), w * (i.isOdd ? 1.08 : .8));
          path.quadraticBezierTo(cp.dx, cp.dy, q.dx, q.dy);
        }
        path.quadraticBezierTo(p(len * .03, width * .2).dx, p(len * .03, width * .2).dy, o.dx, o.dy);
      case 2:
        final a = p(0, 0), b = p(len, 0);
        path
          ..moveTo(a.dx, a.dy)
          ..cubicTo(p(len * .05, -width * 1.35).dx, p(len * .05, -width * 1.35).dy, p(len * .55, -width * 1.2).dx,
              p(len * .55, -width * 1.2).dy, b.dx, b.dy)
          ..cubicTo(p(len * .55, width * 1.2).dx, p(len * .55, width * 1.2).dy, p(len * .05, width * 1.35).dx,
              p(len * .05, width * 1.35).dy, a.dx, a.dy);
      default:
        final a = p(0, 0), b = p(len, 0);
        final shoulder = shape == 3 ? .32 : .42;
        path
          ..moveTo(a.dx, a.dy)
          ..cubicTo(p(len * .15, -width * .9).dx, p(len * .15, -width * .9).dy, p(len * shoulder + .3, -width * 1.05).dx,
              p(len * shoulder + .3, -width * 1.05).dy, b.dx, b.dy)
          ..cubicTo(p(len * shoulder + .3, width * .95).dx, p(len * shoulder + .3, width * .95).dy, p(len * .15, width * .85).dx,
              p(len * .15, width * .85).dy, a.dx, a.dy);
    }
    return path;
  }

  void leaf(
    Offset at,
    double angle,
    double len,
    double width, {
    int shape = 0,
    int seed = 0,
    Color? tint,
    double fresh = 0,
  }) {
    if (len < .3) return;
    final hue = leafHue;
    final flutter = look.time == 0 ? 0 : .05 * sin(look.time * 1.9 + seed * 1.7);
    final hang = angle > 0 ? 1 : -1;
    final droopAngle = angle + hang * droop * .95 * (1 - .3 * (s / 7)) - hang * fold * .6 + flutter;
    final curl = (droop * .55 - fold * .2) * hang;
    final w = width * (1 - fold * .8) * (v < 1.5 ? .82 + v * .12 : 1);
    c.save();
    c.translate(at.dx, at.dy);
    c.rotate(droopAngle - pi / 2);
    final path = leafPath(len, w, shape: shape, curl: curl);
    final base = tint ?? (seed.isEven ? hue.mid : Color.lerp(hue.mid, hue.dark, .35)!);
    final top = Color.lerp(base, fresh > 0 ? const Color(0xFFA9E08A) : hue.light, .55 + fresh * .45)!;
    c.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(colors: [lit(_shade(base, -.04)), lit(top)]).createShader(Rect.fromLTWH(0, -w, len, w * 2)),
    );
    if (detail && len > 4) {
      final rib = Path()..moveTo(0, 0);
      for (var i = 1; i <= 6; i++) {
        final x = len * .9 * i / 6;
        rib.lineTo(x, curl * x * x / max(1, len));
      }
      c.drawPath(
        rib,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .28
          ..color = lit(_shade(base, .14)).withValues(alpha: .7),
      );
    }
    if (v < 2) {
      c.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .5
          ..color = lit(const Color(0xFF7A5428)).withValues(alpha: _clamp01((2 - v) * .55)),
      );
    }
    if (v < 1 && detail && len > 3) {
      for (var i = 0; i < 2; i++) {
        final x = len * (.35 + .3 * _hash(seed * 5 + i)), y = (_hash(seed + i * 9) - .5) * w * .8 + curl * x * x / max(1, len);
        c.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: .9 + _hash(seed + i) * .8, height: .7),
          Paint()..color = const Color(0xFF3A2A18).withValues(alpha: (1 - v) * .8),
        );
      }
    }
    c.restore();
  }

  void seed(Offset at, {required double size, double tilt = .3}) {
    if (size <= .05) return;
    c.save();
    c.translate(at.dx, at.dy);
    c.rotate(tilt);
    final r = size;
    switch (look.species) {
      case Species.oak:
        c.drawOval(Rect.fromCenter(center: Offset(0, r * .25), width: r * 1.5, height: r * 1.9), fill(const Color(0xFF9A6A3C)));
        c.drawOval(
          Rect.fromCenter(center: Offset(-r * .25, r * .1), width: r * .4, height: r * 1.1),
          Paint()..color = Colors.white.withValues(alpha: .18),
        );
        final cap = Path()
          ..moveTo(-r * .85, -r * .35)
          ..quadraticBezierTo(0, -r * 1.35, r * .85, -r * .35)
          ..quadraticBezierTo(0, -r * .05, -r * .85, -r * .35);
        c.drawPath(cap, fill(const Color(0xFF6B4A2E)));
        c.drawLine(Offset(0, -r * 1.0), Offset(r * .1, -r * 1.35), fill(const Color(0xFF5A3D25))..strokeWidth = r * .18);
      case Species.mango:
        c.drawOval(Rect.fromCenter(center: Offset.zero, width: r * 2.6, height: r * 1.5), fill(const Color(0xFFD9C29A)));
        for (var i = -2; i <= 2; i++) {
          c.drawLine(
            Offset(i * r * .35, -r * .55),
            Offset(i * r * .4, r * .55),
            Paint()
              ..strokeWidth = r * .08
              ..color = lit(const Color(0xFFB79C70)),
          );
        }
      case Species.sunflower:
        final shell = Path()
          ..moveTo(0, -r * 1.2)
          ..quadraticBezierTo(r * .9, -r * .2, 0, r * 1.1)
          ..quadraticBezierTo(-r * .9, -r * .2, 0, -r * 1.2);
        c.drawPath(shell, fill(const Color(0xFF2E2A26)));
        for (final x in [-.3, 0.0, .3]) {
          c.drawLine(
            Offset(x * r, -r * .8),
            Offset(x * r * .8, r * .8),
            Paint()
              ..strokeWidth = r * .12
              ..color = lit(const Color(0xFFE8E2D6)).withValues(alpha: .8),
          );
        }
      case Species.cactus || Species.bonsai:
        c.drawOval(Rect.fromCenter(center: Offset.zero, width: r * 1.4, height: r * 1.0), fill(const Color(0xFF3B2F25)));
        c.drawOval(Rect.fromCenter(center: Offset(r * 1.3, r * .3), width: r * .9, height: r * .7), fill(const Color(0xFF4A3B2E)));
    }
    c.restore();
  }

  void sprout({required double height, required double leafSize, double lean = .1, int shape = 2}) {
    final st = stem(height: height, lean: lean + droop * 1.4, wobble: .05, seed: 3);
    taper(st, 1.1, .7, const Color(0xFF7FAF5A));
    final tip = st.tip, a = st.angle(1);
    leaf(tip, a - .95, leafSize, leafSize * .5, shape: shape, seed: 1);
    leaf(tip, a + .95, leafSize * .95, leafSize * .48, shape: shape, seed: 2);
  }

  void _tree({required bool oak}) {
    final hue = leafHue;
    seed(const Offset(52, 76.2), size: 3.2 * (1 - ramp(s, .5, 1.6)), tilt: oak ? .5 : .15);
    if (s < .45) return;
    final trunkH = _curve(oak ? [0, 9, 17, 25, 31, 27, 28, 29] : [0, 9, 16, 24, 29, 25, 26, 27], s);
    final woody = ramp(s, 2.6, 4.4), canopy = ramp(s, 3.9, 5.4), herb = 1 - ramp(s, 4.3, 5.2);
    final st = stem(
      height: trunkH,
      lean: (.12 + droop * (1.5 - 1.3 * woody)) * (oak ? 1 : -1),
      wobble: .06 + .03 * woody,
      seed: oak ? 2 : 5,
    );
    final w0 = _lerp(1.1, oak ? 6.2 : 5.2, ramp(s, 1.5, 6.5)), w1 = _lerp(.7, 1.6, woody);
    final stemColor = Color.lerp(const Color(0xFF7DAA57), bark, woody)!;
    final full = v >= 3 ? 1.0 : _lerp(.58, 1, v / 3);
    final k = _lerp(.96, 1.12, ramp(s, 5, 7));
    final top = st.tip;
    final lumps = oak
        ? const [
            (0.0, -6.0, 15.0, 13.0),
            (-14.0, 1.0, 11.5, 10.0),
            (14.0, 0.0, 12.0, 10.5),
            (-6.0, -15.0, 10.5, 9.0),
            (8.0, -14.0, 11.0, 9.5),
            (-22.0, 7.0, 7.5, 6.5),
            (22.0, 6.0, 8.0, 6.5),
            (0.0, 4.0, 12.0, 8.0),
          ]
        : const [
            (0.0, -9.0, 14.0, 12.0),
            (-11.0, -1.0, 11.5, 10.5),
            (11.0, -2.0, 11.5, 10.5),
            (0.0, 3.0, 13.5, 9.5),
            (-5.0, -17.0, 9.5, 8.5),
            (6.0, -16.0, 9.5, 8.5),
            (-17.0, 6.0, 7.0, 6.0),
            (17.0, 5.0, 7.0, 6.0),
          ];
    final sagY = (1 - _clamp01(v / 3)) * 3.5;
    final crown = top + Offset(0, -6 * canopy + sagY);
    final branches = <_Stem>[];
    final branchGrow = ramp(s, 2.9, 4.6);
    if (branchGrow > 0) {
      for (final (i, (f, a, l)) in const [
        (.62, -.9, 13.0),
        (.7, .95, 13.0),
        (.84, -.55, 10.0),
        (.88, .6, 10.0),
        (.5, -1.15, 9.0),
      ].indexed) {
        if (!oak && i == 4) continue;
        final from = st.at(f);
        final b = stem(
          from: from,
          start: st.angle(f) + a * (oak ? 1 : .8),
          height: l * branchGrow * k * (oak ? 1 : .85),
          lean: -a * .35 + (a > 0 ? 1 : -1) * droop * .5,
          wobble: .06,
          seed: i + 7,
        );
        branches.add(b);
      }
    }
    if (canopy > 0) {
      for (final (i, (x, y, rx, ry)) in lumps.indexed) {
        final g = ramp(s, 3.9 + i * .1, 5.0 + i * .08) * full;
        if (g <= 0) continue;
        final at = crown + Offset(x * k, y * k + sagY * .3);
        blob(at, rx * k * g * 1.06, ry * k * g * (1 - sagY * .03), seed: i + 20, color: _shade(hue.dark, -.03), back: true);
      }
    }
    for (final b in branches) {
      taper(b, max(.6, w0 * .38), .5, stemColor);
    }
    taper(st, w0, w1, stemColor, shine: barkLight);
    if (woody > .3 && detail) _roots(w0, oak);
    if (herb > 0) {
      final pairs = oak ? 5 : 5;
      for (var i = 0; i < pairs; i++) {
        final appear = .9 + i * .5;
        final g = ramp(s, appear, appear + .55) * herb * (i >= 2 ? 1 - branchGrow * .75 : 1);
        if (g <= 0) continue;
        final h0 = i == 0 ? 8.0 : 7.0 + i * 5.0;
        final t = (h0 / max(trunkH, 1)).clamp(0.15, 1.0);
        final side = i.isEven ? 1.0 : -1.0;
        final size = (oak ? 8.0 : 9.0) * g * (i == 0 ? .85 : 1) * (1 - .2 * (h0 / 36));
        leaf(st.at(t), st.angle(t) + side * (oak ? 1.3 : 1.05), size, size * (oak ? .44 : .26), shape: oak ? 1 : 3, seed: i);
      }
      final g = ramp(s, .5, 1.1) * herb;
      if (g > 0) {
        final a = st.angle(1);
        leaf(top, a - .5, 5.5 * g, 2.4 * g, shape: oak ? 0 : 3, seed: 30, fresh: look.recovering ? 1 : .4,
            tint: oak ? null : const Color(0xFF8E5A3A));
        leaf(top, a + .45, 5 * g, 2.2 * g, shape: oak ? 0 : 3, seed: 31, fresh: look.recovering ? 1 : .4,
            tint: oak ? null : const Color(0xFF9A6644));
      }
    }
    for (final (i, b) in branches.indexed) {
      final g = (1 - canopy * .85) * branchGrow;
      if (g <= .05) continue;
      for (var j = 0; j < 4; j++) {
        final t = j == 3 ? 1.0 : .5 + j * .22;
        final a = j == 3 ? 0.0 : (j.isEven ? 1.0 : -1.0);
        leaf(b.at(t), b.angle(t) + a, (oak ? 7.0 : 8.0) * g, (oak ? 3.1 : 2.1) * g, shape: oak ? 1 : 3, seed: i * 4 + j + 40);
      }
    }
    if (canopy > 0) {
      for (final (i, (x, y, rx, ry)) in lumps.indexed) {
        final g = ramp(s, 3.9 + i * .1, 5.0 + i * .08) * full;
        if (g <= 0) continue;
        final at = crown + Offset(x * k, y * k + sagY * .3);
        blob(at, rx * k * g, ry * k * g * (1 - sagY * .03), seed: i + 20, color: i.isEven ? hue.mid : _shade(hue.mid, -.03));
        if (detail) flecks(at, rx * k * g, ry * k * g, seed: i * 13, oak: oak);
      }
      if (!oak && detail) {
        for (var i = 0; i < 5; i++) {
          final at = crown + Offset((i - 2) * 7.0 * k, -16 * k + (i - 2).abs() * 3.0) ;
          final g = canopy * full * ramp(v, 1.5, 3);
          leaf(at, (i - 2) * .35, 4.5 * g, 1.4 * g, shape: 3, seed: 60 + i, tint: const Color(0xFFA8643C));
        }
      }
      if (oak && autumn && v >= 3) {
        for (var i = 0; i < 7; i++) {
          final (x, y, rx, ry) = lumps[i];
          final at = crown + Offset(x * k + (_hash(i + 70) - .5) * rx, y * k + (_hash(i + 80) - .5) * ry);
          leaf(at, (_hash(i) - .5) * 2, 3.6 * canopy, 1.6 * canopy, shape: 1, seed: 70 + i,
              tint: Color.lerp(const Color(0xFFD08A2E), const Color(0xFFB5562A), _hash(i + 5))!);
        }
      }
      if (v < 1) _rotSpots(crown, k);
      final flowers = ramp(s, 5.4, 6.1) * (v < 1 ? .35 : 1);
      if (flowers > 0) oak ? _catkins(crown, k, flowers) : _panicles(crown, k, flowers * (1 - .6 * ramp(s, 6.5, 7)));
      final fruit = ramp(s, 6.3, 7);
      if (fruit > 0) oak ? _acorns(crown, k, fruit) : _mangoes(crown, k, fruit);
    }
    if (look.recovering && s >= 1) sparkle(crown + Offset(10 * canopy, -12 * canopy - 2), 2.2);
    for (var i = 0; i < _fallCount; i++) {
      fallen.add((Offset(36 + 22 * _hash(i + 90), 77.6 + _hash(i + 91) * 1.2), _hash(i) * 3, _ill(hue.mid, v * .5)));
    }
    if (v < 1 && s >= 6.4) {
      fallen.add((const Offset(60, 77.8), -1, oak ? const Color(0xFF7A5A34) : const Color(0xFFB0693A)));
    }
  }

  int get _fallCount => v >= 1.8 || s < 1 ? 0 : ((1.8 - v) / 1.8 * (detail ? 5 : 3)).round();

  void _roots(double w, bool oak) {
    final p = fill(bark);
    for (final side in [-1.0, 1.0]) {
      final path = Path()
        ..moveTo(base.dx + side * w * .2, base.dy - 3)
        ..quadraticBezierTo(base.dx + side * w * .55, base.dy - .4, base.dx + side * w * 1.25, base.dy + .4)
        ..lineTo(base.dx + side * w * .2, base.dy + .4)
        ..close();
      c.drawPath(path, p);
    }
  }

  void blob(Offset center, double rx, double ry, {required int seed, required Color color, bool back = false}) {
    if (rx < .4) return;
    const n = 22;
    final pts = <Offset>[];
    for (var i = 0; i < n; i++) {
      final a = i / n * 2 * pi;
      final r = 1 + .08 * sin(a * 4 + seed) + .06 * sin(a * 7 + seed * 2.3) + .025 * sin(a * 11 + seed * .7);
      final flat = sin(a) > 0 ? .88 : 1.0;
      pts.add(center + Offset(cos(a) * rx * r, sin(a) * ry * r * flat));
    }
    final path = Path();
    for (var i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n];
      if (i == 0) path.moveTo(p1.dx, p1.dy);
      final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    path.close();
    final rect = Rect.fromCenter(center: center, width: rx * 2, height: ry * 2);
    final hue = leafHue;
    c.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.35, -.55),
          radius: 1.05,
          colors: back
              ? [lit(_shade(color, .02)), lit(_shade(color, -.04))]
              : [lit(Color.lerp(color, hue.light, .32)!), lit(color), lit(_shade(color, -.035))],
          stops: back ? null : const [0, .6, 1],
        ).createShader(rect),
    );
    if (!detail || rx < 4) return;
    final edge = back ? _shade(color, -.02) : Color.lerp(color, hue.dark, .35)!;
    for (var i = 0; i < n; i += 2) {
      final a = i / n * 2 * pi + .15;
      if (!back && sin(a) > .3) continue;
      final at = pts[i];
      c.save();
      c.translate(at.dx, at.dy);
      c.rotate(a + (_hash(seed + i) - .5) * .8);
      c.drawPath(leafPath(2.6 + _hash(seed * 3 + i) * 1.4, 1.1), Paint()..color = lit(edge));
      c.restore();
    }
  }

  void flecks(Offset center, double rx, double ry, {required int seed, required bool oak}) {
    final hue = leafHue;
    final count = (rx * .7).round().clamp(2, 10);
    for (var i = 0; i < count; i++) {
      final a = _hash(seed + i * 3) * 2 * pi, d = sqrt(_hash(seed + i * 7 + 1)) * .82;
      final at = center + Offset(cos(a) * rx * d, sin(a) * ry * d);
      final upper = sin(a) < 0;
      final color = upper ? Color.lerp(hue.light, hue.mid, .25)! : _shade(hue.dark, -.02);
      c.save();
      c.translate(at.dx, at.dy);
      c.rotate(_hash(seed + i) * 2 * pi);
      final len = oak ? 3.6 : 4.4, w = oak ? 1.7 : 1.0;
      c.drawPath(leafPath(len, w, shape: oak ? 0 : 3), Paint()..color = lit(color).withValues(alpha: upper ? .55 : .35));
      c.restore();
    }
  }

  void _rotSpots(Offset crown, double k) {
    for (var i = 0; i < 7; i++) {
      final at = crown + Offset((_hash(i + 101) - .5) * 30 * k, (_hash(i + 111) - .3) * 18 * k);
      c.drawOval(
        Rect.fromCenter(center: at, width: 1.6 + _hash(i) * 1.6, height: 1.1 + _hash(i + 1)),
        Paint()..color = const Color(0xFF3B2C1A).withValues(alpha: (1 - v) * .55),
      );
    }
  }

  List<Offset> _spots(Offset crown, double k, int count, int seed, {double spread = 1, double lift = 0}) => [
    for (var i = 0; i < count; i++)
      crown +
          Offset(
            (_hash(seed + i * 2) - .5) * 38 * k * spread,
            ((_hash(seed + i * 5 + 1) - .5) * 20 + lift) * k,
          ),
  ];

  void _catkins(Offset crown, double k, double g) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..strokeCap = StrokeCap.round
      ..color = lit(Color.lerp(const Color(0xFFD8CF7A), const Color(0xFF8E7B4A), _clamp01(1 - v / 2))!).withValues(alpha: .85 * g);
    for (final (i, at) in _spots(crown, k, detail ? 10 : 5, 200, lift: 5).indexed) {
      final bend = (_hash(i + 7) - .5) * 1.6;
      c.drawPath(
        Path()
          ..moveTo(at.dx, at.dy)
          ..quadraticBezierTo(at.dx + bend, at.dy + 1.6 * g, at.dx + bend * .4, at.dy + 3.4 * g),
        p,
      );
    }
  }

  void _acorns(Offset crown, double k, double g) {
    final count = ((detail ? 9 : 5) * (v < 1 ? .3 : 1)).round();
    for (final at in _spots(crown, k, count, 300, lift: 5)) {
      final r = 1.25 * g;
      c.drawOval(Rect.fromCenter(center: at + Offset(0, r * .5), width: r * 1.5, height: r * 1.9),
          fill(Color.lerp(const Color(0xFF8DA24E), const Color(0xFF9A6A3C), ramp(s, 6.6, 7))!));
      c.drawOval(Rect.fromCenter(center: at - Offset(0, r * .25), width: r * 1.7, height: r * .9), fill(const Color(0xFF6B4A2E)));
    }
  }

  void _panicles(Offset crown, double k, double g) {
    final color = Color.lerp(const Color(0xFFF3E3C0), const Color(0xFFB59A6E), _clamp01(1 - v / 2))!;
    for (final (i, at) in _spots(crown, k, detail ? 7 : 4, 400, spread: .9, lift: -7).indexed) {
      c.drawLine(at, at + Offset(0, -5 * g), Paint()
        ..strokeWidth = .35
        ..color = lit(const Color(0xFF9A7A4A)).withValues(alpha: g));
      for (var j = 0; j < (detail ? 9 : 5); j++) {
        final y = -j / 9 * 5.2 * g, spread = (1 - j / 10) * 1.5 * g;
        final x = (_hash(i * 11 + j) - .5) * 2 * spread;
        c.drawCircle(at + Offset(x, y), (.42 + .2 * _hash(i + j)) * g, fill(j.isEven ? color : _shade(color, -.05)));
      }
    }
  }

  void _mangoes(Offset crown, double k, double g) {
    final accent = look.dark ? const Color(0xFFF0753F) : const Color(0xFFE2602B);
    final count = ((detail ? 6 : 4) * (v < 1 ? .35 : 1)).round();
    for (final (i, at) in _spots(crown, k, count, 500, spread: .8, lift: 7).indexed) {
      final hang = 1.5 + _hash(i + 3) * 3.5;
      final end = at + Offset(.4, hang * g);
      c.drawLine(at, end, Paint()
        ..strokeWidth = .45
        ..color = lit(const Color(0xFF5B6B34)));
      final r = Rect.fromCenter(center: end + Offset(0, 2.3 * g), width: 3.2 * g, height: 4.8 * g);
      final ripe = Color.lerp(const Color(0xFF9BB04A), accent, ramp(s, 6.5, 7))!;
      c.drawOval(
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-.4, -.5),
            colors: [lit(Color.lerp(ripe, const Color(0xFFFFD27A), .45)!), lit(ripe), lit(_shade(ripe, -.1))],
            stops: const [0, .5, 1],
          ).createShader(r),
      );
    }
  }

  void sparkle(Offset at, double size) {
    final twinkle = look.time == 0 ? 1.0 : .75 + .25 * sin(look.time * 3);
    final r = size * twinkle;
    final star = Path()
      ..moveTo(at.dx, at.dy - r)
      ..quadraticBezierTo(at.dx, at.dy, at.dx + r, at.dy)
      ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy + r)
      ..quadraticBezierTo(at.dx, at.dy, at.dx - r, at.dy)
      ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy - r);
    c.drawPath(star, Paint()..color = (look.dark ? const Color(0xFFD8F7C8) : const Color(0xFF6CC266)).withValues(alpha: .95));
  }

  void _sunflower() {
    final hue = leafHue;
    seed(const Offset(51, 76.4), size: 2.4 * (1 - ramp(s, .5, 1.5)), tilt: 1.2);
    if (s < .45) return;
    final height = _curve([0, 9, 18, 31, 42, 50, 53, 54], s);
    final woody = ramp(s, 3, 5);
    final headWeight = ramp(s, 6.3, 7) * .35;
    final st = stem(
      height: height,
      lean: .08 + droop * (1.7 - .9 * woody) + headWeight * .5,
      wobble: .03,
      seed: 4,
      bend: 1,
    );
    final stemColor = Color.lerp(const Color(0xFF7FAF5A), const Color(0xFF6F8F45), woody)!;
    taper(st, _lerp(1.1, 3.2, ramp(s, 1, 5)), _lerp(.7, 1.6, woody), _ill(stemColor, v), shine: const Color(0xFFB9D88C));
    final coty = ramp(s, .5, 1.1) * (1 - ramp(s, 3.2, 4.4));
    if (coty > 0) {
      final t = min(1.0, 8 / max(height, 1));
      leaf(st.at(t), st.angle(t) - 1.1, 5 * coty, 2.4 * coty, shape: 0, seed: 1);
      leaf(st.at(t), st.angle(t) + 1.1, 5 * coty, 2.4 * coty, shape: 0, seed: 2);
    }
    for (var i = 0; i < 8; i++) {
      final appear = 1.5 + i * .4;
      final g = ramp(s, appear, appear + .6);
      if (g <= 0) continue;
      final h0 = 10.0 + i * 5.2;
      if (h0 > height - 2) continue;
      final t = h0 / height, side = i.isEven ? 1.0 : -1.0;
      final size = _lerp(8, 5.2, i / 8) * g, out = st.angle(t) + side * (1.15 + droop * .6);
      final from = st.at(t), stalk = from + Offset(sin(out), -cos(out)) * 2.6 * g;
      c.drawLine(from, stalk, Paint()
        ..strokeWidth = .6
        ..strokeCap = StrokeCap.round
        ..color = lit(_ill(stemColor, v)));
      leaf(stalk, out - side * .15, size, size * .5, shape: 2, seed: i + 3);
    }
    final tip = st.tip, a = st.angle(1);
    final bud = ramp(s, 4.4, 5.2), bloom = ramp(s, 5.4, 6.2), seeds = ramp(s, 6.3, 7);
    if (bud <= 0 || s < 4) {
      final g = ramp(s, 1.2, 2);
      if (g > 0) {
        leaf(tip, a - .4, 4 * g, 2 * g, shape: 2, seed: 20, fresh: look.recovering ? 1 : .5);
        leaf(tip, a + .4, 3.6 * g, 1.8 * g, shape: 2, seed: 21, fresh: look.recovering ? 1 : .5);
      }
      if (look.recovering) sparkle(tip + const Offset(4, -4), 2);
      return;
    }
    final nod = a + droop * 1.9 + headWeight + fold * 1.5 + .25 * bloom;
    c.save();
    c.translate(tip.dx, tip.dy);
    c.rotate(nod);
    final r = _lerp(4.5, 15.5, bloom) * (1 + .1 * seeds);
    final tilt = _clamp01((droop * 1.2 + headWeight + fold * 1.5) / 1.1);
    c.translate(0, -2 + r * .25 * tilt);
    c.scale(1, 1 - .5 * tilt);
    if (bloom < 1) {
      final g = bud * (1 - bloom);
      for (var i = 0; i < 11; i++) {
        c.save();
        c.rotate(i / 11 * 2 * pi);
        c.drawPath(leafPath(5.6 * g, 1.7 * g), fill(i.isEven ? hue.mid : hue.dark));
        c.restore();
      }
      c.drawCircle(Offset.zero, 3.4 * g, fill(_shade(hue.dark, -.03)));
    }
    if (bloom > 0) {
      c.scale(1, .9);
      final petal = Color.lerp(
        Color.lerp(const Color(0xFFF2B33A), const Color(0xFFC9A45A), _clamp01(1 - v / 2.5))!,
        const Color(0xFF8C6A3A),
        seeds * .6 + (v < 1 ? .4 : 0),
      )!;
      final count = (v < 1 ? 11 : 22) - (seeds * 8).round();
      for (var i = 0; i < count; i++) {
        c.save();
        c.rotate(i / count * 2 * pi + (i.isEven ? 0 : .07));
        final len = r * (i.isEven ? 1.0 : .9) * bloom * (1 - seeds * .25);
        final droopP = (v < 2 ? (2 - v) * .25 : 0) + seeds * .2;
        c.drawPath(
          leafPath(len, len * .25, curl: droopP * 1.2),
          fill(i.isEven ? petal : _shade(petal, -.05))..color = fill(i.isEven ? petal : _shade(petal, -.05)).color.withValues(alpha: _clamp01(bloom * 1.4)),
        );
        c.restore();
      }
      final center = Color.lerp(const Color(0xFF5A3A1E), const Color(0xFF3A2614), seeds)!;
      final cr = r * .48 * (1 + seeds * .4);
      c.drawCircle(Offset.zero, cr, fill(center));
      if (detail) {
        for (var i = 0; i < 60; i++) {
          final d = sqrt(i / 60) * cr * .92, ang = i * 2.39996;
          c.drawCircle(Offset(cos(ang) * d, sin(ang) * d), .32, fill(i.isEven ? const Color(0xFF7A5228) : const Color(0xFF2A1A0E)));
        }
      }
      c.drawCircle(
        Offset(-cr * .3, -cr * .3),
        cr * .45,
        Paint()..color = Colors.white.withValues(alpha: .07),
      );
    }
    c.restore();
    if (look.recovering) sparkle(tip + Offset(r + 3, -r), 2.2);
    for (var i = 0; i < _fallCount; i++) {
      fallen.add((Offset(38 + 24 * _hash(i + 50), 77.6 + _hash(i + 52)), _hash(i) * 3, _ill(hue.mid, v * .5)));
    }
    if (v < 1 && bloom > .5) {
      for (var i = 0; i < 3; i++) {
        fallen.add((Offset(44 + i * 6.0, 78.2), -2, const Color(0xFFB08A45)));
      }
    }
  }

  void _cactus() {
    final hue = leafHue;
    seed(const Offset(50, 76.6), size: 2.2 * (1 - ramp(s, .4, 1)), tilt: 0);
    if (s < .4) return;
    final slump = droop;
    final soft = v < 1.5 ? (1.5 - v) / 1.5 : 0.0;
    final pads = <(int, double, double, double, double)>[
      (-1, 0, 1.0, .5, 0),
      (0, -.75, .7, 3.5, 0),
      (0, .7, .68, 3.85, 0),
      (1, -.35, .56, 4.6, 0),
      (2, .45, .56, 4.95, 0),
      (0, .05, .5, 5.3, 0),
    ];
    final mainH = _curve([0, 5, 10, 18, 24, 27, 29, 30], s);
    final frames = <(Offset, double, double, double)>[];
    for (final (i, (parent, angle, scale, appear, _)) in pads.indexed) {
      final g = i == 0 ? 1.0 : ramp(s, appear, appear + .8);
      if (g <= 0) {
        frames.add((Offset.zero, 0, 0, 0));
        continue;
      }
      final h = (i == 0 ? mainH : mainH * scale * g) * (1 - soft * .12);
      final w = h * (i == 0 ? _lerp(.95, .62, ramp(s, 1, 3)) : .64);
      Offset at;
      double a;
      if (parent < 0) {
        at = base + const Offset(0, .5);
        a = (droop * .25) * (s.floor().isEven ? 1 : -1);
      } else {
        final (pc, pa, ph, pw) = frames[parent];
        final local = Offset(angle.abs() < .2 ? 0 : (angle > 0 ? 1 : -1) * pw * .27, -ph * .9);
        at = pc + Offset(local.dx * cos(pa) - local.dy * sin(pa), local.dx * sin(pa) + local.dy * cos(pa));
        a = pa + angle * (1 + slump * .9) + (angle > 0 ? 1 : -1) * slump * .55;
      }
      frames.add((at, a, h, w));
    }
    for (final (i, (at, a, h, w)) in frames.indexed) {
      if (h <= 0) continue;
      c.save();
      c.translate(at.dx, at.dy);
      c.rotate(a);
      final rect = Rect.fromLTRB(-w / 2, -h, w / 2, 0);
      final pad = Path()
        ..moveTo(0, 0)
        ..cubicTo(-w * .62, -h * .05, -w * .58, -h * .95, 0, -h)
        ..cubicTo(w * .6, -h * .95, w * .64, -h * .05, 0, 0)
        ..close();
      final color = i.isEven ? hue.mid : _shade(hue.mid, -.03);
      c.drawPath(
        pad,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [lit(Color.lerp(color, hue.light, .45)!), lit(color), lit(_shade(color, -.08))],
            stops: const [0, .45, 1],
          ).createShader(rect),
      );
      c.drawPath(
        pad,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .4
          ..color = lit(_shade(hue.dark, -.04)).withValues(alpha: .6),
      );
      if (v < 2.5 && detail) {
        final wrinkle = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .3
          ..color = lit(_shade(hue.dark, -.05)).withValues(alpha: _clamp01((2.5 - v) / 2) * .7);
        for (var j = 1; j <= 2; j++) {
          c.drawPath(
            Path()
              ..moveTo(-w * .18 * j, -h * .15)
              ..quadraticBezierTo(-w * .24 * j, -h * .5, -w * .16 * j, -h * .85),
            wrinkle,
          );
        }
      }
      if (v < 1) {
        final rot = Rect.fromCenter(center: Offset(w * .05, -h * .14), width: w * .7, height: h * .26);
        c.drawOval(
          rot,
          Paint()
            ..shader = RadialGradient(
              colors: [const Color(0xFF3E2E1A).withValues(alpha: (1 - v) * .75), const Color(0x003E2E1A)],
            ).createShader(rot),
        );
      }
      final areoles = detail ? (h * w / 22).round().clamp(3, 14) : 0;
      for (var j = 0; j < areoles; j++) {
        final x = (_hash(i * 31 + j) - .5) * w * .72, y = -h * (.12 + .78 * _hash(i * 17 + j * 3));
        final inside = (x * x) / (w * w * .2) + pow((y + h / 2) / (h * .5), 2) < 1;
        if (!inside) continue;
        c.drawCircle(Offset(x, y), .45, fill(const Color(0xFFE9E2C8)));
        final spine = Paint()
          ..strokeWidth = .22
          ..strokeCap = StrokeCap.round
          ..color = lit(const Color(0xFFF4F0E2)).withValues(alpha: .9);
        c.drawLine(Offset(x, y), Offset(x - 1.1, y - .7), spine);
        c.drawLine(Offset(x, y), Offset(x + 1.0, y - .9), spine);
      }
      c.restore();
    }
    final tops = <Offset>[
      for (final (i, (at, a, h, _)) in frames.indexed)
        if (h > 0 && (i >= 1 || frames.length < 2 || frames[1].$3 == 0)) at + Offset(sin(a) * h * .98, -cos(a) * h * .98),
    ];
    final flowers = ramp(s, 5.4, 6.1) * (v < 1 ? .4 : 1), fruit = ramp(s, 6.3, 7);
    for (final (i, top) in tops.indexed) {
      if (flowers > 0 && (fruit < .6 || i.isEven)) {
        blossom(top + Offset((i - 1) * .8, -.6), 2.6 * flowers, const Color(0xFFF7B9A0), const Color(0xFFF2D06B), count: 8);
      }
      if (fruit > 0 && i.isOdd || fruit > 0 && tops.length == 1) {
        final r = Rect.fromCenter(center: top + Offset(1.8, .4), width: 2.6 * fruit, height: 3.6 * fruit);
        c.drawOval(r, fill(Color.lerp(const Color(0xFF9BB04A), const Color(0xFFD9467A), fruit)!));
        c.drawCircle(r.center - Offset(.4, .8), .45 * fruit, Paint()..color = Colors.white.withValues(alpha: .3));
      }
    }
    if (look.recovering && tops.isNotEmpty) {
      final top = tops.first;
      c.drawCircle(top + const Offset(0, -.6), 1.4, fill(const Color(0xFF9EDB7E)));
      sparkle(top + const Offset(3.5, -3.5), 2);
    }
    if (v < 1 && s >= 3.5) fallen.add((const Offset(60, 78), -3, hue.mid));
  }

  void blossom(Offset at, double r, Color petal, Color heart, {int count = 5}) {
    if (r < .2) return;
    final tone = Color.lerp(petal, const Color(0xFFB49272), _clamp01(1 - v / 1.5))!;
    for (var i = 0; i < count; i++) {
      final a = i / count * 2 * pi + .3;
      c.drawOval(
        Rect.fromCenter(center: at + Offset(cos(a), sin(a)) * r * .55, width: r * .9, height: r * .9),
        fill(i.isEven ? tone : _shade(tone, -.04)),
      );
    }
    c.drawCircle(at, r * .32, fill(heart));
  }

  void _bonsaiTree() {
    final hue = leafHue;
    seed(const Offset(50, 77.8), size: 2.2 * (1 - ramp(s, .4, 1.2)), tilt: .2);
    if (s < .4) return;
    final shaped = ramp(s, 2.4, 3.6);
    final height = _curve([0, 7, 12, 22, 27, 30, 32, 33], s);
    final w0 = _lerp(.9, 6.5, ramp(s, 1.5, 6.8));
    final trunk = <Offset>[], angles = <double>[];
    const n = 16;
    var p = const Offset(50, 79);
    var a = 0.0;
    trunk.add(p);
    angles.add(0);
    for (var i = 1; i <= n; i++) {
      final t = i / n;
      a = shaped * (-.75 * sin(t * pi * 1.25) + .35 * t) + (1 - shaped) * .08 * sin(t * 3) + droop * .6 * t * (1 - shaped * .6);
      p = p + Offset(sin(a), -cos(a)) * (height / n);
      trunk.add(p);
      angles.add(a);
    }
    final st = _Stem(trunk, angles);
    final pads = const [
      (.42, -1.0, 15.0, 19.0, 6.5, 3.3),
      (.66, 1.0, 13.0, 16.0, 6.0, 4.0),
      (.95, -.2, 4.0, 20.0, 7.5, 4.6),
      (.25, 1.0, 10.0, 12.0, 5.0, 5.5),
    ];
    final full = v >= 3 ? 1.0 : _lerp(.6, 1, v / 3);
    final sagY = (1 - _clamp01(v / 3)) * 2.5;
    final branchColor = Color.lerp(const Color(0xFF7DAA57), bark, ramp(s, 2, 3.6))!;
    final centers = <(Offset, double, double, double)>[];
    for (final (i, (t, side, reach, pw, ph, appear)) in pads.indexed) {
      final g = ramp(s, appear, appear + .8);
      if (g <= 0) continue;
      final from = st.at(t);
      final b = stem(
        from: from,
        start: side * 1.25,
        height: reach * g,
        lean: -side * .5 + side * droop * .4,
        wobble: .1,
        seed: i + 3,
      );
      taper(b, max(.6, w0 * .3), .5, branchColor);
      centers.add((b.tip + Offset(0, sagY), pw * g * full, ph * g * full, g));
    }
    final grow = ramp(s, 5.2, 7) * .25;
    for (final (i, (at, pw, ph, _)) in centers.indexed) {
      blob(at + const Offset(.6, 1.4), pw * (1 + grow) * .55, ph * .62, seed: i + 50, color: _shade(hue.dark, -.04), back: true);
    }
    taper(st, w0, max(.6, w0 * .32), branchColor, shine: barkLight);
    if (s >= 4 && detail) _roots(w0 * .9, true);
    final leaves = 1 - ramp(s, 3.6, 4.6);
    if (leaves > 0) {
      for (var i = 0; i < 5; i++) {
        final g = ramp(s, .6 + i * .45, 1.2 + i * .45) * leaves;
        if (g <= 0) continue;
        final t = (.45 + i * .14).clamp(0.0, 1.0);
        leaf(st.at(t), st.angle(t) + (i.isEven ? 1.0 : -1.0), 4.5 * g, 2.2 * g, seed: i);
      }
      final g = ramp(s, .5, 1) * leaves;
      leaf(st.tip, st.angle(1) - .5, 4 * g, 2 * g, seed: 9, fresh: look.recovering ? 1 : .3);
      leaf(st.tip, st.angle(1) + .5, 3.6 * g, 1.8 * g, seed: 10, fresh: look.recovering ? 1 : .3);
    }
    for (final (i, (at, pw, ph, _)) in centers.indexed) {
      pad(at, pw * (1 + grow), ph * (1 + grow * .6), seed: i + 60);
    }
    if (v < 1) {
      for (final (at, pw, _, _) in centers) {
        for (var j = 0; j < 3; j++) {
          c.drawOval(
            Rect.fromCenter(center: at + Offset((_hash(j + pw.round()) - .5) * pw, -.5 + j * .4), width: 1.6, height: 1),
            Paint()..color = const Color(0xFF3B2C1A).withValues(alpha: (1 - v) * .55),
          );
        }
      }
    }
    final bloom = ramp(s, 6.2, 7) * (v < 1 ? .35 : 1);
    if (bloom > 0) {
      for (final (i, (at, pw, ph, _)) in centers.indexed) {
        for (var j = 0; j < (detail ? 6 : 3); j++) {
          final x = (_hash(i * 9 + j) - .5) * pw * 1.6, y = -ph * (.15 + .5 * _hash(i * 4 + j * 7));
          blossom(at + Offset(x, y), 1.4 * bloom, const Color(0xFFF6C6CF), const Color(0xFFE88AA0));
        }
      }
    }
    if (look.recovering) sparkle(st.tip + const Offset(6, -8), 2);
    for (var i = 0; i < _fallCount; i++) {
      fallen.add((Offset(24 + 50 * _hash(i + 70), 79 + _hash(i + 71) * 1.2), _hash(i) * 3, _ill(hue.mid, v * .5)));
    }
  }

  void pad(Offset at, double w, double h, {required int seed}) {
    if (w < .5) return;
    final hue = leafHue;
    final path = Path()..moveTo(at.dx - w, at.dy + h * .25);
    const bumps = 5;
    for (var i = 0; i < bumps; i++) {
      final x0 = at.dx - w + i * 2 * w / bumps, x1 = x0 + 2 * w / bumps;
      final lift = h * (.75 + .3 * _hash(seed + i)) * (1 - pow(((x0 + x1) / 2 - at.dx) / w, 2) * .55);
      path.quadraticBezierTo((x0 + x1) / 2, at.dy - lift * 1.3, x1, at.dy - lift * .35 + h * .1);
    }
    path
      ..quadraticBezierTo(at.dx + w * 1.02, at.dy + h * .5, at.dx + w * .6, at.dy + h * .55)
      ..quadraticBezierTo(at.dx, at.dy + h * .75, at.dx - w * .6, at.dy + h * .55)
      ..quadraticBezierTo(at.dx - w * 1.04, at.dy + h * .5, at.dx - w, at.dy + h * .25)
      ..close();
    final rect = Rect.fromCenter(center: at, width: w * 2, height: h * 2);
    c.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [lit(hue.light), lit(hue.mid), lit(_shade(hue.dark, -.04))],
          stops: const [0, .45, 1],
        ).createShader(rect),
    );
    if (detail) {
      for (var i = 0; i < (w * .9).round(); i++) {
        final x = at.dx + (_hash(seed * 7 + i) - .5) * w * 1.6, y = at.dy - h * (.1 + .55 * _hash(seed + i * 3));
        c.drawCircle(Offset(x, y), .55, Paint()..color = lit(Color.lerp(hue.light, Colors.white, .15)!).withValues(alpha: .45));
      }
    }
  }

  void _fallen() {
    for (final (i, (at, angle, color)) in fallen.indexed) {
      if (angle == -1) {
        c.drawOval(Rect.fromCenter(center: at, width: 3, height: 2.4), fill(color));
        continue;
      }
      if (angle == -2) {
        c.save();
        c.translate(at.dx, at.dy);
        c.rotate(.3 * i);
        c.drawPath(leafPath(3, .6), fill(color));
        c.restore();
        continue;
      }
      if (angle == -3) {
        c.save();
        c.translate(at.dx, at.dy);
        c.rotate(1.35);
        c.drawOval(const Rect.fromLTRB(-2.8, -1.8, 2.8, 1.8), fill(_shade(color, -.08)));
        c.restore();
        continue;
      }
      c.save();
      c.translate(at.dx, at.dy);
      c.rotate(angle);
      c.scale(1, .45);
      c.drawPath(
        leafPath(3.8, 1.6, shape: look.species == Species.oak ? 1 : 0),
        fill(Color.lerp(color, const Color(0xFF9A6B35), .5)!),
      );
      c.restore();
    }
  }

  void _effects() {
    final hue = leafHue;
    if (look.fall > 0 && look.fall < 1) {
      for (var i = 0; i < 2; i++) {
        final t = _clamp01(look.fall * 1.3 - i * .3);
        if (t <= 0 || t >= 1) continue;
        final start = Offset(i == 0 ? 38 : 62, 77 - max(12, _height * .7));
        final at = Offset(start.dx + sin(t * 7 + i) * 4, _lerp(start.dy, 77.5, t));
        c.save();
        c.translate(at.dx, at.dy);
        c.rotate(t * 5 + i);
        c.drawPath(
          leafPath(3.6, 1.5, shape: look.species == Species.oak ? 1 : 0),
          fill(Color.lerp(hue.mid, const Color(0xFF9A6B35), .55)!)..color = lit(Color.lerp(hue.mid, const Color(0xFF9A6B35), .55)!).withValues(alpha: 1 - t * t),
        );
        c.restore();
      }
    }
    if (look.flies >= 0) {
      final top = 77 - max(14, _height * .75);
      for (var i = 0; i < 3; i++) {
        final t = look.flies * (.55 + i * .17) + i * 2.1;
        final at = Offset(50 + sin(t * 1.3) * (14 + i * 4), top + cos(t * 1.9 + i) * 6 + i * 4);
        c.drawCircle(at, .55, Paint()..color = (look.dark ? const Color(0xFFCFCBB8) : const Color(0xFF3A362C)).withValues(alpha: .75));
        final wing = Paint()..color = (look.dark ? Colors.white : const Color(0xFF8A8F98)).withValues(alpha: .35);
        final flap = .4 + .4 * sin(look.flies * 40 + i);
        c.drawOval(Rect.fromCenter(center: at + Offset(-.6, -.5 * flap), width: .9, height: .6), wing);
        c.drawOval(Rect.fromCenter(center: at + Offset(.6, -.5 * flap), width: .9, height: .6), wing);
      }
    }
    if (look.rain > 0 && look.rain < 1) {
      final fade = sin(look.rain * pi);
      final drop = Paint()
        ..strokeWidth = .55
        ..strokeCap = StrokeCap.round
        ..color = (look.dark ? const Color(0xFFBFD6FF) : const Color(0xFF6E93D6)).withValues(alpha: .55 * fade);
      for (var i = 0; i < 18; i++) {
        final x = 18 + _hash(i * 3 + 7) * 64;
        final speed = .9 + _hash(i + 5) * .5;
        final y = ((look.rain * 3.2 * speed + _hash(i)) % 1) * 80 - 6;
        if (y > 74) continue;
        c.drawLine(Offset(x, y), Offset(x - .6, y + 3.2), drop);
      }
    }
    if (look.burst > 0 && look.burst < 1) {
      final t = look.burst, center = Offset(50, 77 - max(10, _height * .8));
      for (var i = 0; i < 12; i++) {
        final a = i / 12 * 2 * pi + _hash(i) * .4;
        final d = 6 + 22 * Curves.easeOutCubic.transform(t) * (.7 + _hash(i + 3) * .5);
        final at = center + Offset(cos(a), sin(a) * .8) * d + Offset(0, 8 * t * t);
        final alpha = (1 - t) * .95;
        if (i.isEven) {
          c.save();
          c.translate(at.dx, at.dy);
          c.rotate(a + t * 3);
          c.drawPath(leafPath(3.2 * (1 - t * .4), 1.3), Paint()..color = lit(hue.light).withValues(alpha: alpha));
          c.restore();
        } else {
          final r = 1.6 * (1 - t * .5);
          final star = Path()
            ..moveTo(at.dx, at.dy - r)
            ..quadraticBezierTo(at.dx, at.dy, at.dx + r, at.dy)
            ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy + r)
            ..quadraticBezierTo(at.dx, at.dy, at.dx - r, at.dy)
            ..close();
          c.drawPath(star, Paint()..color = const Color(0xFFFFE6A8).withValues(alpha: alpha));
        }
      }
    }
  }

  double get _height => switch (look.species) {
    Species.oak => _curve([0, 9, 17, 25, 32, 58, 60, 62], s),
    Species.mango => _curve([0, 9, 16, 24, 30, 55, 57, 58], s),
    Species.sunflower => _curve([0, 9, 18, 31, 42, 50, 53, 54], s),
    Species.cactus => _curve([0, 5, 10, 18, 30, 36, 40, 42], s),
    Species.bonsai => _curve([0, 7, 12, 22, 30, 38, 40, 41], s),
  };
}
