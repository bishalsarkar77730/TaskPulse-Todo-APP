import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import '../settings/rows.dart';
import 'labels.dart';

class FocusTotals extends StatelessWidget {
  const FocusTotals({super.key});

  @override
  Widget build(BuildContext context) {
    final work = context.watch<WorkMode>(), today = dateOnly(work.now()), c = context.colors;
    final stats = [
      ('Focused today', minutesLabel(work.focusedSince(today))),
      ('This week', minutesLabel(work.focusedSince(addDays(today, 1 - today.weekday)))),
      ('Finished in a row', '${work.streak}'),
    ];
    return Card(
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (label, value)) in stats.indexed) ...[
              if (i > 0) const VerticalDivider(width: 1, indent: 14, endIndent: 14),
              Expanded(
                child: Semantics(
                  container: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 10, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: context.text.labelMedium?.copyWith(color: c.faint)),
                        const Spacer(),
                        const SizedBox(height: 8),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            value,
                            style: context.text.headlineSmall?.copyWith(
                              color: i == 0 ? c.accentText : null,
                              letterSpacing: -.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class WorkHistoryPage extends StatelessWidget {
  const WorkHistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final history = context.watch<WorkMode>().history, c = context.colors;
    return Scaffold(
      body: PageBody(
        bar: GlassAppBar(title: const Text('History')),
        padding: const EdgeInsets.fromLTRB(Space.page, 4, Space.page, 48),
        children: [
          const FocusTotals(),
          const GroupLabel('Last 30 sessions'),
          if (history.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
                child: Row(
                  spacing: 14,
                  children: [
                    SoftIcon(Icons.history, size: 36, iconSize: 18, color: c.text2, background: c.fill),
                    Expanded(
                      child: Text(
                        'Sessions appear here when they are over.',
                        style: context.text.bodyMedium?.copyWith(color: c.text2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (history.isNotEmpty)
            SettingsGroup(
              children: [
                for (final r in history)
                  ListTile(
                    leading: r.early == false
                        ? Icon(Icons.check_circle_outline, color: c.accentText)
                        : Icon(Icons.timelapse, color: c.faint),
                    title: Text(r.mode),
                    subtitle: Text(
                      '${dayAndTime(r.start)} to ${clock(r.end)}'
                      '${switch (r.early) {
                        true => '\nEnded early',
                        false => '\nFinished',
                        null => '',
                      }}'
                      '${r.held == 0 ? '' : '\n${count(r.held, 'notification held', 'notifications held')}'}',
                    ),
                    trailing: Text(
                      minutesLabel(r.minutes),
                      style: context.text.titleSmall?.copyWith(fontFeatures: tabular),
                    ),
                  ),
              ],
            ),
          const GroupNote('Only times and numbers are kept, on this phone.'),
        ],
      ),
    );
  }
}
