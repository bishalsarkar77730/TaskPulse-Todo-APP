import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../models/merge.dart';
import '../models/repository.dart';

const inkPalette = [
  '#000000',
  '#4B5563',
  '#9CA3AF',
  '#FFFFFF',
  '#DC2626',
  '#EA580C',
  '#F59E0B',
  '#FACC15',
  '#16A34A',
  '#22C55E',
  '#0D9488',
  '#06B6D4',
  '#2563EB',
  '#4F46E5',
  '#9333EA',
  '#DB2777',
];

const inkBackgrounds = ['blank', 'lines', 'grid', 'dots'];
const boardBackgrounds = ['blank', 'dots'];

typedef PageSize = ({int w, int h});

const a4Page = (w: 5953, h: 8419);
const boardPage = (w: 24000, h: 16000);

const ruleGap = 300, ruleMargin = 600, gridGap = 250, dotGap = 250;
const highlighterAlpha = 0.35;
const pen = 'pen', highlighter = 'highlighter';

class InkPoint {
  const InkPoint(this.x, this.y, [this.p = 0]);
  final int x, y, p;

  Offset get offset => Offset(x.toDouble(), y.toDouble());

  @override
  bool operator ==(Object other) => other is InkPoint && other.x == x && other.y == y && other.p == p;

  @override
  int get hashCode => Object.hash(x, y, p);

  @override
  String toString() => '($x, $y, $p)';
}

int _short(int value) => value.clamp(-32768, 32767);

String encodePoints(List<InkPoint> points) {
  final bytes = ByteData(points.length * 5);
  var x = 0, y = 0;
  for (final (i, point) in points.indexed) {
    final dx = _short(point.x - x), dy = _short(point.y - y);
    bytes
      ..setInt16(i * 5, dx, Endian.little)
      ..setInt16(i * 5 + 2, dy, Endian.little)
      ..setUint8(i * 5 + 4, point.p.clamp(0, 255));
    x += dx;
    y += dy;
  }
  return base64.encode(bytes.buffer.asUint8List());
}

List<InkPoint> decodePoints(String text) {
  final Uint8List bytes;
  try {
    bytes = base64.decode(text);
  } on FormatException {
    return const [];
  }
  final data = ByteData.sublistView(bytes), points = <InkPoint>[];
  var x = 0, y = 0;
  for (var at = 0; at + 5 <= bytes.length; at += 5) {
    x += data.getInt16(at, Endian.little);
    y += data.getInt16(at + 2, Endian.little);
    points.add(InkPoint(x, y, data.getUint8(at + 4)));
  }
  return points;
}

int pressureOf(double pressure, double min, double max) {
  if (max <= min) return 0;
  return (((pressure - min) / (max - min)).clamp(0.0, 1.0) * 255).round().clamp(1, 255);
}

double widthAt(int width, int p) => p > 0 ? width * (0.35 + 0.65 * p / 255) : width.toDouble();

Color colorOf(String hex, {double opacity = 1}) {
  final value = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0;
  return Color(0xFF000000 | value).withValues(alpha: opacity);
}

typedef InkSegment = ({double x0, double y0, double cx, double cy, double x1, double y1, double width});

class InkStroke {
  InkStroke({
    String? id,
    required this.tool,
    required this.color,
    required this.width,
    required this.points,
    String? encoded,
  }) : id = id ?? newId(),
       _pts = encoded;

  final String id, tool, color;
  final int width;
  final List<InkPoint> points;
  String? _pts;

  String get pts => _pts ??= encodePoints(points);
  bool get isHighlighter => tool == highlighter;
  bool get joined => isHighlighter || points.every((p) => p.p == 0);
  Color get paintColor => colorOf(color, opacity: isHighlighter ? highlighterAlpha : 1);

