import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../models/auth.dart';

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
String? emailProblem(String email) => _email.hasMatch(email.trim()) ? null : 'Enter a valid email address.';

String? newPasswordProblem(String password) =>
    password.length < AuthService.minPassword ? 'Use at least ${AuthService.minPassword} characters.' : null;

String? databaseProblem(String uri) => uri.trim().startsWith(RegExp(r'mongodb(\+srv)?://'))
    ? null
    : 'Enter a connection string that starts with mongodb:// or mongodb+srv://.';

String problemText(Object error) =>
    error is AuthException ? error.message : 'Something went wrong. Nothing was lost; try again.';

class SecretField extends StatefulWidget {
  const SecretField({
    super.key,
    required this.controller,
    this.hint,
    this.what = 'password',
    this.pasteable = false,
    this.enabled = true,
    this.autofillHints,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? hint;
  final String what;
  final bool pasteable, enabled;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged, onSubmitted;

  @override
  State<SecretField> createState() => _SecretFieldState();
}

class _SecretFieldState extends State<SecretField> {
  bool _hidden = true;

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    if (text.isEmpty || !mounted) return;
    widget.controller.text = text;
    widget.onChanged?.call(text);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    enabled: widget.enabled,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: widget.autofillHints,
    textInputAction: widget.textInputAction,
    onChanged: widget.onChanged,
    onSubmitted: widget.onSubmitted,
    decoration: InputDecoration(
      hintText: widget.hint,
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.pasteable)
            IconButton(
              tooltip: 'Paste',
              icon: const Icon(Icons.content_paste, size: 20),
              onPressed: widget.enabled ? _paste : null,
            ),
          IconButton(
            tooltip: '${_hidden ? 'Show' : 'Hide'} ${widget.what}',
            icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ],
      ),
    ),
  );
}

class FormProblem extends StatelessWidget {
  const FormProblem(this.text, {super.key});
  final String? text;

  @override
  Widget build(BuildContext context) => text == null
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(text!, style: TextStyle(color: context.colors.negative)),
          ),
        );
}

class SubmitButton extends StatelessWidget {
  const SubmitButton(
    this.label, {
    super.key,
    required this.busyLabel,
    required this.busy,
    required this.onPressed,
    this.destructive = false,
  });
  final String label, busyLabel;
  final bool busy, destructive;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: destructive
        ? FilledButton.styleFrom(backgroundColor: context.colors.negative, foregroundColor: context.colors.onAccent)
        : null,
    onPressed: busy ? null : onPressed,
    child: busy
        ? Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 12,
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: context.colors.muted),
              ),
              Flexible(child: Text(busyLabel)),
            ],
          )
        : Text(label),
  );
}

class Steps extends StatelessWidget {
  const Steps(this.steps, {super.key});
  final List<String> steps;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 8,
    children: [
      for (final (i, step) in steps.indexed)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text('${i + 1}.', style: TextStyle(color: context.colors.muted)),
            Expanded(child: Text(step)),
          ],
        ),
    ],
  );
}
