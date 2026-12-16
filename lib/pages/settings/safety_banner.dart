import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/safety.dart';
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your data is only on this phone. If it is lost or breaks, everything in TaskPulse is gone. '
                'Connect a free database of your own, or export a copy.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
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
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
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
