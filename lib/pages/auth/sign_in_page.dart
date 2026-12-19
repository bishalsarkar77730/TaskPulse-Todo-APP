import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/database.dart';
import '../../widgets/widgets.dart';
import 'forms.dart';

enum _Mode { welcome, signIn, register, database }

class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  late final _home = context.read<AppDatabase>().auth.hasAccounts ? _Mode.signIn : _Mode.welcome;
  late _Mode _mode = _home;
  final _uri = TextEditingController(), _name = TextEditingController();
  final _email = TextEditingController(), _password = TextEditingController();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    for (final field in [_uri, _name, _email, _password]) {
      field.dispose();
    }
    super.dispose();
  }

  void _go(_Mode mode) {
    FocusScope.of(context).unfocus();
    setState(() {
      _mode = mode;
      _problem = null;
      _password.clear();
    });
  }

  void _clearProblem([String? _]) {
    if (_problem != null) setState(() => _problem = null);
  }

  String? _validate() {
    if (_mode == _Mode.database) {
      if (databaseProblem(_uri.text) case final problem?) return problem;
    }
    if (_mode == _Mode.register && _name.text.trim().isEmpty) return 'Enter your name.';
    if (emailProblem(_email.text) case final problem?) return problem;
    if (_password.text.isEmpty) return 'Enter your password.';
    return _mode == _Mode.register ? newPasswordProblem(_password.text) : null;
  }

  Future<void> _submit() async {
    if (_busy) return;
    final problem = _validate();
    if (problem != null) return setState(() => _problem = problem);
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _problem = null;
    });
    final auth = context.read<AppDatabase>().auth;
    try {
      await switch (_mode) {
        _Mode.register => auth.register(_name.text, _email.text, _password.text),
        _Mode.database => auth.signInFromDatabase(_uri.text, _email.text, _password.text),
        _ => auth.signIn(_email.text, _password.text),
      };
      TextInput.finishAutofillContext();
    } catch (error) {
      if (mounted) setState(() => _problem = problemText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _mode == _home && !_busy,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_busy) _go(_home);
    },
    child: Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, size) => SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: (size.maxHeight - 48).clamp(0, double.infinity)),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: GlassSurface(
                    level: Glass.panel,
                    shadow: true,
                    radius: const BorderRadius.all(Radius.circular(24)),
                    padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
                    child: AutofillGroup(
                      key: ValueKey(_mode),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _Brand(),
                          const SizedBox(height: 22),
                          ..._mode == _Mode.welcome ? _welcome() : _form(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _intro(String text) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 24),
    child: Text(text, style: context.text.bodyMedium?.copyWith(color: context.colors.muted)),
  );

  List<Widget> _welcome() => [
    Text('Everything, in one calm place', style: context.text.headlineMedium),
    _intro('Tasks, notes, money, reminders and passwords in one place. Free, and your data stays yours.'),
    RowGroup(
      children: [
        _choice(
          Icons.computer,
          'I already use TaskPulse on my computer',
          'Bring your account and everything in it to this phone.',
          _Mode.database,
        ),
        _choice(
          Icons.person_add_alt,
          'I\'m new here',
          'Create an account. It stays on this phone until you connect a database.',
          _Mode.register,
        ),
      ],
    ),
  ];

  Widget _choice(IconData icon, String title, String detail, _Mode mode) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    leading: SoftIcon(icon, size: 40, iconSize: 20),
    title: Text(title, style: context.text.titleSmall?.copyWith(fontSize: 15.5)),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(detail, style: context.text.bodySmall?.copyWith(color: context.colors.muted, fontSize: 13.5)),
    ),
    trailing: Icon(Icons.chevron_right, size: 20, color: context.colors.text3),
    onTap: () => _go(mode),
  );

  List<Widget> _form() {
    final registering = _mode == _Mode.register, fromDatabase = _mode == _Mode.database;
    return [
      Text(switch (_mode) {
        _Mode.register => 'Create an account',
        _Mode.database => 'Use your computer\'s account',
        _ => 'Sign in',
      }, style: context.text.headlineMedium),
      _intro(switch (_mode) {
        _Mode.register => 'It stays on this phone until you connect a database in Settings.',
        _Mode.database => 'Both devices share your data through a database you own.',
        _ => 'Sign in to pick up where you left off.',
      }),
      if (fromDatabase) ...[
        const Steps([
          'On your computer, open TaskPulse and go to Settings > Sync & storage.',
          'Connect a database there, if you haven\'t yet. Keep the connection string you used.',
          'Enter the same connection string here, with the email and password you use on the computer.',
        ]),
        const SizedBox(height: 24),
        Field(
          'Database connection string',
          child: SecretField(
            controller: _uri,
            enabled: !_busy,
            what: 'connection string',
            hint: 'mongodb+srv://…',
            pasteable: true,
            textInputAction: TextInputAction.next,
            onChanged: _clearProblem,
          ),
        ),
      ],
      if (registering)
        Field(
          'Name',
          child: TextField(
            controller: _name,
            enabled: !_busy,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
            onChanged: _clearProblem,
          ),
        ),
      Field(
        'Email',
        child: TextField(
          controller: _email,
          enabled: !_busy,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          autofillHints: const [AutofillHints.username, AutofillHints.email],
          onChanged: _clearProblem,
        ),
      ),
      Field(
        'Password',
        child: SecretField(
          controller: _password,
          enabled: !_busy,
          hint: registering ? 'At least 8 characters' : null,
          textInputAction: TextInputAction.done,
          autofillHints: [registering ? AutofillHints.newPassword : AutofillHints.password],
          onChanged: _clearProblem,
          onSubmitted: (_) => _submit(),
        ),
      ),
      if (registering)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            'There is no way to reset a forgotten password, so keep it somewhere safe.',
            style: context.text.bodySmall?.copyWith(color: context.colors.muted),
          ),
        ),
      FormProblem(_problem),
      SubmitButton(
        registering ? 'Create account' : 'Sign in',
        busyLabel: registering ? 'Creating account…' : 'Signing in…',
        busy: _busy,
        onPressed: _submit,
      ),
      const SizedBox(height: 16),
      if (_mode != _Mode.signIn && context.read<AppDatabase>().auth.hasAccounts)
        _link('Sign in to an account on this phone', _Mode.signIn),
      if (!registering) _link('Create an account', _Mode.register),
      if (!fromDatabase) _link('Use an account from my computer', _Mode.database),
    ];
  }

  Widget _link(String text, _Mode mode) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: _busy ? null : () => _go(mode),
      style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 4)),
      child: Text(text),
    ),
  );
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(10)),
          child: Icon(Icons.done_all_rounded, size: 20, color: c.onAccent),
        ),
        const SizedBox(width: 10),
        Flexible(child: Text('TaskPulse', style: context.text.titleMedium?.copyWith(letterSpacing: -0.2))),
      ],
    );
  }
}
