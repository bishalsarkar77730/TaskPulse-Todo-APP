import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../controllers/garden/story.dart';
import '../controllers/garden/voice.dart';
import '../controllers/goals.dart';
import '../controllers/plant.dart';
import '../core/theme.dart';
import '../models/merge.dart';
import 'moments.dart';
import 'plant.dart';
import 'widgets.dart';

Tone plantTone(PlantState plant) => plant.completed || plant.recovering || plant.health >= 3
    ? Tone.positive
    : plant.health == 2
    ? Tone.warning
    : Tone.negative;

class LivingHero extends StatelessWidget {
  const LivingHero({
    super.key,
    required this.plant,
    required this.voice,
    this.why = '',
    this.size = 150,
    this.facts,
  });

  final PlantState plant;
  final Voice voice;
  final String why;
  final double size;
  final Widget? facts;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, weak = !plant.completed && plant.health <= 2 && why.isNotEmpty;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Tag('${plant.stateLabel} · ${plant.stageName}', tone: plantTone(plant)),
        const SizedBox(height: Space.sm),
        Text(voice.line, style: context.text.titleMedium?.copyWith(height: 1.35)),
        if (facts case final more?) ...[const SizedBox(height: Space.md), more],
      ],
    );
    final quote = why.isEmpty
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              if (weak) Text('You started this because:', style: context.text.labelMedium?.copyWith(color: c.text2)),
              Text(
                why,
                style: context.text.bodyLarge?.copyWith(
                  fontStyle: FontStyle.italic,
                  fontSize: 17,
                  height: 1.35,
                  color: weak ? c.text : c.text2,
                ),
              ),
            ],
          );
    return LayoutBuilder(
      builder: (context, box) {
        final roomy = box.maxWidth >= 330 && MediaQuery.textScalerOf(context).scale(10) <= 13;
        final art = PlantView(plant, size: roomy ? size : size * .92);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (roomy)
              Row(
                children: [
                  art,
                  const SizedBox(width: Space.lg),
                  Expanded(child: words),
                ],
              )
            else ...[
              Center(child: art),
              const SizedBox(height: Space.md),
              words,
            ],
            if (quote != null) ...[
              const SizedBox(height: Space.lg),
              DecoratedBox(
                decoration: BoxDecoration(border: Border(left: BorderSide(color: c.accent, width: 2))),
                child: Padding(padding: const EdgeInsets.only(left: 14), child: quote),
              ),
            ],
          ],
        );
      },
    );
  }
}

class StoryTimeline extends StatelessWidget {
  const StoryTimeline(this.story, {super.key, required this.today, this.shown = 6});
  final List<Milestone> story;
  final DateTime today;
  final int shown;

