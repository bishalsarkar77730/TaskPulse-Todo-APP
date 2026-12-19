import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/theme.dart';

enum Glass { panel, card, raised }

const glassSigma = 24.0;

Color glassFill(AppColors c, Glass level) => switch (level) {
  Glass.panel => c.glass1,
  Glass.card => c.glass2,
  Glass.raised => c.glass3,
};

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.level = Glass.card,
    this.blur = false,
    this.radius = const BorderRadius.all(cardRadius),
    this.padding,
    this.stroke = true,
    this.highlight = true,
    this.shadow = false,
    this.color,
    this.border,
  });
  final Widget child;
  final Glass level;
  final bool blur, stroke, highlight, shadow;
  final BorderRadius radius;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final BoxBorder? border;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final inner = Material(
      type: MaterialType.transparency,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? glassFill(c, level),
        borderRadius: radius,
        border: border ?? (stroke ? Border.all(color: level == Glass.raised ? c.strokeStrong : c.stroke) : null),
      ),
      child: highlight ? CustomPaint(foregroundPainter: _Rim(radius, c.highlight), child: inner) : inner,
    );
    if (blur) {
      body = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: glassSigma, sigmaY: glassSigma, tileMode: TileMode.mirror),
          child: body,
        ),
      );
    }
    if (shadow) body = CustomPaint(painter: _OuterShadow(radius, c.shadow), child: body);
    return blur ? RepaintBoundary(child: body) : body;
  }
}

class _Rim extends CustomPainter {
  const _Rim(this.radius, this.color);
  final BorderRadius radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = radius.toRRect(rect).deflate(.5);
    final fade = (radius.topLeft.y + 2).clamp(6.0, 28.0);
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, fade));
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, fade)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Rim old) => old.color != color || old.radius != radius;
}

class _OuterShadow extends CustomPainter {
  const _OuterShadow(this.radius, this.color);
  final BorderRadius radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = radius.toRRect(Offset.zero & size);
    canvas.save();
    canvas.clipPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect((Offset.zero & size).inflate(60)),
        Path()..addRRect(rrect),
      ),
    );
    canvas.drawRRect(
      rrect.shift(const Offset(0, 8)),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadow old) => old.color != color || old.radius != radius;
}

class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.title,
    this.action,
    this.tint,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final String? title;
  final Widget? action;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final content = title == null
        ? child
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(header: true, child: Text(title!, style: context.text.titleMedium)),
                  ),
                  ?action,
                ],
              ),
              const SizedBox(height: Space.md),
              child,
            ],
          );
    return Card(
      color: tint,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: content),
      ),
    );
  }
}

class GlassAppBar extends StatefulWidget implements PreferredSizeWidget {
  const GlassAppBar({
    super.key,
    this.title,
    this.actions,
    this.leading,
    this.bottom,
    this.automaticallyImplyLeading = true,
    this.titleSpacing,
    this.backgroundColor,
    this.large = true,
  });
  final Widget? title, leading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool automaticallyImplyLeading, large;
  final double? titleSpacing;
  final Color? backgroundColor;

  static const compactHeight = kToolbarHeight, largeHeight = 64.0;

  static bool roomForLarge(BuildContext context) =>
      MediaQuery.sizeOf(context).height >= 560 && MediaQuery.textScalerOf(context).scale(10) <= 13.0;

  double get _toolbar => large ? largeHeight : compactHeight;

  @override
  Size get preferredSize => Size.fromHeight(_toolbar + (bottom?.preferredSize.height ?? 0));

  @override
  State<GlassAppBar> createState() => _GlassAppBarState();
}

