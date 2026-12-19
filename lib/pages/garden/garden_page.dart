import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/garden/garden.dart';
import '../../controllers/garden/rings.dart';
import '../../controllers/garden/timeline.dart';
import '../../controllers/goals.dart';
import '../../controllers/habits.dart';
import '../../controllers/plant.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/plant.dart';
import '../../widgets/widgets.dart';
import '../goals/goal_detail_page.dart';
import '../habits/habit_detail_page.dart';
import 'rings.dart';

Future<void> openGarden(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const GardenPage()));

void openGardenEntry(BuildContext context, GardenEntry entry) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => entry.isHabit ? HabitDetailPage(entry.id) : GoalDetailPage(entry.id)),
);

class GardenPage extends StatelessWidget {
  const GardenPage({super.key, this.now});

  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), at = (now ?? wallClock)();
    final habits = HabitsController(db, now: () => at).habits(), goals = db.goals.views();
    final entries = gardenEntries(habits, goals, at), harvest = harvestEntries(goals, at);
    final name = db.auth.name, c = context.colors;
    return Scaffold(
      body: PageBody(
        bar: const GlassAppBar(large: false, title: Text('Garden')),
        children: [
          Semantics(header: true, child: Text(gardenTitle(name), style: context.text.displaySmall)),
          const SizedBox(height: 6),
          Text(gardenSummary(entries), style: context.text.titleSmall?.copyWith(color: c.text2)),
          const SizedBox(height: Space.xs),
          Text(gardenLine(entries, at, name: name), style: context.text.bodyMedium?.copyWith(color: c.text2)),
          const SizedBox(height: Space.xl),
          if (entries.isEmpty)
            const EmptyState(
              icon: Icons.local_florist_outlined,
              title: 'Nothing planted yet',
              message: 'Every habit and goal you add grows here, one check-in at a time.',
            )
          else
            GardenScene(entries, now: at),
          const SizedBox(height: Space.section),
          HarvestShelf(harvest, now: at),
        ],
      ),
    );
  }
}

class _Sky extends CustomPainter {
  const _Sky(this.light, this.dark);

  final DayLight light;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final (top, alpha) = switch (light) {
      DayLight.dawn => (const Color(0xFFFFC7A1), dark ? .10 : .30),
      DayLight.day => (const Color(0xFFCFE2FF), dark ? .06 : .32),
      DayLight.golden => (const Color(0xFFFFB877), dark ? .10 : .30),
      DayLight.night => (const Color(0xFF3A4C86), dark ? .22 : .20),
    };
    final band = Rect.fromLTWH(0, 0, size.width, min(size.height, 260));
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top.withValues(alpha: alpha), top.withValues(alpha: 0)],
        ).createShader(band),
    );
    if (light == DayLight.night) {
      final moon = Offset(size.width - 38, 30);
      canvas.drawCircle(
        moon,
        46,
        Paint()
          ..shader = RadialGradient(
            colors: [const Color(0xFFDDE6FF).withValues(alpha: dark ? .14 : .32), const Color(0x00DDE6FF)],
          ).createShader(Rect.fromCircle(center: moon, radius: 46)),
      );
      canvas.drawCircle(moon, 7, Paint()..color = const Color(0xFFF1F3FF).withValues(alpha: dark ? .7 : .95));
      final stars = Paint()..color = (dark ? Colors.white : const Color(0xFF5B6FA8)).withValues(alpha: dark ? .45 : .35);
      for (var i = 0; i < 14; i++) {
        final x = (sin(i * 12.9898) * 43758.5453).abs() % 1 * size.width;
        final y = (sin(i * 78.233) * 12543.123).abs() % 1 * 110 + 6;
        if ((Offset(x, y) - moon).distance < 30) continue;
        canvas.drawCircle(Offset(x, y), i % 4 == 0 ? 1.1 : .7, stars);
      }
    } else {
      final sun = light == DayLight.day ? Offset(size.width - 44, 26) : Offset(light == DayLight.dawn ? 34 : size.width - 30, 60);
      canvas.drawCircle(
        sun,
        70,
        Paint()
          ..shader = RadialGradient(
            colors: [
              (light == DayLight.day ? const Color(0xFFFFF4D6) : const Color(0xFFFFD2A0)).withValues(alpha: dark ? .10 : .55),
              const Color(0x00FFF4D6),
            ],
          ).createShader(Rect.fromCircle(center: sun, radius: 70)),
      );
    }
  }

  @override
  bool shouldRepaint(_Sky old) => old.light != light || old.dark != dark;
}

