import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../widgets/glass.dart';
import '../../services/work_mode.dart';
import 'focus_ring.dart';
import 'labels.dart';

Future<bool> endWorkMode(BuildContext context, WorkMode work) async {
  final active = work.active;
  if (active == null) return true;
  if (work.now().difference(active.start) < const Duration(minutes: 1)) {
    await work.stop();
    return true;
  }
  return await Navigator.of(
        context,
      ).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const EndEarlyPage())) ??
      false;
}

List<String> stakes(ActiveBlock active, DateTime now, int streak, List<String>? apps) {
  final done = active.worked(now), left = minutesLabel((active.worked(active.end) - done).inMinutes);
  final paused = active.phase(now).resting ? 0 : active.mode.paused.length;
  final names = [...?apps]..sort();
  return [
    done.inMinutes < 1 ? '$left of focus to go.' : '${minutesLabel(done.inMinutes)} of focus done, $left to go.',
    if (active.task case final task?) 'Working on: ${task.text}',
    if (streak >= 2) 'It would end your run of $streak finished sessions.',
    if (paused > 0)
      switch (names.length) {
        0 => '${count(paused, 'paused app')} would open again.',
        1 => '${names[0]} would open again.',
        2 || 3 => '${names.take(names.length - 1).join(', ')} and ${names.last} would open again.',
        _ => '${names.take(2).join(', ')} and ${names.length - 2} more apps would open again.',
      },
  ];
}

class EndEarlyPage extends StatefulWidget {
  const EndEarlyPage({super.key});

  static const hold = Duration(seconds: 4);

  @override
  State<EndEarlyPage> createState() => _EndEarlyPageState();
}

class _EndEarlyPageState extends State<EndEarlyPage> with TickerProviderStateMixin {
  late final _hold =
      AnimationController(vsync: this, duration: EndEarlyPage.hold, animationBehavior: AnimationBehavior.preserve)
        ..addListener(_held)
        ..addStatusListener((status) => status == AnimationStatus.completed ? _end() : null);
  late final _cheer = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final _scale = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.06).chain(CurveTween(curve: Curves.easeOut)), weight: 2),
    TweenSequenceItem(tween: Tween(begin: 1.06, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)), weight: 3),
  ]).animate(_cheer);

  Timer? _leave;
  int _ticks = 0;
  bool _leaving = false, _cheered = false;

  @override
  void initState() {
    super.initState();
    final work = context.read<WorkMode>();
    if (work.isAndroid && work.apps == null && (work.active?.mode.paused.isNotEmpty ?? false)) {
      work.listApps().ignore();
    }
  }

  @override
  void dispose() {
    _leave?.cancel();
    _hold.dispose();
    _cheer.dispose();
    super.dispose();
  }

  void _held() {
    final ticks = (_hold.value * 8).floor();
    if (_hold.status == AnimationStatus.forward && ticks > _ticks) HapticFeedback.selectionClick();
    _ticks = ticks;
  }

  void _press() {
    if (!_leaving) _hold.forward();
  }

  void _letGo() {
    if (!_leaving) _hold.animateBack(0, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
  }

  Future<void> _end() async {
    if (_leaving) return;
    _leaving = true;
    HapticFeedback.mediumImpact();
    final navigator = Navigator.of(context);
    await context.read<WorkMode>().stop();
    if (mounted) navigator.pop(true);
  }

  void _keepGoing() {
    if (_leaving) return;
    setState(() => _leaving = _cheered = true);
    if (!MediaQuery.disableAnimationsOf(context)) _cheer.forward();
    _leave = Timer(const Duration(milliseconds: 900), () => Navigator.of(context).pop(false));
  }

  Future<void> _confirm() async {
    final sure = await showGlassDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End early?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep going')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('End now')),
        ],
      ),
    );
    if (sure == true && mounted) await _end();
  }

  @override
  Widget build(BuildContext context) {
    final work = context.watch<WorkMode>(), active = work.active, now = work.now();
    if (active == null) {
      if (!_leaving) {
        _leaving = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? Navigator.of(context).pop(true) : null);
      }
      return const Scaffold();
    }
    final still = MediaQuery.disableAnimationsOf(context), muted = context.colors.muted;
    final names = [for (final id in active.mode.paused) ?work.app(id)?.name];
    final lines = stakes(active, now, work.streak, names.length == active.mode.paused.length ? names : null);
    return Scaffold(
      appBar: const GlassAppBar(large: false, leading: CloseButton()),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _cheered ? 'Good. On you go.' : 'End ${active.mode.name} now?',
                      style: context.text.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Center(
                    child: ScaleTransition(
                      scale: _scale,
                      child: AnimatedBuilder(
                        animation: _hold,
                        builder: (context, child) =>
                            FocusRing(share: active.share(now) * (still ? 1 : 1 - _hold.value), child: child),
                        child: SizedBox(
                          width: 160,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              children: [
                                Text(
                                  leftLabel(active.end.difference(now)),
                                  style: context.text.displaySmall?.copyWith(fontSize: 32, letterSpacing: -.8),
                                ),
                                Text('left', style: context.text.labelMedium?.copyWith(color: muted)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  for (final line in lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        line,
                        style: context.text.bodyMedium?.copyWith(color: muted),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  const SizedBox(height: 26),
                  FilledButton(onPressed: _keepGoing, child: const Text('Keep going')),
                  const SizedBox(height: 10),
                  _HoldButton(hold: _hold, onPress: _press, onLetGo: _letGo, onActivate: _confirm),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HoldButton extends StatelessWidget {
  const _HoldButton({required this.hold, required this.onPress, required this.onLetGo, required this.onActivate});
  final Animation<double> hold;
  final VoidCallback onPress, onLetGo, onActivate;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'End early',
    excludeSemantics: true,
    onTap: onActivate,
    child: FocusableActionDetector(
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => onActivate())},
      child: Builder(
        builder: (context) => Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => onPress(),
          onPointerUp: (_) => onLetGo(),
          onPointerCancel: (_) => onLetGo(),
          child: AnimatedBuilder(
            animation: hold,
            builder: (context, _) {
              final c = context.colors, holding = hold.status == AnimationStatus.forward;
              final focused = Focus.of(context).hasPrimaryFocus;
              const radius = BorderRadius.all(Radius.circular(Radii.control));
              return Container(
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(
                  color: c.glass2,
                  border: Border.all(color: focused ? c.accent : c.strokeStrong, width: focused ? 2 : 1),
                  borderRadius: radius,
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: hold.value,
                          child: ColoredBox(color: c.negativeSoft),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          holding
                              ? 'Keep holding, ${(EndEarlyPage.hold.inSeconds * (1 - hold.value)).ceil()}'
                              : 'Hold to end',
                          style: context.text.labelLarge?.copyWith(color: holding ? c.negative : c.text2),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}
