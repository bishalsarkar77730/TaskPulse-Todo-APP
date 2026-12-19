import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/database.dart';
import '../models/sync.dart';
import 'widgets.dart';

Future<String> refreshAll(AppDatabase db) async {
  if (!db.sync.hasDatabase) {
    db.changed();
    return 'Up to date. Your data is on this phone only.';
  }
  if (!db.sync.enabled) {
    db.changed();
    return 'Automatic sync is off. Turn it on in Settings to get changes from other devices.';
  }
  final problem = await db.sync.syncNow();
  db.changed();
  return problem ?? 'Everything is up to date';
}

class RefreshButton extends StatefulWidget {
  const RefreshButton({super.key});

  @override
  State<RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<RefreshButton> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _busy = false;

  Future<void> _refresh() async {
    setState(() => _busy = true);
    _spin.repeat();
    final message = await refreshAll(context.read<AppDatabase>());
    if (!mounted) return;
    _spin.reset();
    setState(() => _busy = false);
    notify(context, message);
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: _busy ? 'Refreshing' : 'Refresh',
    onPressed: _busy ? null : _refresh,
    icon: RotationTransition(turns: _spin, child: const Icon(Icons.refresh)),
  );
}

class PullToRefresh extends StatelessWidget {
  const PullToRefresh({super.key, required this.child, this.edgeOffset = 0});
  final Widget child;
  final double edgeOffset;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase?>();
    if (db == null) return child;
    return RefreshIndicator(
      edgeOffset: edgeOffset,
      onRefresh: () async {
        final message = await refreshAll(db);
        final failed = const [SyncState.unreachable, SyncState.failed].contains(db.sync.state);
        if (context.mounted && failed) notify(context, message);
      },
      child: child,
    );
  }
}
