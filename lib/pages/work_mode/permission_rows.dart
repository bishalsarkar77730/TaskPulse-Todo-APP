/// Asking for what a feature needs, where the feature is switched on.
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/work_mode.dart';

/// "Needs attention" under a switch: what to allow and why.
class PermissionRow extends StatelessWidget {
  const PermissionRow({super.key, required this.title, required this.reason, required this.onTap});
  final String title, reason;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(Icons.warning_amber, color: context.colors.warning),
        title: Text(title),
        subtitle: Text(reason, style: TextStyle(color: context.colors.muted)),
        trailing: Icon(Icons.open_in_new, size: 20, color: context.colors.muted),
        onTap: onTap,
      );
}

/// Android greys these switches out for apps installed from a file.
class RestrictedNote extends StatelessWidget {
  const RestrictedNote(this.work, {super.key});
  final WorkMode work;

  @override
  Widget build(BuildContext context) => work.version < 33
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              'If the switch says “Restricted setting”: open App info, tap the three dots at the top, then '
              '“Allow restricted settings”, and come back.',
              style: TextStyle(color: context.colors.muted),
            ),
            Transform.translate(
              offset: const Offset(-12, 0),
              child: TextButton(
                onPressed: () => work.openSettings(PhoneScreen.app),
                child: const Text('Open App info'),
              ),
            ),
          ]),
        );
}
