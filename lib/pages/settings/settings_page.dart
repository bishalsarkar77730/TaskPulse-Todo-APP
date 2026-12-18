import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/database.dart';
import '../../models/repository.dart';
import '../../models/sync.dart';
import '../../widgets/widgets.dart';
import '../money/note_spending_page.dart';
import '../money/sms_debits.dart';
import '../shell.dart' show openPage, syncLabel;
import 'account_sheets.dart';
import 'data_actions.dart';
import 'database_sheet.dart';
import 'notifications_section.dart';
import 'rows.dart';
import 'trash_page.dart';

const appVersion = '1.0.0';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: context.select((AppDatabase db) => db.userId == null)
        ? null
        : const PageBody(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 40),
            children: [_Account(), _Sync(), _Appearance(), NotificationsSection(), _Money(), _Data(), _About()],
          ),
  );
}

class _Account extends StatefulWidget {
  const _Account();

  @override
  State<_Account> createState() => _AccountState();
}

class _AccountState extends State<_Account> {
  bool _leaving = false;

  Future<void> _signOut() async {
    final db = context.read<AppDatabase>(), navigator = Navigator.of(context);
    if (!await confirm(
      context,
      title: 'Sign out',
      message:
          'Sign out of TaskPulse on this phone? Your data stays here for when you sign back in with your email '
          'and password.',
      action: 'Sign out',
    )) {
      return;
    }
    if (mounted) setState(() => _leaving = true);
    await db.auth.signOut();
    navigator.popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AppDatabase>().auth;
    return Column(
      children: [
        const SectionTitle('Account'),
        RowGroup(
          children: [
            SettingsRow(
              Icons.person_outline,
              auth.name.isEmpty ? 'Your profile' : auth.name,
              detail: auth.email,
              trailing: Icon(Icons.edit_outlined, size: 20, color: context.colors.faint),
              onTap: () => editProfile(context),
            ),
            SettingsRow(Icons.logout, _leaving ? 'Signing out…' : 'Sign out', onTap: _leaving ? null : _signOut),
            SettingsRow(
              Icons.delete_outline,
              'Delete account',
              destructive: true,
              onTap: _leaving ? null : () => deleteAccount(context),
            ),
          ],
        ),
      ],
    );
  }
}

class _Sync extends StatefulWidget {
  const _Sync();

  @override
  State<_Sync> createState() => _SyncRowsState();
}

class _SyncRowsState extends State<_Sync> {
  bool _syncing = false;

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    final problem = await context.read<SyncService>().syncNow();
    if (!mounted) return;
    setState(() => _syncing = false);
    notify(context, problem ?? 'Everything is up to date');
  }

  Future<void> _disconnect() async {
    final db = context.read<AppDatabase>();
    if (await confirm(
      context,
      title: 'Disconnect your database',
      message: 'TaskPulse will keep your data on this phone only. Data already in your database stays there.',
      action: 'Disconnect',
      destructive: true,
    )) {
      await db.auth.disconnectDatabase();
    }
  }

  static String _detail(SyncService sync) => switch (sync.state) {
    SyncState.none => 'Your data is saved on this phone.',
    SyncState.off => 'Changes are saved on this phone only.',
    SyncState.connecting => 'Connecting to your database.',
    SyncState.synced => 'Changes are copied to your database as you make them.',
    SyncState.unreachable ||
    SyncState.failed => sync.lastError ?? 'Changes are saved on this phone and sync when your database is back.',
  };

  static String _when(DateTime time) {
    final day = friendlyDate(time);
    return '${day == 'Today' ? 'today' : day} at ${DateFormat('h:mm a').format(time)}';
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>(), c = context.colors;
    final (icon, color) = switch (sync.state) {
      SyncState.synced => (Icons.cloud_done_outlined, c.positive),
      SyncState.unreachable => (Icons.cloud_off_outlined, c.warning),
      SyncState.failed => (Icons.sync_problem_outlined, c.warning),
      SyncState.none => (Icons.smartphone, c.muted),
      _ => (Icons.cloud_outlined, c.muted),
    };
    return Column(
      children: [
        const SectionTitle('Sync'),
        RowGroup(
          children: [
            ListTile(
              leading: Icon(icon, color: color),
              title: Text(syncLabel(sync.state)),
              subtitle: Text(
                [_detail(sync), if (sync.lastSync case final time?) 'Last full sync: ${_when(time)}.'].join('\n'),
                style: TextStyle(color: c.muted),
              ),
            ),
            if (!sync.hasDatabase)
              SettingsRow(
                Icons.add_link,
                'Connect a database',
                detail:
                    'Optional. Use a free MongoDB database you own to have the same data on your computer, and to '
                    'get your account back if this phone is lost.',
                onTap: () => connectDatabase(context),
              )
            else ...[
              SettingsRow(
                Icons.sync,
                _syncing ? 'Syncing…' : 'Sync now',
                onTap: sync.enabled && !_syncing ? _syncNow : null,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.autorenew),
                title: const Text('Sync automatically'),
                subtitle: Text('Turn off to keep changes on this phone for now.', style: TextStyle(color: c.muted)),
                value: sync.enabled,
                onChanged: context.read<AppDatabase>().auth.setSyncEnabled,
              ),
              SettingsRow(Icons.link_off, 'Disconnect', onTap: _disconnect),
            ],
          ],
        ),
      ],
    );
  }
}

