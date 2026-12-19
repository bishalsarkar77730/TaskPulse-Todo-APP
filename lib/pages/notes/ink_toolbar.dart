import 'package:flutter/material.dart';

import '../../controllers/ink.dart';
import '../../core/theme.dart';
import '../../widgets/widgets.dart';
import 'ink_paint.dart';
import 'ink_surface.dart';

typedef BoardPages = ({int index, int count, VoidCallback onPrevious, VoidCallback onNext, VoidCallback onAdd});

class InkToolbar extends StatelessWidget {
  const InkToolbar({
    super.key,
    required this.tool,
    required this.color,
    required this.onTool,
    required this.onPenSettings,
    this.onPaste,
    this.selected = 0,
    this.onDelete,
    this.onCopy,
    this.onRecolour,
    this.onDone,
    this.board,
  });

  final InkTool tool;
  final String color;
  final ValueChanged<InkTool> onTool;
  final VoidCallback onPenSettings;
  final VoidCallback? onPaste;
  final int selected;
  final VoidCallback? onDelete, onCopy, onRecolour, onDone;
  final BoardPages? board;

  static const _size = 48.0, _inset = 5.0, _rule = 17.0, _gap = 8.0;
  static const space = _size + 2 * _inset + 14;

  static Color paletteColor(AppColors c) => c.isDark ? const Color(0xF2202227) : const Color(0xF7FFFFFF);

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 0, 10, bottom + 14),
      child: LayoutBuilder(
        builder: (context, size) {
          final label = context.text.labelLarge?.copyWith(color: context.colors.text2);
          double span(List<Widget> items) =>
              items.fold(2 * _inset, (w, item) => w + (item is _Label ? item.width(context) : _size));
          final room = size.maxWidth;
          if (selected > 0) {
            final items = _selectionButtons(context, label);
            return _palette(context, [items], scroll: span(items) > room);
          }
          final tools = _buttons(context), pages = board == null ? null : _pageButtons(context, label);
          if (pages == null) return _palette(context, [tools], scroll: span(tools) > room);
          if (span(tools) + span(pages) - 2 * _inset + _rule <= room) return _palette(context, [tools, pages]);
          if (span(tools) <= room && span(pages) <= room) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              spacing: _gap,
              children: [
                _palette(context, [pages]),
                _palette(context, [tools]),
              ],
            );
          }
          return _palette(context, [tools, pages], scroll: true);
        },
      ),
    );
  }

  Widget _palette(BuildContext context, List<List<Widget>> groups, {bool scroll = false}) {
    const radius = BorderRadius.all(Radius.circular(_size / 2 + _inset));
    final items = [
      for (final (i, group) in groups.indexed) ...[if (i > 0) const _Rule(), ...group],
    ];
    return RepaintBoundary(
      child: Center(
        child: GlassSurface(
          level: Glass.raised,
          color: paletteColor(context.colors),
          shadow: true,
          radius: radius,
          child: SizedBox(
            height: _size + 2 * _inset,
            child: scroll
                ? ClipRRect(
                    borderRadius: radius,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.all(_inset),
                      children: items,
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(_inset),
                    child: Row(mainAxisSize: MainAxisSize.min, children: items),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _button(BuildContext context, IconData icon, String tooltip, VoidCallback? onPressed, {bool on = false}) {
    final c = context.colors;
    return SizedBox.square(
      dimension: _size,
      child: IconButton(
        tooltip: tooltip,
        isSelected: on,
        icon: Icon(icon, size: 22),
        style: IconButton.styleFrom(
          foregroundColor: on ? c.accentText : c.text2,
          backgroundColor: on ? c.accentSoft : null,
          disabledForegroundColor: c.disabled,
          shape: const CircleBorder(),
        ),
        onPressed: onPressed,
      ),
    );
  }

  List<Widget> _buttons(BuildContext context) {
    final c = context.colors;
    Widget toolButton(InkTool value, IconData icon, String tooltip) =>
        _button(context, icon, tooltip, () => onTool(value), on: tool == value);
    return [
      toolButton(InkTool.pen, Icons.edit_outlined, 'Pen'),
      toolButton(InkTool.highlighter, Icons.border_color_outlined, 'Highlighter'),
      toolButton(InkTool.eraser, Icons.auto_fix_normal_outlined, 'Eraser'),
      toolButton(InkTool.lasso, Icons.gesture, 'Lasso select'),
      SizedBox.square(
        dimension: _size,
        child: IconButton(
          tooltip: 'Colour and width',
          onPressed: onPenSettings,
          icon: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: colorOf(color),
              shape: BoxShape.circle,
              border: Border.all(color: c.isDark ? const Color(0x59FFFFFF) : const Color(0x2914161C)),
              boxShadow: [
                BoxShadow(color: c.strokeStrong, spreadRadius: 4),
                BoxShadow(color: paletteColor(c), spreadRadius: 3),
              ],
            ),
          ),
        ),
      ),
      if (onPaste != null) _button(context, Icons.content_paste, 'Paste', onPaste),
    ];
  }

  List<Widget> _pageButtons(BuildContext context, TextStyle? label) {
    final board = this.board!;
    return [
      _button(context, Icons.chevron_left, 'Previous page', board.index > 0 ? board.onPrevious : null),
      _Label('${board.index + 1}/${board.count}', style: label),
      _button(context, Icons.chevron_right, 'Next page', board.index < board.count - 1 ? board.onNext : null),
      _button(context, Icons.add, 'Add page', board.onAdd),
    ];
  }

  List<Widget> _selectionButtons(BuildContext context, TextStyle? label) => [
    _Label('$selected selected', style: label?.copyWith(color: context.colors.accentText)),
    _button(context, Icons.delete_outline, 'Delete selection', onDelete),
    _button(context, Icons.copy, 'Copy selection', onCopy),
    _button(context, Icons.palette_outlined, 'Change colour', onRecolour),
    _button(context, Icons.check, 'Done', onDone),
  ];
}

class _Label extends StatelessWidget {
  const _Label(this.text, {required this.style});
  final String text;
  final TextStyle? style;

  static const _pad = 10.0;

  double width(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width + 2 * _pad;
    painter.dispose();
    return width.ceilToDouble();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: _pad),
    child: Center(child: Text(text, maxLines: 1, softWrap: false, style: style)),
  );
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 26,
    margin: const EdgeInsets.symmetric(horizontal: 8),
    color: context.colors.strokeStrong,
  );
}

class PenSettings extends StatefulWidget {
  const PenSettings({super.key, required this.color, required this.width, required this.min, required this.max});
  final String color;
  final int width, min, max;

  @override
  State<PenSettings> createState() => _PenSettingsState();
}

class _PenSettingsState extends State<PenSettings> {
  late String _color = widget.color;
  late double _width = widget.width.toDouble();

  @override
  Widget build(BuildContext context) {
    final c = context.colors, marker = widget.min >= 60;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColourGrid(selected: _color, onPick: (c) => setState(() => _color = c)),
        const SizedBox(height: Space.xl),
        Container(
          height: 64,
          decoration: BoxDecoration(
            color: paperColor,
            borderRadius: BorderRadius.circular(Radii.control),
            border: Border.all(color: c.stroke),
          ),
          child: ExcludeSemantics(
            child: CustomPaint(
              painter: _Preview(
                colorOf(_color, opacity: marker ? highlighterAlpha : 1),
                (_width / 10).clamp(1.0, 40.0) * 1.4,
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.lg),
        Text('Width ${(_width / 10).toStringAsFixed(1)} pt', style: context.text.labelMedium?.copyWith(color: c.text2)),
        Slider(
          value: _width.clamp(widget.min.toDouble(), widget.max.toDouble()),
          min: widget.min.toDouble(),
          max: widget.max.toDouble(),
          label: (_width / 10).toStringAsFixed(1),
          onChanged: (v) => setState(() => _width = v),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () => Navigator.pop(context, (color: _color, width: _width.round())),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _Preview extends CustomPainter {
  const _Preview(this.color, this.width);
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height, w = size.width;
    final path = Path()
      ..moveTo(w * .12, h * .62)
      ..cubicTo(w * .3, h * .1, w * .42, h * .95, w * .58, h * .5)
      ..cubicTo(w * .7, h * .18, w * .78, h * .7, w * .88, h * .4);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Preview old) => old.color != color || old.width != width;
}

class ColourGrid extends StatelessWidget {
  const ColourGrid({super.key, required this.selected, required this.onPick});
  final String selected;
  final ValueChanged<String> onPick;

  static const _names = [
    'Black',
    'Dark grey',
    'Grey',
    'White',
    'Red',
    'Orange',
    'Amber',
    'Yellow',
    'Green',
    'Light green',
    'Teal',
    'Cyan',
    'Blue',
    'Indigo',
    'Purple',
    'Pink',
  ];

  static const _gap = 6.0, _least = 40.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final columns = (size.maxWidth - 7 * _gap) / 8 >= _least ? 8 : 4;
      final cell = ((size.maxWidth - (columns - 1) * _gap) / columns).floorToDouble().clamp(_least, 56.0);
      return Column(
        spacing: _gap,
        children: [
          for (var row = 0; row < inkPalette.length; row += columns)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = row; i < row + columns && i < inkPalette.length; i++)
                  _swatch(context, i, inkPalette[i], cell),
              ],
            ),
        ],
      );
    },
  );

  Widget _swatch(BuildContext context, int i, String hex, double cell) {
    final c = context.colors, on = hex == selected, dot = (cell - 10).clamp(28.0, 38.0);
    return Semantics(
      label: _names[i],
      selected: on,
      button: true,
      child: Tooltip(
        message: _names[i],
        child: InkResponse(
          radius: cell / 2,
          onTap: () => onPick(hex),
          child: SizedBox.square(
            dimension: cell,
            child: Center(
              child: Container(
                width: dot,
                height: dot,
                decoration: BoxDecoration(
                  color: colorOf(hex),
                  shape: BoxShape.circle,
                  border: Border.all(color: c.isDark ? const Color(0x40FFFFFF) : const Color(0x2914161C)),
                  boxShadow: on
                      ? [
                          BoxShadow(color: c.accent, spreadRadius: 4.5),
                          BoxShadow(color: c.glass3.withValues(alpha: 1), spreadRadius: 2),
                        ]
                      : null,
                ),
                child: on
                    ? Icon(
                        Icons.check,
                        size: 18,
                        color: hex == '#FFFFFF' || hex == '#FACC15' ? Colors.black : Colors.white,
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
