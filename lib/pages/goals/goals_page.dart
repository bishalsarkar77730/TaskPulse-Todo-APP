import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/goals.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'goal_check_ins.dart';
import 'goal_detail_page.dart';
import 'goal_form.dart';

class GoalsPage extends StatefulWidget {
  const GoalsPage({super.key});

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  var _filter = GoalFilter.all;
  var _sort = GoalSort.newest;
  String? _category;

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), goals = GoalsController(db), s = db.cached('goals', goals.summary);
    final shown = db.cached((
      'goals',
      _filter,
      _category,
      _sort,
    ), () => goals.goals(filter: _filter, category: _category, sort: _sort));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Goals'),
        actions: [
          if (s.count > 0) ...[
            PopupMenuButton<String>(
              tooltip: 'Category',
              icon: const Icon(Icons.filter_list),
              initialValue: _category ?? '',
              onSelected: (value) => setState(() => _category = value.isEmpty ? null : value),
              itemBuilder: (_) => [
                const PopupMenuItem(value: '', child: Text('All categories')),
                for (final category in goalCategories) PopupMenuItem(value: category, child: Text(category)),
              ],
            ),
            PopupMenuButton<GoalSort>(
              tooltip: 'Sort',
              icon: const Icon(Icons.sort),
              initialValue: _sort,
              onSelected: (sort) => setState(() => _sort = sort),
              itemBuilder: (_) => const [
                PopupMenuItem(value: GoalSort.newest, child: Text('Newest first')),
                PopupMenuItem(value: GoalSort.deadline, child: Text('Deadline')),
                PopupMenuItem(value: GoalSort.progress, child: Text('Progress')),
                PopupMenuItem(value: GoalSort.title, child: Text('Title')),
              ],
            ),
          ],
        ],
      ),
      floatingActionButton: s.count == 0
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showGoalForm(context),
              icon: const Icon(Icons.add),
              label: const Text('Add goal'),
            ),
      body: PageBody(
        children: [
          if (s.count == 0)
            EmptyState(
              icon: Icons.flag_outlined,
              title: 'No goals yet',
              message: 'Write down something you want to get done, then split it into steps.',
              action: FilledButton(onPressed: () => showGoalForm(context), child: const Text('Add goal')),
            )
          else ...[
            Wrap(
              spacing: 8,
              children: [
                for (final (filter, label, count) in [
                  (GoalFilter.all, 'All', s.count),
                  (GoalFilter.active, 'Active', s.active),
                  (GoalFilter.completed, 'Completed', s.completed),
                  (GoalFilter.overdue, 'Overdue', s.overdue),
                ])
                  ChoiceChip(
                    label: Text('$label $count'),
                    selected: filter == _filter,
                    onSelected: (_) => setState(() => _filter = filter),
                  ),
                if (_category case final category?)
                  InputChip(
                    label: Text(category),
                    selected: true,
                    deleteButtonTooltipMessage: 'All categories',
                    onDeleted: () => setState(() => _category = null),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            if (shown.isEmpty)
              const EmptyState(icon: Icons.flag_outlined, title: 'No goals match', message: 'Try another filter.')
            else
              LazyRows(
                card: false,
                count: shown.length,
                keyOf: (i) => ValueKey(shown[i]['id'] ?? i),
                row: (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _GoalCard(goals, goals.deadline(shown[i]), shown[i]),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  const _GoalCard(this.goals, this.deadline, this.goal);
  final GoalsController goals;
  final DeadlineStatus deadline;
  final Json goal;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => GoalDetailPage('${goal['id']}'))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('${goal['title'] ?? ''}', style: context.text.titleMedium)),
                IconButton(
                  tooltip: 'Check in',
                  icon: Icon(Icons.check_circle_outline, color: context.colors.muted),
                  onPressed: () => checkInGoal(context, goals, goal),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (deadline.kind != DeadlineKind.none) DeadlineTag(deadline),
                Text(
                  '${goal['category'] ?? 'Other'} · ${progressText(goal)}',
                  style: context.text.bodySmall?.copyWith(color: context.colors.muted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            GoalBar(goal),
            if (nextStep(goal).text case final next when next.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 10), child: Text('Next: $next')),
          ],
        ),
      ),
    ),
  );
}
