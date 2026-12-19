import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import '../settings/rows.dart';
import 'end_early_page.dart';
import 'labels.dart';
import 'summary.dart';
import 'work_mode_page.dart';

class WorkModeButton extends StatelessWidget {
  const WorkModeButton({super.key});

  static void _openPage(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WorkModePage()));

  static Future<void> _tap(BuildContext context, WorkMode work) async {
    if (work.needsAttention) return _openPage(context);
    if (!work.isOn) return _start(context, work);
    final scheduled = work.active!.scheduled, name = work.active!.mode.name;
    if (!await endWorkMode(context, work)) return;
    if (!context.mounted || work.summary != null) return;
    notify(context, scheduled ? '$name is off until its next scheduled time' : '$name is off');
  }

  static Future<void> _start(BuildContext context, WorkMode work, [FocusMode? mode]) async {
    if (work.isOn && !await endWorkMode(context, work)) return;
    final result = await work.start(mode: mode);
    if (!context.mounted) return;
    if (result == StartResult.on) {
      final until = '${work.active?.mode.name} is on until ${clock(work.endsAt ?? work.now())}';
      notify(
        context,
        work.isAndroid ? until : '$until. This iPhone\'s apps are not silenced: use Focus for that.',
        action: 'Settings',
        onAction: () => _openPage(context),
      );
      return;
    }
    if (result == StartResult.timePassed) {
      notify(context, '${minuteClock((mode ?? work.mode).until!)} has passed. Choose when it should end.');
    }
    _openPage(context);
  }

  static Future<void> _pick(BuildContext context, WorkMode work) async {
    final picked = await showFormSheet<({FocusMode? mode})>(
      context,
      title: 'Turn on',
      builder: (context) => [
        SettingsGroup(
          inset: 16,
          children: [
            for (final m in work.modes)
              ListTile(
                title: Text(m.name),
                subtitle: Text(sentence(lengthLabel(m))),
                trailing: m.id == work.mode.id ? Icon(Icons.check_rounded, color: context.colors.accentText) : null,
                onTap: () => Navigator.pop(context, (mode: m)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: () => Navigator.pop(context, (mode: null)), child: const Text('Work mode settings')),
      ],
    );
    if (picked == null || !context.mounted) return;
    picked.mode == null ? _openPage(context) : await _start(context, work, picked.mode);
  }

  @override
  Widget build(BuildContext context) {
    final work = context.watch<WorkMode>(), c = context.colors;
    final active = work.active, phase = work.phase, attention = work.needsAttention;
    final resting = phase?.resting ?? false;
    final left = phase == null ? '' : leftLabel((resting ? phase.until : active!.end).difference(work.now()));
    final String label, tooltip;
    if (active == null) {
      tooltip = 'Work mode';
      label = 'Work mode is off. Turn on ${work.mode.name}';
    } else {
      tooltip = '${active.mode.name} until ${clock(active.end)}';
      label = attention
          ? 'Work mode is on but can\'t silence apps. Open settings'
          : '${active.mode.name} is on, ${resting ? 'break, ' : ''}$left left. Turn off';
    }
    final color = attention ? c.warning : c.accent;
    return SummaryHost(
      child: Center(
        widthFactor: 1,
        child: Semantics(
          button: true,
          toggled: active != null,
          label: label,
          excludeSemantics: true,
          onTap: () => _tap(context, work),
          onLongPress: () => _pick(context, work),
          onLongPressHint: 'choose a mode',
          child: Tooltip(
            message: tooltip,
            triggerMode: TooltipTriggerMode.manual,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => _tap(context, work),
              onLongPress: () => _pick(context, work),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: active == null
                    ? Icon(Icons.work_outline, color: c.muted)
                    : Center(
                        widthFactor: 1,
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: resting || attention ? c.fill : c.accentSoft,
                            border: Border.all(color: color),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              Icon(
                                attention
                                    ? Icons.warning_amber
                                    : resting
                                    ? Icons.coffee_outlined
                                    : Icons.work,
                                size: 17,
                                color: color,
                              ),
                              Text(
                                left,
                                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
