import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/safety.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';
import 'data_actions.dart';
import 'database_sheet.dart';

class SafetyBanner extends StatefulWidget {
  const SafetyBanner({super.key});

  @override
  State<SafetyBanner> createState() => _SafetyBannerState();
}

class _SafetyBannerState extends State<SafetyBanner> {
  bool _enough = false;

  @override
  Widget build(BuildContext context) {
    final safety = SafetyController(context.watch<AppDatabase>());
    if (!safety.wanted || !(_enough = _enough || safety.hasEnough)) return const SizedBox.shrink();
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SoftIcon(Icons.smartphone, size: 36, iconSize: 19, color: c.warning, background: c.warningSoft),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Your data is only on this phone. If it is lost or breaks, everything in TaskPulse is gone. '
                      'Connect a free database of your own, or export a copy.',
                      style: context.text.bodyMedium?.copyWith(color: c.text2, height: 1.45),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(onPressed: () => connectDatabase(context), child: const Text('Connect a database')),
                  OutlinedButton(onPressed: () => exportData(context), child: const Text('Export data')),
                  TextButton(
                    onPressed: () {
                      safety.dismiss();
                      notify(context, 'You can still do both in Settings');
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: c.text2,
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: const Text('Don\'t remind me'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
