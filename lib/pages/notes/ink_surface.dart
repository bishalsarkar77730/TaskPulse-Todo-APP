import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/ink.dart';
import '../../services/note_files.dart';
import 'ink_paint.dart';
import 'pdf_images.dart';

enum InkTool { pen, highlighter, eraser, lasso }

typedef InkSelection = ({String pageId, Set<String> ids});

enum _Mode { draw, erase, lasso, move, pan, pinch }

class InkSurface extends StatefulWidget {
  const InkSurface({
    super.key,
    required this.pages,
    required this.board,
    required this.tool,
    required this.color,
    required this.width,
    required this.penOnly,
    required this.images,
    required this.onStroke,
    required this.onErase,
    required this.onSelect,
    required this.onMoveSelection,
    required this.onCurrentPage,
    this.selection,
  });

  final List<InkPage> pages;
  final bool board, penOnly;
  final InkTool tool;
  final String color;
  final int width;
  final PdfImages images;
  final InkSelection? selection;
  final void Function(InkPage page, InkStroke stroke) onStroke;
  final void Function(InkPage page, Set<String> ids, int gesture) onErase;
  final void Function(InkPage page, Set<String> ids) onSelect;
  final void Function(int dx, int dy) onMoveSelection;
  final void Function(int index) onCurrentPage;

  @override
  State<InkSurface> createState() => InkSurfaceState();
}

class InkSurfaceState extends State<InkSurface> {
  static const _gap = 240.0, _side = 240.0, _eraserPx = 12.0, _stylusGrace = Duration(milliseconds: 600);

  final _view = _Tick(), _live = _Tick();
  Size _size = Size.zero;
  double _zoom = 1;
  Offset _offset = Offset.zero;
  bool _placed = false;
  List<Rect> _rects = const [];
  Size _content = Size.zero;
  int _current = 0;

  final _touches = <int, Offset>{};
  final _stylusDown = <int>{};
  DateTime _stylusSeen = DateTime.fromMillisecondsSinceEpoch(0);
  _Mode? _mode;
  int? _pointer;
  int _gesture = 0;
  InkPage? _page;
  InkTool _liveTool = InkTool.pen;
  final _points = <InkPoint>[];
  final _lasso = <Offset>[];
  Offset? _eraser, _moveFrom;
  Offset _moveBy = Offset.zero;
  Offset _panLast = Offset.zero;
  double _pinchDistance = 1, _pinchZoom = 1;
  Offset _pinchUnits = Offset.zero;
  double _panZoomBase = 1;

  final _pictures = <String, (List<InkStroke>, Object?, ui.Picture)>{};

  double get _minZoom => widget.board ? 0.25 : 0.5;
  static const _maxZoom = 4.0;

  double get _fit {
    if (_size.isEmpty || _content.isEmpty) return 1;
    if (widget.board) return math.max(_size.width / _content.width, _size.height / _content.height);
    return _size.width / (_content.width + _side * 2);
  }

  double get scale => _fit * _zoom;
  double get zoom => _zoom;
  int get currentPage => _current;

  @override
  void initState() {
    super.initState();
    _layout();
    widget.images.addListener(_view.ping);
  }

  @override
  void didUpdateWidget(InkSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (old.images != widget.images) {
      old.images.removeListener(_view.ping);
      widget.images.addListener(_view.ping);
    }
    final reshaped =
        old.pages.length != widget.pages.length ||
        old.board != widget.board ||
        [for (var i = 0; i < widget.pages.length; i++) old.pages[i].id != widget.pages[i].id].any((d) => d);
    _layout();
    if (old.board != widget.board) _placed = false;
    if (reshaped) _clamp();
    final keep = {for (final p in widget.pages) p.id};
    _pictures.removeWhere((id, entry) {
      if (keep.contains(id)) return false;
      entry.$3.dispose();
      return true;
    });
    _view.ping();
    _live.ping();
  }

  @override
  void dispose() {
    widget.images.removeListener(_view.ping);
    for (final (_, _, picture) in _pictures.values) {
      picture.dispose();
    }
    _view.dispose();
    _live.dispose();
    super.dispose();
  }

  void _layout() {
    final widest = widget.pages.fold<double>(0, (w, p) => math.max(w, p.w.toDouble()));
    final rects = <Rect>[];
    var y = 0.0;
    for (final p in widget.pages) {
      rects.add(Rect.fromLTWH((widest - p.w) / 2, y, p.w.toDouble(), p.h.toDouble()));
      y += p.h + _gap;
    }
    _rects = rects;
    _content = Size(widest, math.max(0, y - _gap));
  }

