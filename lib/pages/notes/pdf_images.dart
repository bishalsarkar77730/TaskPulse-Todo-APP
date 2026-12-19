import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../services/note_files.dart';
import '../../services/pdf_platform.dart';

class PdfImages extends ChangeNotifier {
  PdfImages(this.files) {
    files.addListener(_filesChanged);
  }

  final NoteFiles files;
  static const _kept = 10;
  final _images = <String, (int, ui.Image)>{};
  final _loading = <String>{};
  final _failed = <String, int>{};
  bool _disposed = false;

  static int bucket(int width) => switch (width) {
    <= 512 => 512,
    <= 1024 => 1024,
    <= 1600 => 1600,
    _ => 2400,
  };

  void _filesChanged() {
    _failed.clear();
    if (!_disposed) notifyListeners();
  }

  FileState? state(String hash) => files.state(hash);

  ui.Image? image(String hash, int page, int width) {
    final key = '$hash/$page', have = _images[key], size = bucket(width);
    if (have != null) {
      _images.remove(key);
      _images[key] = have;
    }
    final tried = _failed[key];
    if ((have == null || have.$1 < size) && !_loading.contains(key) && (tried == null || tried < size)) {
      unawaited(_load(key, hash, page, size));
    }
    return have?.$2;
  }

  Future<void> _load(String key, String hash, int page, int size) async {
    _loading.add(key);
    try {
      if (!await files.ensure(hash)) {
        _failed[key] = size;
        return;
      }
      final bytes = await PdfPlatform.instance.render((await files.fileFor(hash)).path, page, size);
      if (bytes == null || _disposed) {
        _failed[key] = size;
        return;
      }
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (_disposed) {
        frame.image.dispose();
        return;
      }
      _images.remove(key)?.$2.dispose();
      _images[key] = (size, frame.image);
      while (_images.length > _kept) {
        _images.remove(_images.keys.first)?.$2.dispose();
      }
      notifyListeners();
    } catch (_) {
      _failed[key] = size;
    } finally {
      _loading.remove(key);
    }
  }

  Future<ui.Image?> full(String hash, int page, int width) async {
    if (!await files.ensure(hash)) return null;
    final bytes = await PdfPlatform.instance.render((await files.fileFor(hash)).path, page, width);
    if (bytes == null) return null;
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  @override
  void dispose() {
    _disposed = true;
    files.removeListener(_filesChanged);
    for (final (_, image) in _images.values) {
      image.dispose();
    }
    _images.clear();
    super.dispose();
  }
}
