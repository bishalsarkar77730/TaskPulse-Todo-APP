import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'glass.dart';
import 'refresh.dart';

export 'glass.dart';

const pagePadding = EdgeInsets.fromLTRB(Space.page, 8, Space.page, 96);

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.padding = pagePadding, this.maxWidth = 720, this.bar});
  final List<Widget> children;
  final EdgeInsets padding;
  final double maxWidth;
  final GlassAppBar? bar;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final side = ((size.maxWidth - maxWidth) / 2).clamp(0.0, double.infinity);
      final insets = MediaQuery.paddingOf(context);
      final top = bar == null ? insets.top : 0.0;
      return PullToRefresh(
        edgeOffset: bar == null ? insets.top : GlassSliverBar.collapsedHeight(context, bar!),
        child: LazyList(
          header: bar == null ? null : GlassSliverBar(bar!),
          padding: padding + EdgeInsets.fromLTRB(side, top, side, insets.bottom),
          children: children,
        ),
      );
    },
  );
}

class LazyList extends StatelessWidget {
  const LazyList({super.key, required this.children, this.padding = EdgeInsets.zero, this.header});
  final List<Widget> children;
  final EdgeInsets padding;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final slivers = <Widget>[];
    var boxes = <Widget>[], count = 0;
    void addBoxes() {
      if (boxes.isEmpty) return;
      slivers.add(SliverList(delegate: SliverChildListDelegate(boxes, semanticIndexOffset: count)));
      count += boxes.length;
      boxes = [];
    }

    for (final child in children) {
      if (child is LazyRows) {
        addBoxes();
        slivers.add(child._sliver(context, count));
        count += child.count;
      } else {
        boxes.add(child);
      }
    }
    addBoxes();
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      semanticChildCount: count,
      slivers: [
        ?header,
        for (final (i, sliver) in slivers.indexed)
          SliverPadding(
            padding: padding.copyWith(
              top: i == 0 ? padding.top : 0,
              bottom: i == slivers.length - 1 ? padding.bottom : 0,
            ),
            sliver: sliver,
          ),
      ],
    );
  }
}

class LazyRows extends StatelessWidget {
  const LazyRows({
    super.key,
    required this.count,
    required this.row,
    this.keyOf,
    this.card = true,
    this.padding = EdgeInsets.zero,
  });
  final int count;
  final Widget Function(BuildContext context, int index) row;
  final Key Function(int index)? keyOf;
  final bool card;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => _sliver(context, 0);

  Widget _sliver(BuildContext context, int offset) {
    late final places = {for (var i = 0; i < count; i++) keyOf!(i): i};
    final rows = SliverList(
      delegate: SliverChildBuilderDelegate(
        childCount: count,
        semanticIndexOffset: offset,
        findChildIndexCallback: keyOf == null ? null : (key) => places[key],
        (context, i) {
          final child = card ? _cardRow(context, i) : row(context, i);
          return keyOf == null ? child : KeyedSubtree(key: keyOf!(i), child: child);
        },
      ),
    );
    if (!card) return SliverPadding(padding: padding, sliver: rows);
    final theme = Theme.of(context).cardTheme;
    return SliverPadding(
      padding: padding,
      sliver: DecoratedSliver(
        decoration: ShapeDecoration(color: theme.color, shape: theme.shape!),
        sliver: DecoratedSliver(
          position: DecorationPosition.foreground,
          decoration: ShapeDecoration(shape: theme.shape!),
          sliver: rows,
        ),
      ),
    );
  }

  Widget _cardRow(BuildContext context, int i) => Material(
    type: MaterialType.transparency,
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.vertical(
      top: i == 0 ? cardRadius : Radius.zero,
      bottom: i == count - 1 ? cardRadius : Radius.zero,
    ),
    child: Column(children: [if (i > 0) const Divider(), row(context, i)]),
  );
}

typedef SectionHeader = SectionTitle;

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 10, left: 2),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Semantics(header: true, child: Text(text, style: context.text.titleMedium?.copyWith(fontSize: 16))),
          ?trailing,
        ],
      ),
    ),
  );
}

