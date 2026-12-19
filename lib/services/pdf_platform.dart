import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/merge.dart';

class PdfProblem implements Exception {
  const PdfProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class PdfPlatform {
  static PdfPlatform instance = ChannelPdf();

  Future<List<Size>> pages(String path);
  Future<Uint8List?> render(String path, int page, int width);
  Future<void> export(String out, List<Json> pages);
}

class ChannelPdf implements PdfPlatform {
  static const _channel = MethodChannel('taskpulse/pdf');

  Future<T?> _call<T>(String method, Json arguments) async {
    if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) {
      throw const PdfProblem('PDFs open only in the phone app.');
    }
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw const PdfProblem('PDFs can\'t be opened on this phone.');
    } on PlatformException catch (e) {
      throw PdfProblem(switch (e.code) {
        'locked' => 'That PDF is protected with a password. Remove the password and import it again.',
        'memory' => 'That PDF is too big to handle on this phone.',
        _ => 'That PDF couldn\'t be read.',
      });
    }
  }

  @override
  Future<List<Size>> pages(String path) async {
    final sizes = await _call<List<Object?>>('pages', {'path': path}) ?? const [];
    return [
      for (final s in sizes)
        if (s is List && s.length == 2) Size((s[0] as num).toDouble(), (s[1] as num).toDouble()),
    ];
  }

  @override
  Future<Uint8List?> render(String path, int page, int width) =>
      _call<Uint8List>('render', {'path': path, 'page': page, 'width': width});

  @override
  Future<void> export(String out, List<Json> pages) => _call<bool>('export', {'out': out, 'pages': pages});
}
