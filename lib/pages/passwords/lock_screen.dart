import 'package:flutter/material.dart';

import '../../controllers/vault.dart';
import '../../core/theme.dart';
import '../../widgets/widgets.dart';

class LockScreen extends StatefulWidget {
  const LockScreen(this.vault, {super.key});
  final VaultController vault;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _password = TextEditingController(), _repeat = TextEditingController();
  late final _creating = !widget.vault.isInitialised;
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final password = _password.text;
    final problem = _creating
        ? masterPasswordProblem(password, _repeat.text)
        : password.isEmpty
        ? 'Enter your master password.'
        : null;
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? failure;
    try {
      if (_creating) {
        await widget.vault.createMaster(password);
      } else if (!await widget.vault.unlock(password)) {
        failure = 'That password is not correct.';
      }
    } on VaultLocked {
    } on VaultException catch (error) {
      failure = error.message;
    }
    if (!mounted) return;
    _password.clear();
    _repeat.clear();
    setState(() {
      _busy = false;
      _problem = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, bottom = MediaQuery.paddingOf(context).bottom;
    const bar = GlassAppBar(title: Text('Passwords'));
    final top =
        GlassSliverBar.collapsedHeight(context, bar) +
        (GlassAppBar.roomForLarge(context) ? GlassSliverBar.largeRow : 0);
    final room = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom - top - 32 - bottom;
    return Scaffold(
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          const GlassSliverBar(bar),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(Space.page, 8, Space.page, 24 + bottom),
            sliver: SliverToBoxAdapter(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: room.clamp(0.0, double.infinity)),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 64,
                            height: 64,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: c.accentSoft,
                              border: Border.all(color: c.accent.withValues(alpha: .2)),
                            ),
                            child: Icon(
                              _creating ? Icons.shield_outlined : Icons.lock_outline,
                              size: 28,
                              color: c.accentText,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Semantics(
                          header: true,
                          child: Text(
                            _creating ? 'Create a master password' : 'Your vault is locked',
                            style: context.text.headlineSmall,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _creating
                              ? 'It encrypts every password you save, here and on your other devices. '
                                    'It is never stored, so it can\'t be recovered if you forget it.'
                              : 'Enter your master password. It is the same on all your devices.',
                          style: context.text.bodyMedium?.copyWith(color: c.text2),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                PasswordField(
                                  controller: _password,
                                  hint: 'Master password',
                                  enabled: !_busy,
                                  action: _creating ? TextInputAction.next : TextInputAction.done,
                                  onSubmitted: _creating ? null : (_) => _submit(),
                                ),
                                if (_creating) ...[
                                  const SizedBox(height: 12),
                                  PasswordField(
                                    controller: _repeat,
                                    hint: 'Repeat master password',
                                    enabled: !_busy,
                                    onSubmitted: (_) => _submit(),
                                  ),
                                ],
                                if (_problem != null) ...[
                                  const SizedBox(height: 12),
                                  Semantics(
                                    liveRegion: true,
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      spacing: 8,
                                      children: [
                                        Icon(Icons.error_outline, size: 18, color: c.negative),
                                        Expanded(
                                          child: Text(
                                            _problem!,
                                            style: context.text.bodyMedium?.copyWith(color: c.negative),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: _busy ? null : _submit,
                                  child: _busy
                                      ? Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const SizedBox.square(
                                              dimension: 16,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            ),
                                            const SizedBox(width: 10),
                                            Flexible(child: Text(_creating ? 'Creating vault' : 'Unlocking')),
                                          ],
                                        )
                                      : Text(_creating ? 'Create vault' : 'Unlock'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _creating
                              ? 'Use at least 8 characters, with letters and numbers or symbols.'
                              : 'The vault locks when you leave the app, and after 5 minutes without activity.',
                          style: context.text.bodySmall?.copyWith(fontSize: 13, color: c.faint),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.hint,
    this.enabled = true,
    this.visible = false,
    this.action = TextInputAction.done,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final bool enabled;
  final bool visible;
  final TextInputAction action;
  final ValueChanged<String>? onChanged, onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  late bool _shown = widget.visible;

  @override
  void didUpdateWidget(PasswordField old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) _shown = true;
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    enabled: widget.enabled,
    obscureText: !_shown,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    smartDashesType: SmartDashesType.disabled,
    smartQuotesType: SmartQuotesType.disabled,
    keyboardType: TextInputType.visiblePassword,
    textInputAction: widget.action,
    onChanged: widget.onChanged,
    onSubmitted: widget.onSubmitted,
    decoration: InputDecoration(
      hintText: widget.hint,
      suffixIcon: IconButton(
        tooltip: _shown ? 'Hide password' : 'Show password',
        icon: Icon(_shown ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
        onPressed: () => setState(() => _shown = !_shown),
      ),
    ),
  );
}
