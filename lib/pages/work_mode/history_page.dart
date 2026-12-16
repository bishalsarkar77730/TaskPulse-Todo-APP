import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import 'labels.dart';

class FocusTotals extends StatelessWidget {
  const FocusTotals({super.key});

  @override
  Widget build(BuildContext context) {
    final work = context.watch<WorkMode>(), today = dateOnly(work.now());
    return TileGrid(
      minWidth: 130,
      children: [
        StatTile(label: 'Focused today', value: minutesLabel(work.focusedSince(today))),
        StatTile(label: 'This week', value: minutesLabel(work.focusedSince(addDays(today, 1 - today.weekday)))),
        StatTile(label: 'Finished in a row', value: '${work.streak}'),
      ],
    );
  }
}

class WorkHistoryPage extends StatelessWidget {
  const WorkHistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final history = context.watch<WorkMode>().history, muted = TextStyle(color: context.colors.muted);
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: PageBody(
        children: [
          const FocusTotals(),
          const SectionTitle('Last 30 sessions'),
          if (history.isEmpty) Text('Sessions appear here when they are over.', style: muted),
          if (history.isNotEmpty)
            RowGroup(
              children: [
                for (final r in history)
                  ListTile(
                    leading: r.early == false
                        ? Icon(Icons.check_circle_outline, color: context.colors.accent)
                        : Icon(Icons.timelapse, color: context.colors.faint),
                    title: Text(r.mode),
                    subtitle: Text(
                      '${dayAndTime(r.start)} to ${clock(r.end)}'
                      '${switch (r.early) {
                        true => '\nEnded early',
                        false => '\nFinished',
                        null => '',
                      }}'
                      '${r.held == 0 ? '' : '\n${count(r.held, 'notification held', 'notifications held')}'}',
                      style: muted,
                    ),
                    trailing: Text(minutesLabel(r.minutes), style: context.text.titleSmall),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          Text('Only times and numbers are kept, on this phone.', style: muted),
        ],
      ),
    );
  }
}