class _Ground extends CustomPainter {
  const _Ground(this.dark, this.seed);

  final bool dark;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, top = 6.0;
    final soil = Path()
      ..moveTo(0, top + 3)
      ..cubicTo(w * .25, top - 2, w * .55, top + 5, w * .8, top)
      ..quadraticBezierTo(w * .92, top - 2, w, top + 2)
      ..lineTo(w, size.height)
      ..lineTo(0, size.height)
      ..close();
    final rect = Offset.zero & size;
    canvas.drawPath(
      soil,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? [const Color(0xFF3B2E23), const Color(0xFF3B2E23).withValues(alpha: 0)]
              : [const Color(0xFFCDB394), const Color(0xFFCDB394).withValues(alpha: 0)],
        ).createShader(rect),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, top + 3)
        ..cubicTo(w * .25, top - 2, w * .55, top + 5, w * .8, top)
        ..quadraticBezierTo(w * .92, top - 2, w, top + 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = dark ? const Color(0x33FFFFFF) : const Color(0x33553A20),
    );
    final grass = Paint()
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..color = dark ? const Color(0xFF4F7A4A).withValues(alpha: .7) : const Color(0xFF6E9A58).withValues(alpha: .8);
    for (var i = 0; i < (w / 9).floor(); i++) {
      final h = (sin((i + seed) * 3.7) * 9999).abs() % 1;
      if (h < .45) continue;
      final x = i * 9.0 + h * 6, y = top + 2 + sin(x / w * pi * 2) * 1.5;
      canvas.drawLine(Offset(x, y), Offset(x - 1.5, y - 3 - h * 4), grass);
      canvas.drawLine(Offset(x + 1.5, y), Offset(x + 2.8, y - 2 - h * 3), grass);
    }
    final pebble = Paint()..color = dark ? const Color(0x22FFFFFF) : const Color(0x26553A20);
    for (var i = 0; i < (w / 40).floor(); i++) {
      final h = (sin((i + seed) * 9.1) * 7777).abs() % 1;
      canvas.drawOval(Rect.fromCenter(center: Offset(i * 40 + h * 30, top + 9 + h * 5), width: 3 + h * 2, height: 2), pebble);
    }
  }

  @override
  bool shouldRepaint(_Ground old) => old.dark != dark || old.seed != seed;
}

const _reach = [.5, .56, .64, .72, .82, 1.0, 1.0, 1.0];

class GardenScene extends StatelessWidget {
  const GardenScene(this.entries, {super.key, required this.now});