  @override
  Widget build(BuildContext context) {
    if (story.isEmpty) return const SizedBox();
    final c = context.colors, items = story.reversed.take(shown).toList();
    String when(DateTime d) => DateFormat(d.year == today.year ? 'd MMM' : 'd MMM yyyy').format(d);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Story'),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final (i, m) in items.indexed)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(width: 18),
                        SizedBox(
                          width: 14,
                          child: Column(
                            children: [
                              Expanded(
                                child: Center(
                                  child: VerticalDivider(width: 2, thickness: 2, color: i == 0 ? Colors.transparent : c.stroke),
                                ),
                              ),
                              Icon(_icon(m.kind), size: 14, color: _tint(c, m.kind)),
                              Expanded(
                                child: Center(
                                  child: VerticalDivider(
                                    width: 2,
                                    thickness: 2,
                                    color: i == items.length - 1 ? Colors.transparent : c.stroke,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(0, 10, 16, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(m.text, style: context.text.bodyMedium),
                                Text(when(m.date), style: context.text.labelMedium?.copyWith(color: c.text2)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static IconData _icon(MilestoneKind kind) => switch (kind) {
    MilestoneKind.firstCheckIn => Icons.grass,
    MilestoneKind.stage => Icons.eco_outlined,
    MilestoneKind.streak => Icons.local_fire_department_outlined,
    MilestoneKind.comeback => Icons.favorite_outline,
    MilestoneKind.completed => Icons.emoji_nature_outlined,
  };

  static Color _tint(AppColors c, MilestoneKind kind) => switch (kind) {
    MilestoneKind.comeback || MilestoneKind.completed => c.accentText,
    MilestoneKind.streak => c.warning,
    _ => c.positive,
  };
}

class OnThisDayCard extends StatelessWidget {
  const OnThisDayCard(this.memory, {super.key});
  final OnThisDay memory;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Row(
            spacing: 12,
            children: [
              SoftIcon(Icons.history, color: c.accentText, background: c.accentSoft, size: 36, iconSize: 18),
              Expanded(child: Text(memory.text, style: context.text.bodyMedium)),
            ],
          ),
        ),
      ),
    );
  }
}

class SpeciesPicker extends StatelessWidget {
  const SpeciesPicker({super.key, required this.value, required this.auto, required this.onChanged});
  final Species? value;
  final Species auto;
  final ValueChanged<Species?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, current = value ?? auto;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final species in Species.values)
              Semantics(
                button: true,
                selected: species == current,
                label: speciesNames[species],
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(Radii.control),
                  onTap: () => onChanged(species == auto && value != null ? null : species),
                  child: AnimatedContainer(
                    duration: motion(context, 150),
                    width: 76,
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                    decoration: BoxDecoration(
                      color: species == current ? c.accentSoft : c.glass2,
                      borderRadius: BorderRadius.circular(Radii.control),
                      border: Border.all(color: species == current ? c.accent : c.stroke, width: species == current ? 1.5 : 1),
                    ),
                    child: Column(
                      children: [
                        SmallPlant(PlantState(species: species, stage: 6, health: 4), size: 52, label: false),
                        const SizedBox(height: 2),
                        Text(
                          speciesNames[species]!,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: context.text.labelMedium?.copyWith(color: species == current ? c.accentText : c.text2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          value == null ? '${speciesHints[current]}. Chosen for you; tap another to change.' : speciesHints[current]!,
          style: context.text.bodySmall?.copyWith(color: c.muted),
        ),
      ],
    );
  }
}

Future<void> comebackTap() async {
  await HapticFeedback.lightImpact();
  await Future<void>.delayed(const Duration(milliseconds: 110));
  await HapticFeedback.lightImpact();
}

Future<void> feelCheckIn(PlantState before, PlantState after) async {
  if (after.comeback && !before.comeback) return comebackTap();
  if (after.stage > before.stage) return HapticFeedback.mediumImpact();
  return HapticFeedback.lightImpact();
}

bool worthAMoment(PlantState before, PlantState after) =>
    !after.completed && ((after.comeback && !before.comeback) || after.stage > before.stage);

Future<void> showPlantMoment(BuildContext context, {required PlantState plant, required String title, required String line}) =>
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: context.colors.scrim,
      transitionDuration: motion(context, 220),
      pageBuilder: (_, _, _) => _Moment(plant: plant, title: title, line: line),
      transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
    );

class _Moment extends StatefulWidget {
  const _Moment({required this.plant, required this.title, required this.line});
  final PlantState plant;
  final String title, line;

  @override
  State<_Moment> createState() => _MomentState();
}

class _MomentState extends State<_Moment> with SingleTickerProviderStateMixin {
  late final _life = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) _close();
    })
    ..forward();
  var _closed = false;

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plant = widget.plant;
    final before = PlantState(
      species: plant.species,
      stage: plant.comeback ? plant.stage : (plant.stage - 1).clamp(0, 7),
      health: plant.comeback ? 1 : plant.health,
      waterings: plant.waterings - 1,
    );
    return Center(
      child: GestureDetector(
        onTap: _close,
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 340),
            margin: const EdgeInsets.all(28),
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 22),
            decoration: BoxDecoration(
              color: context.colors.glass3,
              borderRadius: BorderRadius.circular(Radii.sheet),
              border: Border.all(color: context.colors.stroke),
            ),
            child: Semantics(
              liveRegion: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _life,
                    builder: (context, _) => PlantView(_life.value < .12 ? before : plant, size: 168),
                  ),
                  const SizedBox(height: Space.md),
                  Text(widget.title, style: context.text.titleLarge, textAlign: TextAlign.center),
                  const SizedBox(height: Space.sm),
                  Text(
                    widget.line,
                    style: context.text.bodyMedium?.copyWith(color: context.colors.text2),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Space.md),
                  Text('Tap to close', style: context.text.labelSmall?.copyWith(color: context.colors.text3)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LetterCard extends StatelessWidget {
  const LetterCard(this.goals, this.goal, {super.key});
  final GoalsController goals;
  final Json goal;

  @override
  Widget build(BuildContext context) {
    if (!hasLetter(goal)) return const SizedBox();
    final c = context.colors, written = letterWritten(goal);
    final date = written == null ? '' : DateFormat('d MMM yyyy').format(written);
    final sealed = letterSealed(goal), waiting = letterWaiting(goal);
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 12,
                children: [
                  SoftIcon(
                    sealed ? Icons.mail_lock_outlined : Icons.drafts_outlined,
                    color: c.accentText,
                    background: c.accentSoft,
                    size: 36,
                    iconSize: 18,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text('Letter to your future self', style: context.text.titleSmall),
                        Text(
                          sealed
                              ? 'Sealed until you reach it'
                              : waiting
                              ? 'Your letter is ready to open'
                              : 'You wrote this on $date',
                          style: context.text.bodySmall?.copyWith(color: c.text2),
                        ),
                      ],
                    ),
                  ),
                  if (waiting) TextButton(onPressed: () => revealLetter(context, goals, goal), child: const Text('Open')),
                ],
              ),
              if (!sealed && !waiting) ...[
                const SizedBox(height: Space.md),
                Text(
                  '${goal['letter']}',
                  style: context.text.bodyLarge?.copyWith(fontStyle: FontStyle.italic, height: 1.45),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> revealLetter(BuildContext context, GoalsController goals, Json goal) async {
  if (!hasLetter(goal)) return;
  final written = letterWritten(goal);
  unawaited(goals.openLetter('${goal['id']}'));
  await showGlassDialog<void>(
    context: context,
    builder: (context) => Dialog(
      constraints: const BoxConstraints(maxWidth: 420),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.drafts_outlined, color: context.colors.accentText),
            const SizedBox(height: Space.md),
            Text('A letter from you', style: context.text.titleLarge),
            if (written != null) ...[
              const SizedBox(height: 4),
              Text(
                'You wrote this on ${DateFormat('d MMM yyyy').format(written)}',
                style: context.text.bodySmall?.copyWith(color: context.colors.text2),
              ),
            ],
            const SizedBox(height: Space.lg),
            Text(
              '${goal['letter']}'.trim(),
              style: context.text.bodyLarge?.copyWith(fontStyle: FontStyle.italic, fontSize: 17, height: 1.5),
            ),
            const SizedBox(height: Space.xl),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Keep it')),
            ),
          ],
        ),
      ),
    ),
  );
}