class _GlassAppBarState extends State<GlassAppBar> {
  ScrollNotificationObserverState? _observer;
  bool _under = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observer?.removeListener(_scrolled);
    _observer = ScrollNotificationObserver.maybeOf(context);
    _observer?.addListener(_scrolled);
  }

  @override
  void dispose() {
    _observer?.removeListener(_scrolled);
    super.dispose();
  }

  void _scrolled(ScrollNotification notification) {
    if (notification is! ScrollUpdateNotification || !defaultScrollNotificationPredicate(notification)) return;
    final m = notification.metrics;
    final under = switch (m.axisDirection) {
      AxisDirection.down => m.extentBefore > 2,
      AxisDirection.up => m.extentAfter > 2,
      _ => _under,
    };
    if (under != _under && mounted) setState(() => _under = under);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final solid = widget.backgroundColor;
    final glass = solid == null && (_under || widget.bottom != null);
    final blur = glass && (Scaffold.maybeOf(context)?.widget.extendBodyBehindAppBar ?? false);
    final big = widget.large && !_under && GlassAppBar.roomForLarge(context);
    final duration = Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 180);
    final titleStyle = big
        ? context.text.headlineMedium!.copyWith(fontSize: 26, letterSpacing: -0.5)
        : context.text.titleMedium!;
    final bar = AppBar(
      backgroundColor: solid ?? Colors.transparent,
      toolbarHeight: widget._toolbar,
      leading: widget.leading,
      automaticallyImplyLeading: widget.automaticallyImplyLeading,
      titleSpacing: widget.titleSpacing ?? (widget.leading == null && !_canPop(context) ? Space.page : 4),
      actions: widget.actions,
      bottom: widget.bottom,
      title: widget.title == null
          ? null
          : AnimatedDefaultTextStyle(
              style: titleStyle,
              duration: duration,
              curve: Curves.easeOutCubic,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: widget.title!,
            ),
    );
    if (solid != null) return bar;
    final tint = AnimatedOpacity(
      opacity: glass ? 1 : 0,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: blur ? c.glass1 : c.glass3,
          border: Border(bottom: BorderSide(color: c.stroke)),
        ),
      ),
    );
    return RepaintBoundary(
      child: Stack(
        children: [
          Positioned.fill(
            child: blur
                ? ClipRect(
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: glassSigma, sigmaY: glassSigma, tileMode: TileMode.mirror),
                      child: tint,
                    ),
                  )
                : tint,
          ),
          bar,
        ],
      ),
    );
  }

  static bool _canPop(BuildContext context) => ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
}

class GlassSliverBar extends StatelessWidget {
  const GlassSliverBar(this.bar, {super.key});
  final GlassAppBar bar;

  static const largeRow = 54.0;

  static double collapsedHeight(BuildContext context, GlassAppBar bar) =>
      MediaQuery.paddingOf(context).top + kToolbarHeight + (bar.bottom?.preferredSize.height ?? 0);

  @override
  Widget build(BuildContext context) => SliverPersistentHeader(
    pinned: true,
    delegate: _BarDelegate(
      bar: bar,
      large: bar.large && bar.title != null && GlassAppBar.roomForLarge(context),
      collapsed: collapsedHeight(context, bar),
      colors: context.colors,
      text: context.text,
    ),
  );
}

class _BarDelegate extends SliverPersistentHeaderDelegate {
  _BarDelegate({
    required this.bar,
    required this.large,
    required this.collapsed,
    required this.colors,
    required this.text,
  });
  final GlassAppBar bar;
  final bool large;
  final double collapsed;
  final AppColors colors;
  final TextTheme text;

  double get _range => large ? GlassSliverBar.largeRow : 0;

  @override
  double get minExtent => collapsed;

