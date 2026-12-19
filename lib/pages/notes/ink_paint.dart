import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../controllers/ink.dart';
import '../../models/merge.dart';

const paperColor = Color(0xFFFFFFFF);
const ruleColor = Color(0xFFD9D6D0);
const ruleWidth = 4.0, dotRadius = 7.0;

void paintBackground(Canvas canvas, InkPage page, {ui.Image? pdf}) {
  final area = Offset.zero & page.size;
  canvas.drawRect(area, Paint()..color = paperColor);
  if (pdf != null) {
    paintImage(canvas: canvas, rect: area, image: pdf, fit: BoxFit.fill, filterQuality: FilterQuality.medium);
  }
  final rule = Paint()
    ..color = ruleColor
    ..strokeWidth = ruleWidth;
  switch (page.background) {
    case 'lines':
      for (var y = ruleGap; y < page.h; y += ruleGap) {
        canvas.drawLine(Offset(0, y.toDouble()), Offset(page.w.toDouble(), y.toDouble()), rule);
      }
      canvas.drawLine(const Offset(ruleMargin + 0.0, 0), Offset(ruleMargin + 0.0, page.h.toDouble()), rule);
    case 'grid':
      for (var y = gridGap; y < page.h; y += gridGap) {
        canvas.drawLine(Offset(0, y.toDouble()), Offset(page.w.toDouble(), y.toDouble()), rule);
      }
      for (var x = gridGap; x < page.w; x += gridGap) {
        canvas.drawLine(Offset(x.toDouble(), 0), Offset(x.toDouble(), page.h.toDouble()), rule);
      }
    case 'dots':
      final dots = <Offset>[
        for (var y = dotGap; y < page.h; y += dotGap)
          for (var x = dotGap; x < page.w; x += dotGap) Offset(x.toDouble(), y.toDouble()),
      ];
      canvas.drawPoints(
        ui.PointMode.points,
        dots,
        rule
          ..strokeWidth = dotRadius * 2
          ..strokeCap = StrokeCap.round,
      );
  }
}

Path segmentsPath(List<InkSegment> segments) {
  final path = Path()..moveTo(segments.first.x0, segments.first.y0);
  for (final s in segments) {
    path.quadraticBezierTo(s.cx, s.cy, s.x1, s.y1);
  }
  return path;
}

void paintStroke(Canvas canvas, InkStroke stroke, {Color? color}) {
  final segments = stroke.segments;
  if (segments.isEmpty) return;
  final paint = Paint()
    ..color = color ?? stroke.paintColor
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  final first = segments.first;
  if (stroke.points.length == 1 || segments.length == 1 && first.x0 == first.x1 && first.y0 == first.y1) {
    canvas.drawCircle(Offset(first.x0, first.y0), first.width / 2, paint..style = PaintingStyle.fill);
    return;
  }
  if (stroke.joined) {
    canvas.drawPath(segmentsPath(segments), paint..strokeWidth = first.width);
    return;
  }
  for (final s in segments) {
    paint.strokeWidth = s.width;
    canvas.drawPath(
      Path()
        ..moveTo(s.x0, s.y0)
        ..quadraticBezierTo(s.cx, s.cy, s.x1, s.y1),
      paint,
    );
  }
}

void paintStrokes(Canvas canvas, Iterable<InkStroke> strokes) {
  for (final s in strokes) {
    if (s.isHighlighter) paintStroke(canvas, s);
  }
  for (final s in strokes) {
    if (!s.isHighlighter) paintStroke(canvas, s);
  }
}

ui.Picture recordStrokes(Iterable<InkStroke> strokes) {
  final recorder = ui.PictureRecorder();
  paintStrokes(Canvas(recorder), strokes);
  return recorder.endRecording();
}

Json exportedPage(InkPage page, {String? pdfPath}) => {
  'w': page.w,
  'h': page.h,
  'background': page.background,
  'pdf': pdfPath == null ? null : {'path': pdfPath, 'page': page.pdfPage},
  'strokes': [
    for (final s in [...page.strokes.where((s) => s.isHighlighter), ...page.strokes.where((s) => !s.isHighlighter)])
      {
        'color': s.paintColor.toARGB32(),
        'joined': s.joined,
        'd': Float32List.fromList([
          for (final seg in s.segments) ...[seg.x0, seg.y0, seg.cx, seg.cy, seg.x1, seg.y1, seg.width],
        ]),
      },
  ],
};

Future<Uint8List> pagePng(InkPage page, {ui.Image? pdf, int width = 2000}) async {
  final scale = width / page.w, height = (page.h * scale).round();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  paintBackground(canvas, page, pdf: pdf);
  paintStrokes(canvas, page.strokes);
  final image = await recorder.endRecording().toImage(width, height);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
