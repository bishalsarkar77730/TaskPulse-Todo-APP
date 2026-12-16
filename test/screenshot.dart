/// Renders pages to PNG files so a person can look at them.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Real letters and icons instead of the test renderer's boxes. Call inside
/// `tester.runAsync`.
Future<void> loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files.map(File.new).where((f) => f.existsSync())) {
      loader.addFont(file.readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }

  // .../bin/cache/artifacts/engine/<platform>/flutter_tester
  final fonts = '${File(Platform.resolvedExecutable).parent.parent.parent.path}/material_fonts';
  await load('Roboto', ['Regular', 'Medium', 'Bold'].map((w) => '$fonts/Roboto-$w.ttf').toList());
  await load('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
}

/// Saves what is on screen, e.g. `shot(tester, 'C:/temp/today.png')`.
Future<void> shot(WidgetTester tester, String path) async {
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