class _Appearance extends StatelessWidget {
  const _Appearance();
  static const _themes = {systemTheme: 'Same as the phone', 'Light': 'Light', 'Dark': 'Dark'};

  @override
  Widget build(BuildContext context) {
    final db = context.watch<AppDatabase>();
    final theme = _themes.containsKey(db.setting('theme')) ? db.setting('theme') as String : systemTheme;
    final currency = currencies.containsKey(db.setting('currency'))
        ? db.setting('currency') as String
        : defaultCurrency;
    String label(String code) => '${currencies[code]!.$2} (${currencies[code]!.$1.trim()})';
    return Column(
      children: [
        const SectionTitle('Appearance'),
        RowGroup(
          children: [
            SettingsRow(
              Icons.contrast,
              'Theme',
              detail: _themes[theme],
              onTap: () async {
                final chosen = await choose<String?>(
                  context,
                  title: 'Theme',
                  options: _themes,
                  current: theme,
                  note: db.sync.hasDatabase ? 'Light and Dark also apply on your computer.' : null,
                );
                if (chosen != null) await db.setSetting('theme', chosen.value);
              },
            ),
            SettingsRow(
              Icons.payments_outlined,
              'Currency',
              detail: label(currency),
              onTap: () async {
                final chosen = await choose(
                  context,
                  title: 'Currency',
                  options: {for (final code in currencies.keys) code: label(code)},
                  current: currency,
                  note: 'Only the symbol changes. Amounts aren\'t converted.',
                );
                if (chosen != null) await db.setSetting('currency', chosen.value);
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _Money extends StatelessWidget {
  const _Money();

  @override
  Widget build(BuildContext context) {
    final noting = NoteSpendingRow.isShown(context), sms = ReadSmsRow.isShown(context);
    if (!noting && !sms) return const SizedBox.shrink();
    return Column(
      children: [
        const SectionTitle('Money'),
        RowGroup(
          children: [
            if (noting) const NoteSpendingRow(icon: Icons.edit_note),
            if (sms) const ReadSmsRow(icon: Icons.sms_outlined),
          ],
        ),
      ],
    );
  }
}

class _Data extends StatelessWidget {
  const _Data();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SectionTitle('Data'),
      RowGroup(
        children: [
          SettingsRow(
            Icons.upload_outlined,
            'Export data',
            detail: 'One file with everything, for safekeeping or another device.',
            onTap: () => exportData(context),
          ),
          SettingsRow(
            Icons.download_outlined,
            'Import an export file',
            detail: 'Adds what you don\'t have yet. Nothing here is changed.',
            onTap: () => importData(context),
          ),
          SettingsRow(
            Icons.restore,
            'Recently deleted',
            detail: 'Put back things deleted in the last ${TrashRepository.retentionDays} days.',
            onTap: () => openPage(context, const TrashPage()),
          ),
        ],
      ),
    ],
  );
}

class _About extends StatelessWidget {
  const _About();

  void _explain(BuildContext context) => showFormSheet<void>(
    context,
    title: 'How your data is kept',
    builder: (context) => [
      for (final (title, text) in const [
        (
          'On this phone',
          'Everything is saved in an encrypted file. Its key is kept by your phone\'s secure '
              'storage.',
        ),
        (
          'In your database, if you connect one',
          'A copy goes to the MongoDB database you own. With MongoDB '
              'Atlas the connection is encrypted. Whoever can open that database can read it, apart from saved '
              'passwords.',
        ),
        (
          'Saved passwords',
          'They are encrypted with your master password, which is never stored. Without it '
              'nobody can read them, and it can\'t be reset.',
        ),
        ('Nowhere else', 'TaskPulse has no server, ads or tracking. The developer never receives your data.'),
      ]) ...[
        Text(title, style: context.text.titleSmall),
        const SizedBox(height: 2),
        Text(text, style: TextStyle(color: context.colors.muted)),
        const SizedBox(height: 14),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SectionTitle('About'),
      RowGroup(
        children: [
          SettingsRow(Icons.shield_outlined, 'How your data is kept', onTap: () => _explain(context)),
          SettingsRow(
            Icons.article_outlined,
            'Open-source licences',
            onTap: () =>
                showLicensePage(context: context, applicationName: 'TaskPulse', applicationVersion: appVersion),
          ),
          const SettingsRow(Icons.info_outline, 'Version', detail: appVersion),
        ],
      ),
    ],
  );
}