  late final Rect bounds = () {
    if (points.isEmpty) return Rect.zero;
    var left = points.first.x, top = points.first.y, right = left, bottom = top;
    for (final p in points) {
      left = math.min(left, p.x);
      top = math.min(top, p.y);
      right = math.max(right, p.x);
      bottom = math.max(bottom, p.y);
    }
    return Rect.fromLTRB(left.toDouble(), top.toDouble(), right.toDouble(), bottom.toDouble()).inflate(width / 2);
  }();

  late final List<InkSegment> segments = strokeSegments(this);

  Json toJson() => {'id': id, 'tool': tool, 'color': color, 'width': width, 'pts': pts};

  static InkStroke? fromJson(Object? json) {
    if (json is! Map) return null;
    final pts = json['pts'];
    if (pts is! String) return null;
    final points = decodePoints(pts);
    if (points.isEmpty) return null;
    return InkStroke(
      id: '${json['id'] ?? newId()}',
      tool: json['tool'] == highlighter ? highlighter : pen,
      color: json['color'] is String ? json['color'] as String : '#000000',
      width: (json['width'] as num?)?.round() ?? 20,
      points: points,
      encoded: pts,
    );
  }

  InkStroke moved(int dx, int dy) => InkStroke(
    id: id,
    tool: tool,
    color: color,
    width: width,
    points: [for (final p in points) InkPoint(p.x + dx, p.y + dy, p.p)],
  );

  InkStroke recoloured(String to) =>
      InkStroke(id: id, tool: tool, color: to, width: width, points: points, encoded: _pts);

  InkStroke copied({int dx = 0, int dy = 0}) => InkStroke(
    tool: tool,
    color: color,
    width: width,
    points: [for (final p in points) InkPoint(p.x + dx, p.y + dy, p.p)],
  );
}

List<InkSegment> strokeSegments(InkStroke stroke) {
  final pts = stroke.points, constant = stroke.joined;
  double w(InkPoint p) => constant ? stroke.width.toDouble() : widthAt(stroke.width, p.p);
  InkSegment line(InkPoint a, double bx, double by, double width) =>
      (x0: a.x.toDouble(), y0: a.y.toDouble(), cx: (a.x + bx) / 2, cy: (a.y + by) / 2, x1: bx, y1: by, width: width);
  if (pts.isEmpty) return const [];
  final first = pts.first;
  if (pts.length == 1) return [line(first, first.x.toDouble(), first.y.toDouble(), w(first))];
  if (pts.length == 2) return [line(first, pts[1].x.toDouble(), pts[1].y.toDouble(), (w(first) + w(pts[1])) / 2)];
  double mx(int i) => (pts[i].x + pts[i + 1].x) / 2;
  double my(int i) => (pts[i].y + pts[i + 1].y) / 2;
  final segments = [line(first, mx(0), my(0), w(first))];
  for (var i = 1; i < pts.length - 1; i++) {
    segments.add((
      x0: mx(i - 1),
      y0: my(i - 1),
      cx: pts[i].x.toDouble(),
      cy: pts[i].y.toDouble(),
      x1: mx(i),
      y1: my(i),
      width: w(pts[i]),
    ));
  }
  final last = pts.last, before = pts.length - 2;
  segments.add((
    x0: mx(before),
    y0: my(before),
    cx: (mx(before) + last.x) / 2,
    cy: (my(before) + last.y) / 2,
    x1: last.x.toDouble(),
    y1: last.y.toDouble(),
    width: w(last),
  ));
  return segments;
}