class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        for (final (i, child) in children.indexed) ...[if (i > 0) const Divider(), child],
      ],
    ),
  );
}

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.hint,
    this.color,
    this.delta,
    this.deltaTone = Tone.neutral,
    this.trend,
  });
  final String label, value;
  final String? hint, delta;
  final Color? color;
  final Tone deltaTone;
  final List<double>? trend;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: context.text.labelMedium?.copyWith(color: context.colors.faint)),
          const SizedBox(height: 6),
          Row(
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: context.text.headlineMedium?.copyWith(fontSize: 24, letterSpacing: -0.6, color: color),
                  ),
                ),
              ),
              if (delta != null) ...[const SizedBox(width: 8), Tag(delta!, tone: deltaTone)],
            ],
          ),
          if (hint != null) ...[
            const SizedBox(height: 4),
            Text(hint!, style: context.text.bodySmall?.copyWith(color: context.colors.faint)),
          ],
          if (trend case final points? when points.length > 1) ...[
            const SizedBox(height: 10),
            ExcludeSemantics(
              child: CustomPaint(
                size: const Size(double.infinity, 28),
                painter: Sparkline(points, context.colors.accent),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class Sparkline extends CustomPainter {
  const Sparkline(this.points, this.color);
  final List<double> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final low = points.reduce((a, b) => a < b ? a : b), high = points.reduce((a, b) => a > b ? a : b);
    final span = high - low == 0 ? 1 : high - low;
    final path = Path();
    for (final (i, v) in points.indexed) {
      final x = size.width * i / (points.length - 1), y = size.height - 2 - (size.height - 4) * (v - low) / span;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(Sparkline old) => old.color != color || old.points != points;
}

class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children, this.minWidth = 150});
  final List<Widget> children;
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final columns = (size.maxWidth / minWidth).floor().clamp(1, children.isEmpty ? 1 : children.length);
      return Column(
        spacing: 10,
        children: [
          for (var i = 0; i < children.length; i += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  for (var j = i; j < i + columns; j++)
                    Expanded(child: j < children.length ? children[j] : const SizedBox()),
                ],
              ),
            ),
        ],
      );
    },
  );
}

enum Tone { neutral, positive, warning, negative, info }

({Color fg, Color bg}) toneColors(AppColors c, Tone tone) => switch (tone) {
  Tone.neutral => (fg: c.text2, bg: c.fill),
  Tone.positive => (fg: c.positive, bg: c.positiveSoft),
  Tone.warning => (fg: c.warning, bg: c.warningSoft),
  Tone.negative => (fg: c.negative, bg: c.negativeSoft),
  Tone.info => (fg: c.info, bg: c.infoSoft),
};

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.tone = Tone.neutral, this.icon});
  final String text;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = toneColors(context.colors, tone);
    final label = Text(
      text,
      style: context.text.labelMedium?.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: colors.fg),
    );
    return Container(
      padding: EdgeInsets.fromLTRB(icon == null ? 9 : 7, 3, 9, 3),
      decoration: BoxDecoration(color: colors.bg, borderRadius: BorderRadius.circular(Radii.pill)),
      child: icon == null
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Icon(icon, size: 13, color: colors.fg),
                Flexible(child: label),
              ],
            ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title, message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 48),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.accentSoft,
              border: Border.all(color: c.accent.withValues(alpha: .18)),
            ),
            child: Icon(icon, size: 28, color: c.accentText),
          ),
          const SizedBox(height: 18),
          Text(title, style: context.text.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(
              message,
              style: context.text.bodyMedium?.copyWith(color: c.text2),
              textAlign: TextAlign.center,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
  }
}

class Field extends StatelessWidget {
  const Field(this.label, {super.key, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.text.labelMedium?.copyWith(color: context.colors.text2)),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

Future<T?> showFormSheet<T>(
  BuildContext context, {
  required String title,
  required List<Widget> Function(BuildContext context) builder,
}) => showGlassSheet<T>(
  context,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.page, 4, Space.page, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: context.text.titleLarge),
          const SizedBox(height: 18),
          ...builder(context),
        ],
      ),
    ),
  ),
);

const _sheetRadius = BorderRadius.vertical(top: Radius.circular(Radii.sheet));

Future<T?> showGlassSheet<T>(BuildContext context, {required WidgetBuilder builder}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  backgroundColor: Colors.transparent,
  elevation: 0,
  shape: const RoundedRectangleBorder(borderRadius: _sheetRadius),
  clipBehavior: Clip.antiAlias,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (context) => GlassSurface(
    level: Glass.raised,
    blur: true,
    radius: _sheetRadius,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(top: 10, bottom: 14),
            decoration: BoxDecoration(color: context.colors.strokeStrong, borderRadius: BorderRadius.circular(2)),
          ),
        ),
        Flexible(child: builder(context)),
      ],
    ),
  ),
);

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = false,
}) async {
  final result = await showGlassDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: destructive ? TextButton.styleFrom(foregroundColor: context.colors.negative) : null,
          child: Text(action),
        ),
      ],
    ),
  );
  return result ?? false;
}

void notify(BuildContext context, String message, {String? action, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: glassSigma, sigmaY: glassSigma),
              child: const SizedBox.shrink(),
            ),
            Expanded(child: Text(message)),
          ],
        ),
        persist: false,
        action: action == null ? null : SnackBarAction(label: action, onPressed: onAction!),
      ),
    );
}
