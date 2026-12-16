import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../controllers/vault.dart';
import '../../core/theme.dart';
import '../../models/merge.dart';
import '../../widgets/widgets.dart';
import 'lock_screen.dart';

String clipboardNote(VaultController vault) =>
    'The clipboard is cleared in ${vault.clearClipboardAfter.inSeconds} seconds.';

/// The website of an entry as something to open, or null. Never anything but
/// http and https: entries can come from elsewhere.
Uri? websiteOf(String text) {
  final address = text.trim();
  if (address.isEmpty || address.contains(RegExp(r'\s'))) return null;
  final uri = Uri.tryParse(address.contains('://') ? address : 'https://$address');
  final web = uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.contains('.');
  return web && uri.userInfo.isEmpty ? uri : null;
}

/// Closes its sheet when the vault locks, and counts touches as activity.
class _VaultSheet extends StatefulWidget {
  const _VaultSheet(this.vault, {required this.child});
  final VaultController vault;
  final Widget child;

  @override
  State<_VaultSheet> createState() => _VaultSheetState();
}

class _VaultSheetState extends State<_VaultSheet> {
  @override
  void initState() {
    super.initState();
    widget.vault.addListener(_check);
  }

  @override
  void dispose() {
    widget.vault.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (widget.vault.isUnlocked || !mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) Navigator.removeRoute(context, route);
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => widget.vault.touch(),
        child: widget.child,
      );
}

// ── one entry ────────────────────────────────────────────────────────────

Future<void> showEntry(BuildContext context, VaultController vault, String id) async {
  final entry = vault.entry(id);
  if (entry == null) return;
  final action = await showFormSheet<String>(
    context,
    title: '${entry['service']}',
    builder: (_) => [_VaultSheet(vault, child: _EntryDetails(vault, entry))],
  );
  if (!context.mounted || !vault.isUnlocked) return;
  if (action == 'edit') await showEntryForm(context, vault, entry: vault.entry(id));
  if (action == 'delete' && context.mounted) {
    await vault.deleteEntry(id);
    if (context.mounted) {
      notify(context, 'Password deleted', action: 'Undo', onAction: () => vault.restoreEntry(id));
    }
  }
}

class _EntryDetails extends StatefulWidget {
  const _EntryDetails(this.vault, this.entry);
  final VaultController vault;
  final Json entry;

  @override
  State<_EntryDetails> createState() => _EntryDetailsState();
}

class _EntryDetailsState extends State<_EntryDetails> {
  static const _showFor = Duration(seconds: 20);

  String? _password; // only while it is on screen
  String? _message;
  Timer? _hide;

  String get _id => '${widget.entry['id']}';

  @override
  void dispose() {
    _hide?.cancel();
    _password = null;
    super.dispose();
  }

  void _toggle() {
    _hide?.cancel();
    if (_password != null) {
      setState(() => _password = null);
      return;
    }
    try {
      final password = widget.vault.reveal(_id);
      setState(() {
        _password = password;
        _message = null;
      });
      _hide = Timer(_showFor, () => setState(() => _password = null));
    } on VaultException catch (error) {
      setState(() => _message = error.message);
    }
  }

  Future<void> _copy(Future<void> Function() copy, String message) async {
    try {
      await copy();
    } on VaultException catch (error) {
      message = error.message;
    }
    if (mounted) setState(() => _message = message);
  }

  Future<void> _openWebsite(Uri website) async {
    var opened = false;
    try {
      opened = await launchUrl(website, mode: LaunchMode.externalApplication);
    } catch (_) {
      // no browser
    }
    if (!opened && mounted) setState(() => _message = 'This website can\'t be opened on your phone.');
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry, vault = widget.vault;
    final url = '${entry['url']}', notes = '${entry['notes']}', website = websiteOf(url);
    Widget row(String label, Widget value, List<Widget> buttons) => Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: context.text.bodySmall?.copyWith(color: context.colors.muted)),
                const SizedBox(height: 2),
                value,
              ]),
            ),
            ...buttons,
          ]),
        );
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) =>
        IconButton(tooltip: tooltip, icon: Icon(icon, size: 20, color: context.colors.muted), onPressed: onPressed);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      RowGroup(children: [
        row('Username', Text('${entry['username']}', style: context.text.bodyLarge), [
          button(Icons.copy, 'Copy username', () => _copy(() => vault.copyUsername(_id), 'Username copied.')),
        ]),
        row(
          'Password',
          _password == null
              ? Text('••••••••••', semanticsLabel: 'Hidden', style: context.text.bodyLarge)
              : Text(_password!, style: context.text.bodyLarge?.copyWith(fontFamily: 'monospace')),
          [
            button(_password == null ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                _password == null ? 'Show password' : 'Hide password', _toggle),
            button(Icons.copy, 'Copy password',
                () => _copy(() => vault.copyPassword(_id), 'Password copied. ${clipboardNote(vault)}')),
          ],
        ),
        if (url.isNotEmpty)
          row('Website', Text(url, style: context.text.bodyLarge), [
            if (website != null) button(Icons.open_in_new, 'Open website', () => _openWebsite(website)),
          ]),
        if (notes.isNotEmpty) row('Notes', SelectableText(notes, style: context.text.bodyLarge), const []),
      ]),
      const SizedBox(height: 12),
      Semantics(
        liveRegion: true,
        child: Text(_message ?? (_password == null ? '' : 'Hides itself after ${_showFor.inSeconds} seconds.'),
            style: context.text.bodySmall?.copyWith(color: context.colors.muted)),
      ),
      const SizedBox(height: 12),
      OverflowBar(
        spacing: 10,
        overflowSpacing: 10,
        alignment: MainAxisAlignment.end,
        overflowAlignment: OverflowBarAlignment.center,
        children: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: context.colors.negative, minimumSize: const Size(0, 46)),
            icon: const Icon(Icons.delete_outline, size: 20),
            label: const Text('Delete'),
            onPressed: () => Navigator.pop(context, 'delete'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.edit_outlined, size: 20),
            label: const Text('Edit'),
            onPressed: () => Navigator.pop(context, 'edit'),
          ),
        ],
      ),
    ]);
  }
}

