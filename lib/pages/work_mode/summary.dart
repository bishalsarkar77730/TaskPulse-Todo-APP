/// What a session was: shown once when it is over.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/tasks.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import 'labels.dart';

/// Shows the summary as soon as its page is the one on screen.
class SummaryHost extends StatefulWidget {
  const SummaryHost({super.key, required this.child});
  final Widget child;

  @override
  State<SummaryHost> createState() => _SummaryHostState();
}

class _SummaryHostState extends State<SummaryHost> {
  bool _showing = false;

  Future<void> _show() async {
    final work = context.read<WorkMode>(), summary = work.summary;
    if (summary != null) {
      await showWorkSummary(context, summary, returnsLater: summary.early && !work.returnsEarly);
      await work.summarySeen();
    }
    _showing = false;
  }

  @override
  Widget build(BuildContext context) {
    final due = context.watch<WorkMode>().summary != null;
    if (due && !_showing && (ModalRoute.of(context)?.isCurrent ?? true)) {
      _showing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _show() : null);
    }
    return widget.child;
  }
}

/// [returnsLater]: turned off early on a phone that brings held notifications
/// back only at the time first set.
Future<void> showWorkSummary(BuildContext context, WorkRecord done, {bool returnsLater = false}) {
  final db = context.read<AppDatabase>();
  return showFormSheet<void>(context, title: '${done.mode} is over', builder: (context) {
    final muted = TextStyle(color: context.colors.muted), task = done.task;
    final apps = done.apps.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    // Read again: it may have been ticked off or deleted meanwhile.
    final open = task != null && db.userId != null &&
        TaskController(db).day(task.date).any((t) => t['id'] == task.id && t['completed'] != true);
    return [
      StatTile(
        label: 'Focused time',
        value: minutesLabel(done.minutes),
        hint: '${clock(done.start)} to ${clock(done.end)}',
      ),
      if (apps.isNotEmpty) ...[
        SectionTitle(count(done.held, 'notification held', 'notifications held')),
        RowGroup(children: [
          for (final app in apps)
            ListTile(title: Text(app.key), trailing: Text('${app.value}', style: context.text.titleSmall)),
        ]),
        const SizedBox(height: 8),
        Text(
          returnsLater
              ? 'They come back at the time they were held until. This version of Android can\'t bring them back sooner.'
              : 'They are back among your notifications.',
          style: muted,
        ),
      ],
      const SizedBox(height: 20),
      if (open) ...[
        Text('Finished “${task.text}”?', style: context.text.titleMedium),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            await TaskController(db).toggle(task.date, task.id, true);
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Yes, tick it off'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Not yet')),
      ] else
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
    ];
  });
}
