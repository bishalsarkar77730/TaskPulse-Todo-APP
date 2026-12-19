import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';
import '../auth/forms.dart';
import 'rows.dart';

Future<void> editProfile(BuildContext context) async {
  final saved = await showFormSheet<bool>(context, title: 'Edit profile', builder: (_) => const [_ProfileForm()]);
  if (saved == true && context.mounted) notify(context, 'Profile saved');
}

class _ProfileForm extends StatefulWidget {
  const _ProfileForm();

  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  late final _db = context.read<AppDatabase>();
  late final _name = TextEditingController(text: _db.auth.name), _email = TextEditingController(text: _db.auth.email);
  final _password = TextEditingController(), _again = TextEditingController();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    for (final field in [_name, _email, _password, _again]) {
      field.dispose();
    }
    super.dispose();
  }

  String? _validate() {
    if (_name.text.trim().isEmpty) return 'Enter your name.';
    if (emailProblem(_email.text) case final problem?) return problem;
    if (_password.text.isNotEmpty) {
      if (newPasswordProblem(_password.text) case final problem?) return problem;
    }
    return _password.text == _again.text ? null : 'The passwords don\'t match.';
  }

  Future<void> _save() async {
    if (_busy) return;
    final problem = _validate();
    if (problem != null) return setState(() => _problem = problem);
    final name = _name.text.trim(), email = _email.text.trim().toLowerCase(), auth = _db.auth;
    final newName = name == auth.name ? null : name, newEmail = email == auth.email ? null : email;
    final newPassword = _password.text.isEmpty ? null : _password.text;
    if (newName == null && newEmail == null && newPassword == null) return Navigator.pop(context);
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await auth.updateProfile(name: newName, email: newEmail, password: newPassword);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _problem = problemText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field(
        'Name',
        child: TextField(
          controller: _name,
          enabled: !_busy,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
        ),
      ),
      Field(
        'Email',
        child: TextField(
          controller: _email,
          enabled: !_busy,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          textInputAction: TextInputAction.next,
        ),
      ),
      Field(
        'New password',
        child: SecretField(
          controller: _password,
          enabled: !_busy,
          hint: 'Leave empty to keep yours',
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.next,
        ),
      ),
      Field(
        'New password again',
        child: SecretField(
          controller: _again,
          enabled: !_busy,
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
        ),
      ),
      if (_db.sync.hasDatabase)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            'A new email or password also applies on your computer after it syncs.',
            style: context.text.bodySmall?.copyWith(color: context.colors.muted),
          ),
        ),
      FormProblem(_problem),
      SubmitButton('Save', busyLabel: 'Saving…', busy: _busy, onPressed: _save),
    ],
  );
}

Future<void> deleteAccount(BuildContext context) async {
  final navigator = Navigator.of(context), messenger = ScaffoldMessenger.of(context);
  final deleted = await showFormSheet<bool>(
    context,
    title: 'Delete your account',
    builder: (_) => const [_DeleteForm()],
  );
  if (deleted != true) return;
  navigator.popUntil((route) => route.isFirst);
  messenger.showSnackBar(const SnackBar(content: Text('Your account was deleted')));
}

class _DeleteForm extends StatefulWidget {
  const _DeleteForm();

  @override
  State<_DeleteForm> createState() => _DeleteFormState();
}

class _DeleteFormState extends State<_DeleteForm> {
  late final _db = context.read<AppDatabase>();
  late final _connected = _db.sync.hasDatabase;
  final _password = TextEditingController();
  bool _everywhere = false, _busy = false;
  String? _problem;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || _password.text.isEmpty) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await _db.auth.deleteAccount(_password.text, everywhere: _everywhere);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _problem = problemText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Callout(
          icon: Icons.warning_amber_rounded,
          tone: Tone.negative,
          text:
              'This erases your account, tasks, notes, money records and saved passwords from this phone. '
              'It can\'t be undone.',
        ),
        const SizedBox(height: 16),
        if (_connected) ...[
          SettingsGroup(
            inset: 16,
            children: [
              CheckboxListTile(
                value: _everywhere,
                onChanged: _busy ? null : (on) => setState(() => _everywhere = on!),
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Also delete everything from my database'),
              ),
            ],
          ),
          const GroupNote(
            'If you use TaskPulse on a computer or another phone, delete the account there too, or it will put '
            'it back.',
          ),
          const SizedBox(height: 18),
        ],
        Field(
          'Your password, to confirm',
          child: SecretField(
            controller: _password,
            enabled: !_busy,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() => _problem = null),
            onSubmitted: (_) => _delete(),
          ),
        ),
        FormProblem(_problem),
        SubmitButton(
          'Delete account',
          busyLabel: 'Deleting…',
          busy: _busy,
          destructive: true,
          onPressed: _password.text.isEmpty ? null : _delete,
        ),
      ],
    ),
  );
}
