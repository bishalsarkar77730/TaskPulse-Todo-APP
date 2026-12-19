import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/habits.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import 'habit_actions.dart';

class RoutinesCard extends StatefulWidget {
  const RoutinesCard({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<RoutinesCard> createState() => _RoutinesCardState();
}

class _RoutinesCardState extends State<RoutinesCard> {
  final _open = <String, bool>{};

  @override
  Widget build(BuildContext context) {
    final habits = HabitsController(context.watch<AppDatabase>(), now: widget.now);
    final groups = habits.routineGroups();
    if (groups.isEmpty) return const SizedBox.shrink();
    final c = context.colors, muted = context.text.bodySmall?.copyWith(color: c.muted);
    final total = groups.fold(0, (sum, g) => sum + g.items.length), done = groups.fold(0, (sum, g) => sum + g.done);
    final current = partOfDay(widget.now());
    final focus = groups.any((g) => g.part == current)
        ? current
        : (groups.where((g) => g.done < g.items.length).firstOrNull ?? groups.first).part;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(header: true, child: Text('Routines', style: context.text.titleSmall)),
                    ),
                    Text('$done of $total done', style: muted),
                  ],
                ),
              ),
              for (final group in groups) ...[
                _header(context, group, _open[group.part] ?? group.part == focus),
                if (_open[group.part] ?? group.part == focus)
                  for (final habit in group.items) _item(context, habits, habit),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, RoutineGroup group, bool open) {
    final muted = context.text.bodySmall?.copyWith(color: context.colors.muted);
    return Semantics(
      expanded: open,
      child: InkWell(
        onTap: () => setState(() => _open[group.part] = !open),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 12, 8, 8),
          child: Row(
            children: [
              Expanded(child: Text(group.title, style: context.text.bodyLarge)),
              Text('${group.done} of ${group.items.length}', style: muted),
              Icon(open ? Icons.expand_less : Icons.expand_more, size: 18, color: context.colors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(BuildContext context, HabitsController habits, Json habit) {
    final checked = habits.stats(habit).checkedToday, name = '${habit['name'] ?? ''}';
    return InkWell(
      excludeFromSemantics: true,
      onTap: () => toggleHabit(context, habits, habit),
      child: Row(
        children: [
          Transform.translate(
            offset: const Offset(-12, 0),
            child: Checkbox(
              shape: const CircleBorder(),
              value: checked,
              semanticLabel: name,
              onChanged: (_) => toggleHabit(context, habits, habit),
            ),
          ),
          Expanded(
            child: ExcludeSemantics(
              child: Text(
                name,
                style: checked
                    ? context.text.bodyMedium?.copyWith(
                        color: context.colors.faint,
                        decoration: TextDecoration.lineThrough,
                        decorationColor: context.colors.faint,
                      )
                    : context.text.bodyMedium,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