// ── add and edit ─────────────────────────────────────────────────────────

Future<void> showEntryForm(BuildContext context, VaultController vault, {Json? entry}) async {
  final saved = await showFormSheet<bool>(
    context,
    title: entry == null ? 'Add password' : 'Edit password',
    builder: (_) => [_VaultSheet(vault, child: _EntryForm(vault, entry))],
  );
  if (saved == true && context.mounted) notify(context, entry == null ? 'Password saved' : 'Changes saved');
}

class _EntryForm extends StatefulWidget {
  const _EntryForm(this.vault, this.entry);
  final VaultController vault;
  final Json? entry;

  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  late final _service = _field('service'), _url = _field('url');
  late final _username = _field('username'), _notes = _field('notes');
  final _password = TextEditingController();
  double _length = 18;
  bool _generated = false, _saving = false;
  String? _problem;

  TextEditingController _field(String name) => TextEditingController(text: '${widget.entry?[name] ?? ''}');

  @override
  void dispose() {
    for (final controller in [_service, _url, _username, _password, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _touch([String? _]) => widget.vault.touch();

  void _generate() => setState(() {
        _password.text = VaultController.generatePassword(length: _length.round());
        _generated = true;
      });

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final vault = widget.vault, entry = widget.entry;
    try {
      if (entry == null) {
        await vault.addEntry(
            service: _service.text,
            username: _username.text,
            password: _password.text,
            url: _url.text,
            notes: _notes.text);
      } else {
        // Only what was changed: another device may have changed the rest.
        String? changed(String name, TextEditingController c) => c.text == '${entry[name]}' ? null : c.text;
        await vault.updateEntry('${entry['id']}',
            service: changed('service', _service),
            username: changed('username', _username),
            password: _password.text.isEmpty ? null : _password.text,
            url: changed('url', _url),
            notes: changed('notes', _notes));
      }
      if (mounted) Navigator.pop(context, true);
    } on VaultLocked {
      // the sheet closes itself
    } on VaultException catch (error) {
      if (!mounted) return;
      setState(() {
        _problem = error.message;
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.entry != null;
    Widget text(TextEditingController controller, String hint, {TextInputType? type, bool capital = false}) =>
        TextField(
          controller: controller,
          autocorrect: false,
          keyboardType: type,
          textCapitalization: capital ? TextCapitalization.words : TextCapitalization.none,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(hintText: hint),
          onChanged: _touch,
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Field('Service', child: text(_service, 'GitHub, bank, email', capital: true)),
      Field('Website', child: text(_url, 'https://', type: TextInputType.url)),
      Field('Username', child: text(_username, 'Email or username', type: TextInputType.emailAddress)),
      Field(
        'Password',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PasswordField(
            controller: _password,
            hint: editing ? 'Leave empty to keep it' : 'Password',
            visible: _generated,
            action: TextInputAction.next,
            onChanged: _touch,
          ),
          const SizedBox(height: 4),
          Slider(
            min: 8,
            max: 64,
            divisions: 56,
            value: _length,
            semanticFormatterCallback: (value) => '${value.round()} characters',
            onChanged: (value) {
              _length = value;
              // Follow the slider once a password was made with it.
              _generated ? _generate() : setState(() {});
            },
          ),
          OutlinedButton(onPressed: _generate, child: Text('Generate ${_length.round()} characters')),
        ]),
      ),
      Field(
        'Notes',
        child: TextField(
          controller: _notes,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Optional. Not encrypted.'),
          onChanged: _touch,
        ),
      ),
      if (_problem != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Semantics(
            liveRegion: true,
            child: Text(_problem!, style: TextStyle(color: context.colors.negative)),
          ),
        ),
      FilledButton(onPressed: _saving ? null : _save, child: Text(editing ? 'Save changes' : 'Save')),
    ]);
  }
}