  @override
  double get maxExtent => collapsed + _range;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final c = colors, range = _range;
    final t = range == 0 ? 1.0 : (shrinkOffset / range).clamp(0.0, 1.0);
    final glass = shrinkOffset > range + .5;
    final small = range == 0 || t >= .7;
    final title = bar.title;
    final bg = DecoratedBox(
      decoration: BoxDecoration(
        color: c.glass1,
        border: Border(bottom: BorderSide(color: c.stroke)),
      ),
    );
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (glass)
            Positioned.fill(
              child: ClipRect(
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: glassSigma, sigmaY: glassSigma, tileMode: TileMode.mirror),
                  child: bg,
                ),
              ),
            ),
          Column(
            children: [
              AppBar(
                backgroundColor: Colors.transparent,
                toolbarHeight: kToolbarHeight,
                leading: bar.leading,
                automaticallyImplyLeading: bar.automaticallyImplyLeading,
                titleSpacing: bar.titleSpacing,
                actions: bar.actions,
                bottom: bar.bottom,
                title: small && title != null
                    ? Opacity(opacity: range == 0 ? 1 : ((t - .7) / .3).clamp(0.0, 1.0), child: title)
                    : null,
              ),
              if (range > 0)
                Expanded(
                  child: ClipRect(
                    child: small || title == null
                        ? const SizedBox.expand()
                        : Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, 6),
                              child: Opacity(
                                opacity: (1 - t / .7).clamp(0.0, 1.0),
                                child: Semantics(
                                  header: true,
                                  child: DefaultTextStyle(
                                    style: text.displaySmall!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    child: title,
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_BarDelegate old) =>
      old.bar != bar || old.large != large || old.collapsed != collapsed || old.colors != colors || old.text != text;
}

class GlassNavigationBar extends StatelessWidget {
  const GlassNavigationBar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, bottom + 10),
      child: GlassSurface(
        level: Glass.raised,
        blur: true,
        shadow: true,
        radius: const BorderRadius.all(Radius.circular(26)),
        child: MediaQuery.removePadding(context: context, removeBottom: true, child: child),
      ),
    );
  }
}

class GlassBehind extends SingleChildRenderObjectWidget {
  const GlassBehind({super.key, required super.child, this.sigma = glassSigma});
  final double sigma;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderGlassBehind(sigma);

  @override
  void updateRenderObject(BuildContext context, RenderGlassBehind renderObject) => renderObject.sigma = sigma;
}

class RenderGlassBehind extends RenderProxyBox {
  RenderGlassBehind(this._sigma);
  double _sigma;
  final _clip = LayerHandle<ClipPathLayer>();
  final _filter = LayerHandle<BackdropFilterLayer>();

  set sigma(double value) {
    if (value == _sigma) return;
    _sigma = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  static RenderPhysicalShape? _find(RenderObject node) {
    RenderPhysicalShape? found;
    node.visitChildren((child) {
      if (found != null) return;
      found = child is RenderPhysicalShape ? child : _find(child);
    });
    return found;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final target = _find(this);
    if (target != null && target.hasSize) {
      final transform = target.getTransformTo(this);
      final local = target.clipper?.getClip(target.size) ?? (Path()..addRect(Offset.zero & target.size));
      final path = local.transform(transform.storage);
      _filter.layer ??= BackdropFilterLayer();
      _filter.layer!.filter = ui.ImageFilter.blur(sigmaX: _sigma, sigmaY: _sigma, tileMode: TileMode.mirror);
      _clip.layer = context.pushClipPath(
        true,
        offset,
        path.getBounds(),
        path,
        (context, offset) => context.pushLayer(_filter.layer!, (_, _) {}, offset),
        oldLayer: _clip.layer,
      );
    } else {
      _clip.layer = null;
    }
    super.paint(context, offset);
  }

  @override
  void dispose() {
    _clip.layer = null;
    _filter.layer = null;
    super.dispose();
  }
}

Future<T?> showGlassDialog<T>({required BuildContext context, required WidgetBuilder builder}) => showDialog<T>(
  context: context,
  builder: (context) => GlassBehind(child: builder(context)),
);

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.action, this.overline});
  final String title;
  final String? subtitle, overline;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs, bottom: Space.xl),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (overline != null) ...[
                  Text(overline!.toUpperCase(), style: context.text.labelSmall?.copyWith(color: c.accentText)),
                  const SizedBox(height: 6),
                ],
                Semantics(header: true, child: Text(title, style: context.text.displaySmall)),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(subtitle!, style: context.text.bodyMedium?.copyWith(color: c.text2)),
                ],
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: Space.md), action!],
        ],
      ),
    );
  }
}

class SoftIcon extends StatelessWidget {
  const SoftIcon(this.icon, {super.key, this.color, this.background, this.size = 40, this.iconSize});
  final IconData icon;
  final Color? color, background;
  final double size;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: background ?? c.accentSoft, shape: BoxShape.circle),
      child: Icon(icon, size: iconSize ?? size * .48, color: color ?? c.accentText),
    );
  }
}
