import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../controllers/plant.dart';
import '../core/theme.dart';
import '../models/merge.dart';
import 'plant_painter.dart';

export 'plant_painter.dart' show PlantLook, PlantPainter, DayLight, dayLight;

bool plantIdleMotion = !Platform.environment.containsKey('FLUTTER_TEST');

PlantLook lookOf(PlantState plant, {required bool dark, DateTime? now}) {
  final time = now ?? wallClock();
  return PlantLook(
    species: plant.species,
    stage: plant.stage.toDouble(),
    health: plant.health.toDouble(),
    recovering: plant.recovering,
    dark: dark,
    hour: time.hour,
    month: time.month,
  );
}

class SmallPlant extends StatelessWidget {
  const SmallPlant(this.plant, {super.key, this.size = 44, this.now, this.label = true});
  final PlantState plant;
  final double size;
  final DateTime? now;
  final bool label;

  @override
  Widget build(BuildContext context) {
    final paint = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: PlantPainter(lookOf(plant, dark: context.colors.isDark, now: now)),
      ),
    );
    return label ? Semantics(label: plant.label, image: true, child: paint) : ExcludeSemantics(child: paint);
  }
}

class PlantView extends StatefulWidget {
  const PlantView(this.plant, {super.key, this.size = 160, this.now});
  final PlantState plant;
  final double size;
  final DateTime? now;

  @override
  State<PlantView> createState() => _PlantViewState();
}

class _PlantViewState extends State<PlantView> with TickerProviderStateMixin {
  late final _shot = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  late final Ticker _ticker = createTicker(_tick);
  final _time = ValueNotifier<double>(0);
  late final AppLifecycleListener _life;
  ScrollPosition? _scroll;
  double _fromStage = 0, _fromHealth = 4, _clock = 0;
  bool _water = false, _burst = false, _sag = false, _fall = false, _glow = false, _visible = true;

  @override
  void initState() {
    super.initState();
    _fromStage = widget.plant.stage.toDouble();
    _fromHealth = widget.plant.health.toDouble();
    _life = AppLifecycleListener(onStateChange: (_) => _decide());
  }

  bool get _motion => !MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_decide);
      _scroll = scroll?..addListener(_decide);
    }
    if (!_shot.isAnimating && _shot.value == 0 && _motion && widget.plant.health <= 2) {
      _sag = true;
      _fall = widget.plant.health <= 1;
      _shot.forward(from: 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _decide());
  }

  @override
  void didUpdateWidget(PlantView old) {
    super.didUpdateWidget(old);
    final was = old.plant, now = widget.plant;
    if (was == now) return;
    if (!_motion) {
      _shot.value = 0;
      return;
    }
    final t = _shot.value;
    _fromStage = _stageAt(t, was);
    _fromHealth = _healthAt(t, was);
    _water = now.waterings > was.waterings;
    _burst = now.stage > was.stage;
    _glow = _water && (now.recovering || now.health > was.health);
    _sag = false;
    _fall = now.health < was.health && now.health <= 1;
    _shot.forward(from: 0);
  }

  double _grow(double t) => Curves.easeInOutCubic.transform((t / .38).clamp(0.0, 1.0));

  double _stageAt(double t, PlantState plant) =>
      _shot.isAnimating || t > 0 ? _fromStage + (plant.stage - _fromStage) * _grow(t) : plant.stage.toDouble();

  double _healthAt(double t, PlantState plant) =>
      _shot.isAnimating || t > 0 ? _fromHealth + (plant.health - _fromHealth) * _grow(t) : plant.health.toDouble();

  void _tick(Duration elapsed) => _time.value = _clock + elapsed.inMicroseconds / 1e6;

  void _decide() {
    if (!mounted) return;
    final box = context.findRenderObject();
    var visible = true;
    if (box is RenderBox && box.hasSize && _scroll != null) {
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport case final RenderBox view) {
        final rect = MatrixUtils.transformRect(box.getTransformTo(view), Offset.zero & box.size);
        visible = rect.overlaps(Offset.zero & view.size);
      }
    }
    _visible = visible;
    final resumed = SchedulerBinding.instance.lifecycleState != AppLifecycleState.paused &&
        SchedulerBinding.instance.lifecycleState != AppLifecycleState.hidden &&
        SchedulerBinding.instance.lifecycleState != AppLifecycleState.inactive;
    final run = plantIdleMotion && _visible && resumed && _motion;
    if (run && !_ticker.isActive) {
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _clock = _time.value;
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _scroll?.removeListener(_decide);
    _life.dispose();
    _ticker.dispose();
    _shot.dispose();
    _time.dispose();
    super.dispose();
  }

  PlantLook _look(BuildContext context) {
    final plant = widget.plant, t = _shot.value, idle = _ticker.isActive, time = _time.value;
    final base = lookOf(plant, dark: context.colors.isDark, now: widget.now);
    final running = _shot.isAnimating;
    double window(double a, double b) => running && t > a && t < b ? (t - a) / (b - a) : 0;
    return PlantLook(
      species: plant.species,
      stage: _stageAt(t, plant),
      health: _healthAt(t, plant),
      recovering: plant.recovering,
      dark: base.dark,
      hour: base.hour,
      month: base.month,
      sway: idle ? .035 * sin(time * 2 * pi / 4) : 0,
      time: idle ? time : 0,
      perk: _water ? window(.12, .5) : 0,
      water: _water && running ? 1 - Curves.easeOut.transform(t) : 0,
      rain: _water ? window(0, .85) : 0,
      burst: _burst ? window(.2, .55) : 0,
      fall: _fall ? window(.25, 1) : 0,
      glow: _glow ? sin(window(.1, .7) * pi) : 0,
      sag: _sag && running ? Curves.easeOutCubic.transform((t / .5).clamp(0.0, 1.0)) : 1,
      flies: idle && plant.health == 0 ? time : -1,
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.plant.label,
    image: true,
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_shot, _time]),
        builder: (context, _) => CustomPaint(size: Size.square(widget.size), painter: PlantPainter(_look(context))),
      ),
    ),
  );
}