double _toSegment(Offset p, Offset a, Offset b) {
  final ab = b - a, length = ab.distanceSquared;
  if (length == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / length).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

bool strokeHit(InkStroke stroke, Offset at, double radius) {
  final reach = radius + stroke.width / 2;
  if (!stroke.bounds.inflate(radius).contains(at)) return false;
  final pts = stroke.points;
  if (pts.length == 1) return (pts.first.offset - at).distance <= reach;
  for (var i = 1; i < pts.length; i++) {
    if (_toSegment(at, pts[i - 1].offset, pts[i].offset) <= reach) return true;
  }
  return false;
}

bool strokeCrossed(InkStroke stroke, Offset from, Offset to, double radius) {
  final distance = (to - from).distance, steps = math.max(1, (distance / math.max(radius, 1)).ceil());
  for (var i = 0; i <= steps; i++) {
    if (strokeHit(stroke, Offset.lerp(from, to, i / steps)!, radius)) return true;
  }
  return false;
}

bool insidePolygon(List<Offset> polygon, Offset p) {
  var inside = false;
  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final a = polygon[i], b = polygon[j];
    if ((a.dy > p.dy) != (b.dy > p.dy) && p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

bool strokeInLasso(InkStroke stroke, List<Offset> polygon) =>
    polygon.length >= 3 && stroke.points.every((p) => insidePolygon(polygon, p.offset));

class InkPage {
  InkPage({
    String? id,
    required this.noteId,
    required this.index,
    required this.w,
    required this.h,
    this.background = 'blank',
    this.pdfFile,
    this.pdfPage = 0,
    List<InkStroke>? strokes,
    Json? source,
  }) : id = id ?? newId(),
       strokes = strokes ?? const [],
       _source = source ?? const {};

  final String id, noteId;
  int index;
  final int w, h;
  String background;
  final String? pdfFile;
  final int pdfPage;
  List<InkStroke> strokes;
  final Json _source;

  bool get isBoard => w == boardPage.w && h == boardPage.h;
  Size get size => Size(w.toDouble(), h.toDouble());
  String? get stamp => _source['updated_at'] as String?;

  static InkPage fromJson(Json json) {
    final pdf = json['pdf'];
    int number(Object? value, int fallback) => value is num && value > 0 ? value.round() : fallback;
    return InkPage(
      id: '${json['id']}',
      noteId: '${json['note_id'] ?? ''}',
      index: (json['index'] as num?)?.round() ?? 0,
      w: number(json['w'], a4Page.w),
      h: number(json['h'], a4Page.h),
      background: inkBackgrounds.contains(json['background']) ? json['background'] as String : 'blank',
      pdfFile: pdf is Map && pdf['file'] is String ? pdf['file'] as String : null,
      pdfPage: pdf is Map ? (pdf['page'] as num?)?.round() ?? 0 : 0,
      strokes: [for (final s in json['strokes'] as List? ?? const []) ?InkStroke.fromJson(s)],
      source: json,
    );
  }

  Json toJson() => {
    ..._source,
    'id': id,
    'note_id': noteId,
    'index': index,
    'w': w,
    'h': h,
    'background': background,
    'pdf': pdfFile == null ? null : {'file': pdfFile, 'page': pdfPage},
    'strokes': [for (final s in strokes) s.toJson()],
    'created_at': _source['created_at'] ?? nowIso(),
  };

  InkPage blankAfter() => InkPage(
    noteId: noteId,
    index: index + 1,
    w: pdfFile == null ? w : a4Page.w,
    h: pdfFile == null ? h : a4Page.h,
    background: pdfFile == null ? background : 'blank',
  );
}

int comparePages(InkPage a, InkPage b) {
  final order = a.index.compareTo(b.index);
  return order != 0 ? order : a.id.compareTo(b.id);
}

List<InkPage> sortedPages(Iterable<Json> docs) => [for (final d in docs) InkPage.fromJson(d)]..sort(comparePages);

List<InkPage> movedPage(List<InkPage> pages, int from, int to) {
  final list = [...pages];
  final page = list.removeAt(from);
  list.insert(to.clamp(0, list.length), page);
  for (final (i, p) in list.indexed) {
    p.index = i;
  }
  return list;
}

Rect contentBounds(Iterable<InkStroke> strokes) =>
    strokes.map((s) => s.bounds).fold<Rect?>(null, (all, b) => all?.expandToInclude(b) ?? b) ?? Rect.zero;
