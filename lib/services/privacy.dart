/// Keeps passwords out of screenshots, the recent apps view and keyboards.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _channel = MethodChannel('taskpulse/privacy');

Future<bool> _call(String method, Object? argument) async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    await _channel.invokeMethod<void>(method, argument);
    return true;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false; // in tests
  }
}

/// Copies [text] marked as sensitive where the system supports it, so it isn't
/// shown in the clipboard preview or suggested by keyboards.
Future<void> copySecret(String text) async {
  if (!await _call('copySecret', text)) await Clipboard.setData(ClipboardData(text: text));
}

/// Blocks screenshots while [child] is on screen. iPhones don't allow that;
/// there, SceneDelegate.swift covers the recent apps view.
class PrivateScreen extends StatefulWidget {
  const PrivateScreen({super.key, required this.child});
  final Widget child;

  @override
  State<PrivateScreen> createState() => _PrivateScreenState();
}

class _PrivateScreenState extends State<PrivateScreen> {
  static int _open = 0;

  @override
  void initState() {
    super.initState();
    if (_open++ == 0) _call('blockScreenshots', true);
  }

  @override
  void dispose() {
    if (--_open == 0) _call('blockScreenshots', false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
