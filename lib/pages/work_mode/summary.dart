import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/tasks.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import '../settings/rows.dart';
import 'focus_ring.dart';
import 'labels.dart';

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
      await showWorkSummary(
        context,
        summary,
        returnsLater: summary.early == true && !work.returnsEarly,
        streak: work.streak,
      );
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

Future<void> showWorkSummary(BuildContext context, WorkRecord done, {bool returnsLater = false, int streak = 0}) {
  final db = context.read<AppDatabase>();
  return showFormSheet<void>(
    context,
    title: done.early == true ? '${done.mode} ended early' : '${done.mode} is over',
    builder: (context) {
      final muted = TextStyle(color: context.colors.muted), task = done.task;
      final apps = done.apps.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      final open =
          task != null &&
          db.userId != null &&
          TaskController(db).day(task.date).any((t) => t['id'] == task.id && t['completed'] != true);
      return [
        if (done.early == false) ...[
          const Center(child: FinishedMark()),
          const SizedBox(height: 8),
          Text(streak < 2 ? 'Finished' : '$streak finished in a row', style: muted, textAlign: TextAlign.center),
          const SizedBox(height: 16),
        ],
        StatTile(
          label: 'Focused time',
          value: minutesLabel(done.minutes),
          hint: '${clock(done.start)} to ${clock(done.end)}',
        ),
        if (apps.isNotEmpty) ...[
          SettingsGroup(
            title: count(done.held, 'notification held', 'notifications held'),
            inset: 16,
            note: returnsLater
                ? 'They come back at the time they were held until. This version of Android can\'t bring them back sooner.'
                : 'They are back among your notifications.',
            children: [
              for (final app in apps)
                ListTile(
                  title: Text(app.key),
                  trailing: Text('${app.value}', style: context.text.titleSmall?.copyWith(fontFeatures: tabular)),
                ),
            ],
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
    },
  );
}