  void _place() {
    _zoom = 1;
    final k = scale;
    _offset = widget.board
        ? Offset((_size.width - _content.width * k) / 2, (_size.height - _content.height * k) / 2)
        : Offset((_size.width - _content.width * k) / 2, 16);
    _placed = true;
  }

  void _clamp() {
    if (_size.isEmpty) return;
    final k = scale, width = _content.width * k, height = _content.height * k;
    final marginX = widget.board ? 0.0 : 24.0;
    final marginY = widget.board ? 0.0 : 16.0;
    double axis(double value, double length, double view, double margin, {required bool centre}) {
      if (length + margin * 2 <= view) return centre ? (view - length) / 2 : math.min(margin, view - length);
      return value.clamp(view - length - (widget.board ? margin : margin + 80), margin);
    }

    _offset = Offset(
      axis(_offset.dx, width, _size.width, marginX, centre: true),
      axis(_offset.dy, height, _size.height, marginY, centre: widget.board),
    );
    _reportPage();
  }

  void _reportPage() {
    if (_rects.isEmpty) return;
    final centre = _units(_size.center(Offset.zero));
    var best = 0, distance = double.infinity;
    for (final (i, r) in _rects.indexed) {
      final d = r.contains(centre) ? 0.0 : (r.center - centre).distance;
      if (d < distance) (best, distance) = (i, d);
    }
    if (best == _current) return;
    _current = best;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCurrentPage(best);
    });
  }

  Offset _units(Offset screen) => (screen - _offset) / scale;

  int _pageAt(Offset units, {double slack = 0}) {
    for (final (i, r) in _rects.indexed) {
      if (r.inflate(slack).contains(units)) return i;
    }
    return -1;
  }

  Offset _inPage(Offset screen, int index) => _units(screen) - _rects[index].topLeft;

  void showPage(int index) {
    if (index < 0 || index >= _rects.length) return;
    _offset = Offset(_offset.dx, 16 - _rects[index].top * scale);
    _clamp();
    _view.ping();
  }

  void zoomBy(double factor, [Offset? focus]) {
    final at = focus ?? _size.center(Offset.zero), units = _units(at);
    _zoom = (_zoom * factor).clamp(_minZoom, _maxZoom);
    _offset = at - units * scale;
    _clamp();
    _view.ping();
    _live.ping();
  }

  void fitContent() {
    if (_size.isEmpty || widget.pages.isEmpty) return;
    final index = widget.board ? 0 : _current, page = widget.pages[index];
    var area = contentBounds(page.strokes);
    area = area.isEmpty ? Offset.zero & page.size : area.inflate(400).intersect(Offset.zero & page.size);
    final shifted = area.shift(_rects[index].topLeft);
    final k = math.min(_size.width / shifted.width, _size.height / shifted.height) * 0.94;
    _zoom = (k / _fit).clamp(_minZoom, _maxZoom);
    _offset = _size.center(Offset.zero) - shifted.center * scale;
    _clamp();
    _view.ping();
    _live.ping();
  }

  bool get _stylusNear => _stylusDown.isNotEmpty || DateTime.now().difference(_stylusSeen) < _stylusGrace;

  InkTool _toolFor(PointerEvent e) {
    if (e.kind == PointerDeviceKind.invertedStylus) return InkTool.eraser;
    if (e.kind == PointerDeviceKind.stylus) {
      if (e.buttons & kPrimaryStylusButton != 0) return InkTool.eraser;
      if (e.buttons & kSecondaryStylusButton != 0) return InkTool.lasso;
    }
    return widget.tool;
  }

  void _down(PointerDownEvent e) {
    final stylus = e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus;
    if (stylus) {
      _stylusDown.add(e.pointer);
      _stylusSeen = DateTime.now();
      if (_touches.isNotEmpty) {
        _touches.clear();
        if (_mode != null && _pointer != null && !_stylusDown.contains(_pointer)) _cancel();
      }
      if (_mode == null) _start(e, _toolFor(e));
      return;
    }
    if (e.kind == PointerDeviceKind.mouse) {
      if (_mode != null) return;
      if (e.buttons & kPrimaryMouseButton != 0) {
        _start(e, widget.tool);
      } else {
        _beginPan(e);
      }
      return;
    }
    if (e.kind != PointerDeviceKind.touch || _stylusNear) return;
    _touches[e.pointer] = e.localPosition;
    if (_touches.length == 2) {
      if (_mode == _Mode.draw || _mode == _Mode.erase || _mode == _Mode.lasso || _mode == _Mode.move) _cancel();
      _beginPinch();
    } else if (_touches.length == 1) {
      if (widget.penOnly) {
        _beginPan(e);
      } else {
        _start(e, widget.tool);
      }
    }
  }

  void _beginPan(PointerEvent e) {
    _mode = _Mode.pan;
    _pointer = e.pointer;
    _panLast = e.localPosition;
  }

  void _beginPinch() {
    final points = _touches.values.take(2).toList();
    _mode = _Mode.pinch;
    _pointer = null;
    _pinchDistance = math.max(1, (points[0] - points[1]).distance);
    _pinchZoom = _zoom;
    _pinchUnits = _units((points[0] + points[1]) / 2);
  }

  void _start(PointerDownEvent e, InkTool tool) {
    final units = _units(e.localPosition);
    final selection = widget.selection;
    if (selection != null) {
      final index = widget.pages.indexWhere((p) => p.id == selection.pageId);
      if (index >= 0) {
        final selected = widget.pages[index].strokes.where((s) => selection.ids.contains(s.id));
        final area = contentBounds(selected).shift(_rects[index].topLeft).inflate(20 / scale);
        if (area.contains(units)) {
          _mode = _Mode.move;
          _pointer = e.pointer;
          _page = widget.pages[index];
          _moveFrom = units;
          _moveBy = Offset.zero;
          return;
        }
      }
      widget.onSelect(widget.pages[math.max(0, index)], const {});
    }
    final index = _pageAt(units, slack: 60 / scale);
    if (index < 0) {
      if (e.kind == PointerDeviceKind.touch) _beginPan(e);
      return;
    }
    _page = widget.pages[index];
    _pointer = e.pointer;
    _liveTool = tool;
    final at = _inPage(e.localPosition, index);
    switch (tool) {
      case InkTool.pen || InkTool.highlighter:
        _mode = _Mode.draw;
        _points
          ..clear()
          ..add(_point(at, e));
      case InkTool.eraser:
        _mode = _Mode.erase;
        _gesture++;
        _eraser = at;
        _erase(at, at);
      case InkTool.lasso:
        _mode = _Mode.lasso;
        _lasso
          ..clear()
          ..add(at);
    }
    _live.ping();
  }

  InkPoint _point(Offset at, PointerEvent e) {
    final page = _page!;
    final stylus = e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus;
    return InkPoint(
      at.dx.round().clamp(0, page.w),
      at.dy.round().clamp(0, page.h),
      stylus ? pressureOf(e.pressure, e.pressureMin, e.pressureMax) : 0,
    );
  }

  void _erase(Offset from, Offset to) {
    final page = _page!, radius = _eraserPx / scale;
    final hit = {
      for (final s in page.strokes)
        if (strokeCrossed(s, from, to, radius)) s.id,
    };
    if (hit.isNotEmpty) widget.onErase(page, hit, _gesture);
  }

  void _move(PointerMoveEvent e) {
    if (e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus) {
      _stylusSeen = DateTime.now();
    }
    if (_touches.containsKey(e.pointer)) _touches[e.pointer] = e.localPosition;
    switch (_mode) {
      case _Mode.pinch:
        if (_touches.length < 2) return;
        final points = _touches.values.take(2).toList();
        final focus = (points[0] + points[1]) / 2;
        _zoom = (_pinchZoom * (points[0] - points[1]).distance / _pinchDistance).clamp(_minZoom, _maxZoom);
        _offset = focus - _pinchUnits * scale;
        _clamp();
        _view.ping();
        _live.ping();
      case _Mode.pan when e.pointer == _pointer:
        _offset += e.localPosition - _panLast;
        _panLast = e.localPosition;
        _clamp();
        _view.ping();
        _live.ping();
      case _Mode.draw when e.pointer == _pointer:
        final index = widget.pages.indexOf(_page!);
        if (index < 0) return;
        final at = _inPage(e.localPosition, index), last = _points.last;
        if ((at - last.offset).distance * scale < 1.2) return;
        _points.add(_point(at, e));
        _live.ping();
      case _Mode.erase when e.pointer == _pointer:
        final index = widget.pages.indexOf(_page!);
        if (index < 0) return;
        final at = _inPage(e.localPosition, index);
        _erase(_eraser!, at);
        _eraser = at;
        _live.ping();
      case _Mode.lasso when e.pointer == _pointer:
        final index = widget.pages.indexOf(_page!);
        if (index < 0) return;
        final at = _inPage(e.localPosition, index);
        if ((at - _lasso.last).distance * scale < 3) return;
        _lasso.add(at);
        _live.ping();
      case _Mode.move when e.pointer == _pointer:
        _moveBy = _units(e.localPosition) - _moveFrom!;
        _live.ping();
      default:
    }
  }

  void _up(PointerEvent e) {
    _stylusDown.remove(e.pointer);
    if (e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus) {
      _stylusSeen = DateTime.now();
    }
    final wasTouch = _touches.remove(e.pointer) != null;
    if (_mode == _Mode.pinch) {
      if (_touches.isEmpty) {
        _mode = null;
      } else if (wasTouch) {
        final rest = _touches.entries.first;
        _mode = _Mode.pan;
        _pointer = rest.key;
        _panLast = rest.value;
      }
      return;
    }
    if (e.pointer != _pointer) return;
    final cancelled = e is PointerCancelEvent;
    final page = _page;
    switch (_mode) {
      case _Mode.draw when !cancelled && page != null:
        final tool = _liveTool == InkTool.highlighter ? highlighter : pen;
        widget.onStroke(
          page,
          InkStroke(
            tool: tool,
            color: widget.color,
            width: tool == highlighter ? math.max(widget.width, 60) : widget.width,
            points: [..._points],
          ),
        );
      case _Mode.lasso when !cancelled && page != null:
        final polygon = [..._lasso];
        widget.onSelect(page, {
          for (final s in page.strokes)
            if (strokeInLasso(s, polygon)) s.id,
        });
      case _Mode.move when !cancelled:
        final dx = _moveBy.dx.round(), dy = _moveBy.dy.round();
        if (dx != 0 || dy != 0) widget.onMoveSelection(dx, dy);
      default:
    }
    _reset();
  }

  void _cancel() => _reset();

  void _reset() {
    _mode = null;
    _pointer = null;
    _page = null;
    _points.clear();
    _lasso.clear();
    _eraser = null;
    _moveFrom = null;
    _moveBy = Offset.zero;
    _live.ping();
  }

  void _hover(PointerHoverEvent e) {
    if (e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus) {
      _stylusSeen = DateTime.now();
    }
  }

  void _signal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed) {
      zoomBy(e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1, e.localPosition);
    } else {
      _offset -= keys.isShiftPressed ? Offset(e.scrollDelta.dy, 0) : e.scrollDelta;
      _clamp();
      _view.ping();
      _live.ping();
    }
  }

  void _panZoomStart(PointerPanZoomStartEvent e) => _panZoomBase = _zoom;

  void _panZoomUpdate(PointerPanZoomUpdateEvent e) {
    final focus = e.localPosition, units = _units(focus);
    _zoom = (_panZoomBase * e.scale).clamp(_minZoom, _maxZoom);
    _offset = focus - units * scale + e.localPanDelta;
    _clamp();
    _view.ping();
    _live.ping();
  }

  ui.Picture _pictureFor(InkPage page) {
    final selection = widget.selection;
    final hidden = selection != null && selection.pageId == page.id ? selection.ids : null;
    final known = _pictures[page.id];
    if (known != null && identical(known.$1, page.strokes) && identical(known.$2, hidden)) return known.$3;
    known?.$3.dispose();
    final picture = recordStrokes(hidden == null ? page.strokes : page.strokes.where((s) => !hidden.contains(s.id)));
    _pictures[page.id] = (page.strokes, hidden, picture);
    return picture;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      if (size != _size) {
        _size = size;
        if (!_placed) {
          _place();
        }
        _clamp();
      }
      final c = Theme.of(context).colorScheme;
      final dpr = MediaQuery.devicePixelRatioOf(context);
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        onPointerHover: _hover,
        onPointerSignal: _signal,
        onPointerPanZoomStart: _panZoomStart,
        onPointerPanZoomUpdate: _panZoomUpdate,
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: _PagesPainter(this, _view, dpr, c.outlineVariant, Theme.of(context).textTheme.bodyMedium),
                ),
              ),
              RepaintBoundary(child: CustomPaint(painter: _LivePainter(this, _live, c.primary))),
            ],
          ),
        ),
      );
    },
  );
}

