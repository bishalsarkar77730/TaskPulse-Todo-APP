import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class VoiceInput {
  static const _channel = MethodChannel('taskpulse/voice');
  static bool? _available;

  static Future<T?> _call<T>(String method) async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return await _channel.invokeMethod<T>(method);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('Voice: $method ${e.code}');
      return null;
    }
  }

  static Future<bool> available() async => _available ??= await _call<bool>('available') ?? false;
  static Future<String?> listen() => _call<String>('listen');
  static Future<String?> takeHeard() => _call<String>('takeHeard');
}