  final List<GardenEntry> entries;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GlassSurface(
      radius: BorderRadius.circular(Radii.panel),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.panel),
        child: CustomPaint(
          painter: _Sky(dayLight(now.hour), c.isDark),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.sm, Space.xxl, Space.sm, Space.lg),
            child: LayoutBuilder(
              builder: (context, box) {
                final columns = (box.maxWidth / 112).floor().clamp(2, 5);
                final cell = box.maxWidth / columns, plant = min(cell - 10, 116.0);
                final rows = [
                  for (var i = 0; i < entries.length; i += columns)
                    entries.sublist(i, min(entries.length, i + columns)),
                ];
                return Column(
                  spacing: Space.xs,
                  children: [
                    for (final (r, row) in rows.indexed)
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: -Space.sm,
                            right: -Space.sm,
                            top: plant * _rowReach(row) - 6,
                            height: 34,
                            child: CustomPaint(painter: _Ground(c.isDark, r)),
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final e in row)
                                SizedBox(
                                  width: cell,
                                  child: GardenPlant(e, size: plant, now: now, reach: _rowReach(row)),
                                ),
                            ],
                          ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

double _rowReach(List<GardenEntry> row) => row.map((e) => _reach[e.plant.stage.clamp(0, 7)]).reduce(max);

class GardenPlant extends StatelessWidget {
  const GardenPlant(this.entry, {super.key, required this.size, required this.now, this.reach = 1});

  final GardenEntry entry;
  final double size, reach;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, plant = entry.plant;
    final tone = switch (plant.health) {
      _ when plant.recovering || entry.completed => c.positive,
      >= 3 => c.text2,
      2 || 1 => c.warning,
      _ => c.negative,
    };
    final condition = entry.condition;
    return Semantics(
      button: true,
      label: '${entry.semantics} ${condition[0].toUpperCase()}${condition.substring(1)}.',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.card),
        onTap: () => openGardenEntry(context, entry),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      heightFactor: reach,
                      child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.square(size),
                      painter: PlantPainter(
                        PlantLook(
                          species: plant.species,
                          stage: plant.stage.toDouble(),
                          health: plant.health.toDouble(),
                          recovering: plant.recovering,
                          dark: c.isDark,
                          hour: now.hour,
                          month: now.month,
                          weather: false,
                        ),
                      ),
                    ),
                  ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                  child: Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.text.labelMedium?.copyWith(color: c.text, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  condition[0].toUpperCase() + condition.substring(1),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(color: tone),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HarvestShelf extends StatelessWidget {
  const HarvestShelf(this.harvest, {super.key, required this.now});

  final List<GardenEntry> harvest;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, n = harvest.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            n == 0 ? 'Harvest' : 'Harvest \u00b7 $n goal${n == 1 ? '' : 's'} reached',
            style: context.text.titleMedium,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          n == 0
              ? 'Goals you reach rest here as fruit, with their story.'
              : 'Each one is a goal you saw through. Tap one to remember it.',
          style: context.text.bodySmall?.copyWith(color: c.text2),
        ),
        const SizedBox(height: Space.md),
        LayoutBuilder(
          builder: (context, box) {
            final columns = max(1, (box.maxWidth / MediaQuery.textScalerOf(context).scale(84).clamp(84, 150)).floor());
            final cell = box.maxWidth / columns;
            final shown = n == 0 ? <GardenEntry?>[null] : harvest;
            final rows = [
              for (var i = 0; i < shown.length; i += columns) shown.sublist(i, min(shown.length, i + columns)),
            ];
            return Column(
              spacing: Space.md,
              children: [
                for (final row in rows)
                  Stack(
                    children: [
                      Positioned(left: 0, right: 0, top: 50, height: 16, child: CustomPaint(painter: _Shelf(c.isDark))),
                      Row(
                        children: [
                          for (final e in row)
                            SizedBox(
                              width: cell,
                              child: e == null ? const _EmptyBasket() : _Fruit(e, now: now),
                            ),
                        ],
                      ),
                    ],
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Shelf extends CustomPainter {
  const _Shelf(this.dark);

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(0, 2, size.width, 9), const Radius.circular(4));
    canvas.drawRRect(
      r.shift(const Offset(0, 3)),
      Paint()
        ..color = const Color(0x22000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark ? const [Color(0xFF6B5340), Color(0xFF4A3828)] : const [Color(0xFFC9A27A), Color(0xFF9C7550)],
        ).createShader(r.outerRect),
    );
    final grain = Paint()
      ..strokeWidth = .6
      ..color = const Color(0x33553A20);
    for (var x = 12.0; x + 20 < size.width; x += 37) {
      canvas.drawLine(Offset(x, 5), Offset(x + 18, 6.5), grain);
    }
    canvas.drawLine(
      Offset(2, 2.6),
      Offset(size.width - 2, 2.6),
      Paint()
        ..strokeWidth = 1
        ..color = dark ? const Color(0x26FFFFFF) : const Color(0x55FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_Shelf old) => old.dark != dark;
}

class _FruitPainter extends CustomPainter {
  const _FruitPainter(this.species, this.dark);

  final Species species;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 48;
    canvas.save();
    canvas.scale(s);
    final ground = Rect.fromCenter(center: const Offset(24, 45), width: 30, height: 4);
    canvas.drawOval(
      ground,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.black.withValues(alpha: dark ? .45 : .22), Colors.black.withValues(alpha: 0)],
        ).createShader(ground),
    );
    void leaf(Offset at, double angle) {
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(angle);
      final p = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(6, -5, 13, 0)
        ..quadraticBezierTo(6, 4, 0, 0)
        ..close();
      canvas.drawPath(p, Paint()..color = const Color(0xFF4E8F4A));
      canvas.drawLine(Offset.zero, const Offset(11, 0), Paint()..color = const Color(0x553A6B35)..strokeWidth = .6);
      canvas.restore();
    }

    Paint shaded(Rect r, Color base) => Paint()
      ..shader = RadialGradient(
        center: const Alignment(-.35, -.45),
        radius: .95,
        colors: [Color.lerp(base, Colors.white, .32)!, base, Color.lerp(base, Colors.black, .28)!],
        stops: const [0, .55, 1],
      ).createShader(r);

    switch (species) {
      case Species.mango:
        final r = Rect.fromCenter(center: const Offset(24, 29), width: 28, height: 31);
        final body = Path()
          ..moveTo(24, 13)
          ..cubicTo(36, 13, 39, 27, 36, 36)
          ..cubicTo(33, 45, 17, 46, 12.5, 37)
          ..cubicTo(9, 29, 12, 13, 24, 13)
          ..close();
        canvas.drawPath(body, shaded(r, dark ? const Color(0xFFF0753F) : const Color(0xFFE8692F)));
        canvas.drawPath(
          body,
          Paint()
            ..shader = LinearGradient(
              colors: [const Color(0xFFF2C14E).withValues(alpha: .55), const Color(0x00F2C14E)],
            ).createShader(r),
        );
        canvas.drawLine(const Offset(24, 14), const Offset(25, 8), Paint()..color = const Color(0xFF5B4030)..strokeWidth = 1.6);
        leaf(const Offset(25, 9), -.35);
      case Species.cactus:
        final r = Rect.fromCenter(center: const Offset(24, 30), width: 24, height: 28);
        canvas.drawOval(r, shaded(r, const Color(0xFFD9467A)));
        final dot = Paint()..color = const Color(0x88FFE3EE);
        for (final p in const [Offset(19, 24), Offset(27, 22), Offset(23, 31), Offset(30, 33), Offset(18, 36)]) {
          canvas.drawCircle(p, .9, dot);
        }
        final crown = Paint()..color = const Color(0xFF9DBB63);
        for (var i = -2; i <= 2; i++) {
          canvas.drawLine(const Offset(24, 17), Offset(24 + i * 3.0, 11 + i.abs() * 1.5), crown..strokeWidth = 2);
        }
      case Species.sunflower:
        const center = Offset(24, 28);
        final petal = Paint()..color = const Color(0xFFF2B630);
        for (var i = 0; i < 16; i++) {
          final a = i / 16 * 2 * pi;
          canvas.save();
          canvas.translate(center.dx, center.dy);
          canvas.rotate(a);
          canvas.drawOval(Rect.fromCenter(center: const Offset(0, -12.5), width: 5, height: 10), petal);
          canvas.restore();
        }
        final disc = Rect.fromCircle(center: center, radius: 9);
        canvas.drawOval(disc, shaded(disc, const Color(0xFF6A4528)));
        final seed = Paint()..color = const Color(0x66F6D9A0);
        for (var i = 0; i < 30; i++) {
          final a = i * 2.39996, d = sqrt(i / 30) * 7.5;
          canvas.drawCircle(center + Offset(cos(a), sin(a)) * d, .55, seed);
        }
      case Species.oak:
        final nut = Rect.fromCenter(center: const Offset(24, 32), width: 20, height: 24);
        canvas.drawOval(nut, shaded(nut, const Color(0xFFB07A3E)));
        final cap = Path()
          ..moveTo(12.5, 27)
          ..cubicTo(12, 17, 36, 17, 35.5, 27)
          ..quadraticBezierTo(24, 24, 12.5, 27)
          ..close();
        canvas.drawPath(cap, shaded(const Rect.fromLTWH(12, 17, 24, 10), const Color(0xFF6E5035)));
        final hatch = Paint()
          ..strokeWidth = .55
          ..color = const Color(0x55000000);
        for (var x = 15.0; x < 34; x += 3) {
          canvas.drawLine(Offset(x, 25), Offset(x + 1.5, 21), hatch);
        }
        canvas.drawLine(const Offset(24, 18.5), const Offset(25, 14), Paint()..color = const Color(0xFF5B4030)..strokeWidth = 1.6);
        leaf(const Offset(25.5, 15), -.6);
      case Species.bonsai:
        final petal = Paint()..color = dark ? const Color(0xFFF6CAD6) : const Color(0xFFF2B4C6);
        const center = Offset(24, 28);
        for (var i = 0; i < 5; i++) {
          final a = i / 5 * 2 * pi - pi / 2;
          canvas.drawCircle(center + Offset(cos(a), sin(a)) * 8, 7, petal);
        }
        canvas.drawCircle(center, 4.2, Paint()..color = const Color(0xFFF3C75A));
        final stamen = Paint()..color = const Color(0xFFB8762E);
        for (var i = 0; i < 6; i++) {
          final a = i / 6 * 2 * pi;
          canvas.drawCircle(center + Offset(cos(a), sin(a)) * 2.6, .7, stamen);
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FruitPainter old) => old.species != species || old.dark != dark;
}

class _EmptyBasket extends StatelessWidget {
  const _EmptyBasket();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Opacity(
      opacity: .5,
      child: Column(
        children: [
          SizedBox(
            width: 52,
            height: 52,
            child: Icon(Icons.spa_outlined, size: 26, color: context.colors.text3),
          ),
          const SizedBox(height: 20),
        ],
      ),
    ),
  );
}

class _Fruit extends StatelessWidget {
  const _Fruit(this.entry, {required this.now});

  final GardenEntry entry;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: 'Harvested goal ${entry.title}. Open its story.',
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.card),
        onTap: () => showHarvestStory(context, entry, now: now),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 52,
                  child: CustomPaint(painter: _FruitPainter(entry.plant.species, c.isDark)),
                ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.text.labelMedium?.copyWith(color: c.text),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _date(DateTime? d) => d == null ? '' : DateFormat('d MMM yyyy').format(d);

Future<void> showHarvestStory(BuildContext context, GardenEntry entry, {required DateTime now}) {
  final goal = entry.doc, rings = goalRings(goal, now);
  final start = goalStart(goal), done = completedOn(goal), days = goalCheckInDays(goal).length;
  final grown = start == null || done == null ? null : max(1, daysBetween(start, done));
  final opened = parseDay(goal['letter_opened_at']), letter = '${goal['letter'] ?? ''}'.trim();
  final why = '${goal['why'] ?? ''}'.trim(), page = context;
  return showGlassSheet<void>(
    context,
    builder: (context) {
      final c = context.colors;
      Widget fact(String label, String value) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: context.text.bodySmall?.copyWith(color: c.text2)),
            const SizedBox(height: 2),
            Text(value, style: context.text.titleMedium),
          ],
        ),
      );
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 44,
                  child: ExcludeSemantics(child: CustomPaint(painter: _FruitPainter(entry.plant.species, c.isDark))),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('HARVEST', style: context.text.labelSmall?.copyWith(color: c.accentText)),
                      Semantics(header: true, child: Text(entry.title, style: context.text.titleLarge)),
                    ],
                  ),
                ),
              ],
            ),
            if (why.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              Text(
                '\u201c$why\u201d',
                style: context.text.bodyLarge?.copyWith(fontStyle: FontStyle.italic, color: c.text2),
              ),
            ],
            const SizedBox(height: Space.xl),
            Wrap(
              runSpacing: Space.md,
              children: [
                Row(
                  children: [
                    fact('Planted', _date(start)),
                    fact('Reached', _date(done)),
                  ],
                ),
                Row(
                  children: [
                    fact('Check-ins', '$days day${days == 1 ? '' : 's'}'),
                    fact('Grown over', grown == null ? '\u2014' : countDays(grown)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: Space.xl),
            if (letter.isNotEmpty) ...[
              GlassSurface(
                padding: const EdgeInsets.all(18),
                child: opened == null
                    ? Row(
                        children: [
                          Icon(Icons.mail_outline, color: c.text2),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Text(
                              'Your letter is still sealed. Open it from the goal\u2019s page.',
                              style: context.text.bodyMedium,
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Your letter, written ${_date(letterWritten(goal))}',
                            style: context.text.bodySmall?.copyWith(color: c.text2),
                          ),
                          const SizedBox(height: Space.sm),
                          Text(letter, style: context.text.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
                        ],
                      ),
              ),
              const SizedBox(height: Space.xl),
            ],
            Center(child: GrowthRings(rings)),
            const SizedBox(height: Space.xl),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () {
                Navigator.pop(context);
                if (page.mounted) openGardenEntry(page, entry);
              },
              child: const Text('Open the goal'),
            ),
          ],
        ),
      );
    },
  );
}
