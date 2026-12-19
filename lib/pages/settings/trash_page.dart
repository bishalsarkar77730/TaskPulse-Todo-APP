import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/cache.dart';
import '../../controllers/finance.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/merge.dart';
import '../../models/repository.dart';
import '../../widgets/widgets.dart';

const _kinds = {
  'task': 'Task',
  'note': 'Note',
  'goal': 'Goal',
  'habit': 'Habit',
  'reminder': 'Reminder',
  'password': 'Saved password',
  'spend': 'Expense',
};

String timeAgo(DateTime when) {
  final passed = DateTime.now().difference(when);
  for (final (count, unit) in [(passed.inDays, 'day'), (passed.inHours, 'hour'), (passed.inMinutes, 'minute')]) {
    if (count > 0) return '$count $unit${count == 1 ? '' : 's'} ago';
  }
  return 'just now';
}

class TrashPage extends StatelessWidget {
  const TrashPage({super.key});

  Future<void> _restore(BuildContext context, AppDatabase db, Json item) async {
    final id = '${item['id']}';
    final restored = item['type'] == 'spend'
        ? await FinanceController(db).restoreSpend(id)
        : await db.trash.restore(id);
    if (!context.mounted) return;
    notify(context, restored ? '${_kinds[item['type']] ?? 'Item'} restored' : 'This item couldn\'t be put back');
  }

  Future<void> _delete(BuildContext context, AppDatabase db, Json item) async {
    if (await confirm(
      context,
      title: 'Delete forever',
      message: 'Delete "${item['label']}" permanently? This can\'t be undone.',
      action: 'Delete',
      destructive: true,
    )) {
      await db.trash.remove('${item['id']}');
    }
  }

  Future<void> _empty(BuildContext context, AppDatabase db) async {
    if (await confirm(
      context,
      title: 'Empty Recently deleted',
      message: 'Permanently delete everything here? This can\'t be undone.',
      action: 'Delete all',
      destructive: true,
    )) {
      await db.store.remove('trash', db.uid, [for (final item in db.trash.all()) '${item['id']}']);
      db.changed();
    }
  }

  static IconData _icon(Object? type) => switch (type) {
    'task' => Icons.check_circle_outline,
    'note' => Icons.description_outlined,
    'goal' => Icons.flag_outlined,
    'habit' => Icons.repeat,
    'reminder' => Icons.notifications_none,
    'password' => Icons.key_outlined,
    'spend' => Icons.receipt_long_outlined,
    _ => Icons.inventory_2_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>(), c = context.colors;
    final items = db.userId == null ? const <Json>[] : db.cached('trash', db.trash.all);
    final bar = GlassAppBar(
      title: const Text('Recently deleted'),
      actions: [
        if (items.isNotEmpty)
          IconButton(
            tooltip: 'Delete all',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () => _empty(context, db),
          ),
      ],
    );
    return Scaffold(
      body: items.isEmpty
          ? PageBody(
              bar: bar,
              children: const [
                EmptyState(
                  icon: Icons.delete_outline,
                  title: 'Nothing here',
                  message:
                      'Tasks, notes and other things you delete stay here for ${TrashRepository.retentionDays} days.',
                ),
              ],
            )
          : PageBody(
              bar: bar,
              padding: const EdgeInsets.fromLTRB(Space.page, 4, Space.page, 40),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                  child: Text(
                    'Items are removed for good after ${TrashRepository.retentionDays} days.',
                    style: context.text.bodyMedium?.copyWith(color: c.text2),
                  ),
                ),
                LazyRows(
                  count: items.length,
                  row: (_, i) {
                    final item = items[i];
                    final when = DateTime.tryParse('${item['deleted_at']}');
                    return ListTile(
                      key: ValueKey(item['id']),
                      contentPadding: const EdgeInsets.only(left: 16, right: 4),
                      leading: Icon(_icon(item['type'])),
                      title: Text('${item['label']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text([_kinds[item['type']] ?? 'Item', if (when != null) timeAgo(when)].join(' · ')),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Restore',
                            icon: Icon(Icons.restore, color: c.text2),
                            onPressed: () => _restore(context, db, item),
                          ),
                          IconButton(
                            tooltip: 'Delete forever',
                            icon: Icon(Icons.delete_outline, color: c.negative),
                            onPressed: () => _delete(context, db, item),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
    );
  }
}