class _Tick extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _PagesPainter extends CustomPainter {
  _PagesPainter(this.s, Listenable repaint, this.dpr, this.edge, this.text) : super(repaint: repaint);
  final InkSurfaceState s;
  final double dpr;
  final Color edge;
  final TextStyle? text;

  @override
  void paint(Canvas canvas, Size size) {
    final k = s.scale, view = Offset.zero & size;
    for (final (i, page) in s.widget.pages.indexed) {
      if (i >= s._rects.length) break;
      final rect = s._rects[i],
          screen = Rect.fromLTWH(
            s._offset.dx + rect.left * k,
            s._offset.dy + rect.top * k,
            rect.width * k,
            rect.height * k,
          );
      if (!screen.overlaps(view)) continue;
      canvas.drawRect(screen.inflate(1), Paint()..color = edge);
      ui.Image? pdf;
      String? waiting;
      if (page.pdfFile case final file?) {
        pdf = s.widget.images.image(file, page.pdfPage, (screen.width * dpr).round());
        if (pdf == null) {
          waiting = switch (s.widget.images.state(file)) {
            FileState.offline => 'PDF not on this device yet',
            FileState.missing => 'This PDF hasn\'t been uploaded from your other device yet',
            _ => 'Downloading PDF…',
          };
        }
      }
      canvas
        ..save()
        ..clipRect(screen)
        ..translate(screen.left, screen.top)
        ..scale(k);
      paintBackground(canvas, page, pdf: pdf);
      canvas.drawPicture(s._pictureFor(page));
      canvas.restore();
      if (waiting != null) {
        final painter = TextPainter(
          text: TextSpan(
            text: waiting,
            style: text?.copyWith(color: const Color(0xFF66625B)),
          ),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: math.max(40, screen.width - 32));
        painter.paint(canvas, screen.topCenter + Offset(-painter.width / 2, math.min(48, screen.height / 3)));
        painter.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_PagesPainter old) => true;
}

class _LivePainter extends CustomPainter {
  _LivePainter(this.s, Listenable repaint, this.accent) : super(repaint: repaint);
  final InkSurfaceState s;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final k = s.scale;
    void inPage(String id, void Function() draw) {
      final index = s.widget.pages.indexWhere((p) => p.id == id);
      if (index < 0 || index >= s._rects.length) return;
      canvas
        ..save()
        ..translate(s._offset.dx, s._offset.dy)
        ..scale(k)
        ..translate(s._rects[index].left, s._rects[index].top);
      draw();
      canvas.restore();
    }

    if (s.widget.selection case final selection?) {
      inPage(selection.pageId, () {
        final page = s.widget.pages.firstWhere((p) => p.id == selection.pageId);
        final chosen = page.strokes.where((st) => selection.ids.contains(st.id)).toList();
        if (chosen.isEmpty) return;
        canvas.translate(s._moveBy.dx, s._moveBy.dy);
        for (final st in chosen) {
          paintStroke(canvas, st, color: accent.withValues(alpha: 0.25));
        }
        paintStrokes(canvas, chosen);
        final box = contentBounds(chosen).inflate(12 / k);
        canvas.drawRect(
          box,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5 / k
            ..color = accent,
        );
      });
    }
    final page = s._page;
    if (page == null) return;
    switch (s._mode) {
      case _Mode.draw when s._points.isNotEmpty:
        final tool = s._liveTool == InkTool.highlighter ? highlighter : pen;
        inPage(
          page.id,
          () => paintStroke(
            canvas,
            InkStroke(
              id: '',
              tool: tool,
              color: s.widget.color,
              width: tool == highlighter ? math.max(s.widget.width, 60) : s.widget.width,
              points: s._points,
            ),
          ),
        );
      case _Mode.lasso when s._lasso.length > 1:
        inPage(page.id, () {
          final path = Path()..addPolygon(s._lasso, true);
          canvas
            ..drawPath(path, Paint()..color = accent.withValues(alpha: 0.08))
            ..drawPath(
              path,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5 / k
                ..color = accent,
            );
        });
      case _Mode.erase when s._eraser != null:
        inPage(
          page.id,
          () => canvas.drawCircle(
            s._eraser!,
            InkSurfaceState._eraserPx / k,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5 / k
              ..color = accent,
          ),
        );
      default:
    }
  }

  @override
  bool shouldRepaint(_LivePainter old) => true;
}
