import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/safety.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';
import '../settings/data_actions.dart';
import '../settings/database_sheet.dart';

class SafetyNote extends StatefulWidget {
  const SafetyNote({super.key});

  @override
  State<SafetyNote> createState() => _SafetyNoteState();
}

class _SafetyNoteState extends State<SafetyNote> {
  bool _enough = false;

  void _dismiss(BuildContext context, SafetyController safety) {
    safety.dismiss();
    notify(context, 'You can still do both in Settings');
  }

  Future<void> _open(BuildContext page, SafetyController safety) => showGlassSheet<void>(
    page,
    builder: (sheet) {
      final c = sheet.colors;
      void then(void Function() action) {
        Navigator.pop(sheet);
        action();
      }

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.page, 4, Space.page, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: SoftIcon(
                Icons.smartphone_outlined,
                size: 44,
                iconSize: 22,
                color: c.warning,
                background: c.warningSoft,
              ),
            ),
            const SizedBox(height: Space.lg),
            Text('Keep a copy of your data', style: sheet.text.titleLarge),
            const SizedBox(height: Space.sm),
            Text(
              'Your data is only on this phone. If it is lost or breaks, everything in TaskPulse is gone. '
              'Connect a free database of your own, or export a copy.',
              style: sheet.text.bodyMedium?.copyWith(color: c.text2, height: 1.45),
            ),
            const SizedBox(height: Space.xxl),
            FilledButton(onPressed: () => then(() => connectDatabase(page)), child: const Text('Connect a database')),
            const SizedBox(height: Space.sm),
            OutlinedButton(onPressed: () => then(() => exportData(page)), child: const Text('Export data')),
            const SizedBox(height: Space.xs),
            TextButton(
              onPressed: () => then(() => _dismiss(page, safety)),
              style: TextButton.styleFrom(foregroundColor: c.text2, minimumSize: const Size(48, 48)),
              child: const Text('Don\'t remind me'),
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final safety = SafetyController(context.watch<AppDatabase>());
    if (!safety.wanted || !(_enough = _enough || safety.hasEnough)) return const SizedBox.shrink();
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Material(
        color: c.warning.withValues(alpha: c.isDark ? .07 : .06),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(cardRadius),
          side: BorderSide(color: c.warning.withValues(alpha: .28)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context, safety),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
              child: Row(
                children: [
                  Icon(Icons.smartphone_outlined, size: 20, color: c.warning),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Your data is only on this phone', style: context.text.titleSmall),
                          const SizedBox(height: 2),
                          Text(
                            'Back it up so nothing is lost',
                            style: context.text.bodySmall?.copyWith(color: c.text2),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Don\'t remind me',
                    icon: Icon(Icons.close, size: 18, color: c.text2),
                    onPressed: () => _dismiss(context, safety),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
