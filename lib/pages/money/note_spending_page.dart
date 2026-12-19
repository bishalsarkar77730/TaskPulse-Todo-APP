import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/notifications.dart';
import '../../services/spending.dart';
import '../../services/work_mode.dart';
import '../../widgets/widgets.dart';
import '../work_mode/app_picker_page.dart';
import '../work_mode/labels.dart' show count;
import '../work_mode/permission_rows.dart';

class NoteSpendingRow extends StatelessWidget {
  const NoteSpendingRow({super.key, this.icon});
  final IconData? icon;

  static bool isShown(BuildContext context) {
    final spending = context.watch<NoteSpending?>(), work = context.watch<WorkMode?>();
    return spending != null && spending.available && work != null && work.supported;
  }

  @override
  Widget build(BuildContext context) {
    final spending = context.watch<NoteSpending>(), attention = spending.needsAttention(context.watch<WorkMode>());
    return ListTile(
      leading: icon == null ? null : Icon(icon),
      title: const Text('Note every payment'),
      subtitle: Text(
        attention
            ? 'Needs your attention'
            : spending.on
            ? 'On for ${count(spending.apps.length, 'app', 'apps')}'
            : 'After a UPI payment, write down what it was for.',
        style: TextStyle(color: attention ? context.colors.warning : context.colors.muted),
      ),
      trailing: Icon(Icons.chevron_right, color: context.colors.faint),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NoteSpendingPage())),
    );
  }
}

class NoteSpendingPage extends StatefulWidget {
  const NoteSpendingPage({super.key});

  @override
  State<NoteSpendingPage> createState() => _NoteSpendingPageState();
}

class _NoteSpendingPageState extends State<NoteSpendingPage> {
  @override
  void initState() {
    super.initState();
    final work = context.read<WorkMode>();
    if (work.apps == null) work.listApps().ignore();
  }

  Future<void> _switch(bool on) async {
    final spending = context.read<NoteSpending>(), work = context.read<WorkMode>();
    final notifications = context.read<NotificationService>();
    if (!on) return spending.turnOff();
    List<PhoneApp> installed;
    try {
      installed = work.apps ?? await work.listApps();
    } catch (_) {
      installed = const [];
    }
    await spending.turnOn([for (final app in installed) app.id]);
    await notifications.askOnce();
  }

  @override
  Widget build(BuildContext context) {
    final spending = context.watch<NoteSpending>(), work = context.watch<WorkMode>();
    final muted = TextStyle(color: context.colors.muted);
    final names = [for (final id in spending.apps) ?work.app(id)?.name]..sort();
    return Scaffold(
      body: PageBody(
        bar: GlassAppBar(title: const Text('Note every payment')),
        children: [
          RowGroup(
            children: [
              SwitchListTile(
                title: const Text('Ask after every UPI payment'),
                subtitle: Text('A short form comes up once you have paid.', style: muted),
                value: spending.on,
                onChanged: _switch,
              ),
              if (spending.on) ...[
                ListTile(
                  title: const Text('Payment apps'),
                  subtitle: Text(
                    spending.apps.isEmpty
                        ? 'None chosen yet'
                        : names.isEmpty
                        ? count(spending.apps.length, 'app', 'apps')
                        : names.join(', '),
                    style: TextStyle(color: spending.apps.isEmpty ? context.colors.warning : context.colors.muted),
                  ),
                  trailing: Icon(Icons.chevron_right, color: context.colors.faint),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AppPickerPage(
                        title: 'Payment apps',
                        selected: spending.apps,
                        onChanged: spending.setApps,
                        pausing: true,
                      ),
                    ),
                  ),
                ),
                if (!work.hasUsageAccess)
                  PermissionRow(
                    title: 'Allow usage access',
                    reason:
                        'Shows TaskPulse which app and page is open, and nothing on it. So it knows that you entered a UPI PIN.',
                    onTap: () => work.openSettings(PhoneScreen.usage),
                  ),
                if (!work.hasOverlay)
                  PermissionRow(
                    title: 'Allow display over other apps',
                    reason: 'Lets the form come up after a payment.',
                    onTap: () => work.openSettings(PhoneScreen.overlay),
                  ),
                if (!work.hasAccess)
                  PermissionRow(
                    title: 'Allow notification access',
                    reason:
                        'Payments are recognised by what your payment apps, bank and text messages say. That is read on this '
                        'phone only, and just the amount, name and time are kept.',
                    onTap: work.openAccessSettings,
                  ),
              ],
            ],
          ),
          if (spending.on && !(work.hasUsageAccess && work.hasOverlay && work.hasAccess)) RestrictedNote(work),
          const SizedBox(height: 16),
          for (final text in const [
            'The form opens only when money really went out. Checking your balance never opens it.',
            'A payment stays open until you have written it down. You can leave the form, and it comes back when you '
                'unlock the phone or open a payment app.',
            'It can be an expense, or one of your bills, EMIs and savings, which is then marked as paid.',
            'If you entered your UPI PIN and no message about a payment came, a quiet notification asks whether you paid. '
                'Ignore it if you only checked something.',
          ])
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(text, style: muted),
            ),
        ],
      ),
    );
  }
}
