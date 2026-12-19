import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.brightness,
    required this.canvas,
    required this.glow1,
    required this.glow2,
    required this.glass1,
    required this.glass2,
    required this.glass3,
    required this.surface,
    required this.fill,
    required this.stroke,
    required this.strokeStrong,
    required this.highlight,
    required this.text,
    required this.text2,
    required this.text3,
    required this.faint,
    required this.disabled,
    required this.accent,
    required this.accentHover,
    required this.accentPressed,
    required this.onAccent,
    required this.accentSoft,
    required this.accentText,
    required this.positive,
    required this.positiveSoft,
    required this.warning,
    required this.warningSoft,
    required this.negative,
    required this.negativeSoft,
    required this.info,
    required this.infoSoft,
    required this.shadow,
    required this.scrim,
    required this.chart,
  });

  final Brightness brightness;
  final Color canvas, glow1, glow2, glass1, glass2, glass3, surface, fill;
  final Color stroke, strokeStrong, highlight, text, text2, text3, faint, disabled;
  final Color accent, accentHover, accentPressed, onAccent, accentSoft, accentText;
  final Color positive, positiveSoft, warning, warningSoft, negative, negativeSoft, info, infoSoft;
  final Color shadow, scrim;
  final List<Color> chart;

  Color get background => canvas;
  Color get raised => fill;
  Color get line => stroke;
  Color get lineStrong => strokeStrong;
  Color get muted => text2;
  bool get isDark => brightness == Brightness.dark;

  static const dark = AppColors(
    brightness: Brightness.dark,
    canvas: Color(0xFF0E0F12),
    glow1: Color(0x1AF0753F),
    glow2: Color(0x124C5BD4),
    glass1: Color(0x9E1C1E24),
    glass2: Color(0x0BFFFFFF),
    glass3: Color(0xC71E2026),
    surface: Color(0xFF16171B),
    fill: Color(0x12FFFFFF),
    stroke: Color(0x14FFFFFF),
    strokeStrong: Color(0x24FFFFFF),
    highlight: Color(0x0FFFFFFF),
    text: Color(0xFFF3F3F5),
    text2: Color(0xFFB5B7BF),
    text3: Color(0xFF7C7F89),
    faint: Color(0xFF868993),
    disabled: Color(0xFF55585F),
    accent: Color(0xFFF0753F),
    accentHover: Color(0xFFF48A5B),
    accentPressed: Color(0xFFD9622F),
    onAccent: Color(0xFF1B0F09),
    accentSoft: Color(0x24F0753F),
    accentText: Color(0xFFF7915F),
    positive: Color(0xFF3FBF7F),
    positiveSoft: Color(0x243FBF7F),
    warning: Color(0xFFE9B949),
    warningSoft: Color(0x24E9B949),
    negative: Color(0xFFF2555A),
    negativeSoft: Color(0x24F2555A),
    info: Color(0xFF6A8CFF),
    infoSoft: Color(0x246A8CFF),
    shadow: Color(0x2E000000),
    scrim: Color(0x59000000),
    chart: [Color(0xFFF0753F), Color(0xFF6A8CFF), Color(0xFF3FBF7F), Color(0xFFE9B949), Color(0xFFA77BF3)],
  );

  static const light = AppColors(
    brightness: Brightness.light,
    canvas: Color(0xFFF3F2EF),
    glow1: Color(0x17E2602B),
    glow2: Color(0x0F6A8CFF),
    glass1: Color(0xA8FFFFFF),
    glass2: Color(0x8CFFFFFF),
    glass3: Color(0xDBFFFFFF),
    surface: Color(0xFFFCFBF9),
    fill: Color(0x0D14161C),
    stroke: Color(0x1414161C),
    strokeStrong: Color(0x2414161C),
    highlight: Color(0xB3FFFFFF),
    text: Color(0xFF16171B),
    text2: Color(0xFF4A4D57),
    text3: Color(0xFF80838D),
    faint: Color(0xFF696C76),
    disabled: Color(0xFFB3B5BC),
    accent: Color(0xFFE2602B),
    accentHover: Color(0xFFCF5221),
    accentPressed: Color(0xFFB9461A),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0x1AE2602B),
    accentText: Color(0xFFB4481B),
    positive: Color(0xFF177A4C),
    positiveSoft: Color(0x1A1F9D62),
    warning: Color(0xFF86620A),
    warningSoft: Color(0x1AB7860B),
    negative: Color(0xFFC42F37),
    negativeSoft: Color(0x1AD9363E),
    info: Color(0xFF3459D6),
    infoSoft: Color(0x1A3C64E6),
    shadow: Color(0x1414161C),
    scrim: Color(0x59000000),
    chart: [Color(0xFFE2602B), Color(0xFF3C64E6), Color(0xFF1F9D62), Color(0xFFB7860B), Color(0xFFA77BF3)],
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => t < .5 || other == null ? this : other;
}

extension ThemeContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
  TextTheme get text => Theme.of(this).textTheme;
}

abstract final class Space {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 20.0, xxl = 24.0, section = 32.0;
  static const page = 20.0;
}

abstract final class Radii {
  static const panel = 16.0, card = 14.0, control = 10.0, badge = 6.0, sheet = 22.0, pill = 999.0;
}

const cardRadius = Radius.circular(Radii.card);
const tabular = [FontFeature.tabularFigures()];

TextTheme _type(TextTheme base, AppColors c) {
  TextStyle? s(TextStyle? b, double size, FontWeight weight, double track, double height, [Color? color]) =>
      b?.copyWith(
        fontSize: size,
        fontWeight: weight,
        letterSpacing: track,
        height: height,
        color: color ?? c.text,
        fontFeatures: tabular,
      );
  return TextTheme(
    displayLarge: s(base.displayLarge, 40, FontWeight.w600, -0.8, 1.1),
    displayMedium: s(base.displayMedium, 34, FontWeight.w600, -0.6, 1.15),
    displaySmall: s(base.displaySmall, 30, FontWeight.w600, -0.4, 1.2),
    headlineLarge: s(base.headlineLarge, 28, FontWeight.w600, -0.6, 1.2),
    headlineMedium: s(base.headlineMedium, 24, FontWeight.w600, -0.3, 1.2),
    headlineSmall: s(base.headlineSmall, 22, FontWeight.w600, -0.2, 1.2),
    titleLarge: s(base.titleLarge, 20, FontWeight.w600, -0.2, 1.25),
    titleMedium: s(base.titleMedium, 17, FontWeight.w600, -0.1, 1.3),
    titleSmall: s(base.titleSmall, 14.5, FontWeight.w600, 0, 1.35),
    bodyLarge: s(base.bodyLarge, 16, FontWeight.w400, 0, 1.4),
    bodyMedium: s(base.bodyMedium, 15, FontWeight.w400, 0, 1.4),
    bodySmall: s(base.bodySmall, 12.5, FontWeight.w400, 0.1, 1.4),
    labelLarge: s(base.labelLarge, 15, FontWeight.w600, 0.1, 1.2),
    labelMedium: s(base.labelMedium, 12.5, FontWeight.w500, 0.1, 1.3),
    labelSmall: s(base.labelSmall, 11, FontWeight.w600, 0.6, 1.3),
  );
}

class FrostPageTransitions extends PageTransitionsBuilder {
  const FrostPageTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 180);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final page = Stack(fit: StackFit.expand, children: [const Scenery(), child]);
    if (MediaQuery.disableAnimationsOf(context)) return page;
    final curve = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: curve,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Scenery(),
          AnimatedBuilder(
            animation: curve,
            child: child,
            builder: (context, child) => Transform.translate(offset: Offset(0, 8 * (1 - curve.value)), child: child),
          ),
        ],
      ),
    );
  }
}

class Scenery extends StatelessWidget {
  const Scenery({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _SceneryPainter(c, ratio),
        isComplex: true,
        willChange: false,
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _SceneryPainter extends CustomPainter {
  _SceneryPainter(this.c, this.ratio);
  final AppColors c;
  final double ratio;

  static final _grain = <(Brightness, double), ui.ImageShader>{};

  static ui.ImageShader _grainFor(Brightness brightness, double ratio) => _grain.putIfAbsent((brightness, ratio), () {
    const side = 128;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    var seed = 0x2545F491;
    int next() {
      seed ^= seed << 13;
      seed &= 0xFFFFFFFF;
      seed ^= seed >> 17;
      seed ^= seed << 5;
      seed &= 0xFFFFFFFF;
      return seed;
    }

    final light = Paint(), dark = Paint();
    final dots = brightness == Brightness.dark ? 2600 : 2600;
    for (var i = 0; i < dots; i++) {
      final v = next();
      final x = (v & 0x7F) % side, y = ((v >> 8) & 0x7F) % side;
      final paint = (v >> 16) & 1 == 0 ? light : dark;
      paint.color = (v >> 16) & 1 == 0
          ? Color.fromRGBO(255, 255, 255, brightness == Brightness.dark ? .028 : .32)
          : Color.fromRGBO(0, 0, 0, brightness == Brightness.dark ? .16 : .022);
      canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1), paint);
    }
    final image = recorder.endRecording().toImageSync(side, side);
    final scale = 1 / ratio;
    return ui.ImageShader(
      image,
      TileMode.repeated,
      TileMode.repeated,
      Matrix4.diagonal3Values(scale, scale, 1).storage,
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = c.canvas);
    final long = size.longestSide;
    void glow(Offset center, Color color, double radius) => canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
          stops: const [0, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    glow(Offset(size.width * -.05, size.height * .02), c.glow1, long * .62);
    glow(Offset(size.width * 1.08, size.height * .92), c.glow2, long * .7);
    canvas.drawRect(rect, Paint()..shader = _grainFor(c.brightness, ratio));
  }

  @override
  bool shouldRepaint(_SceneryPainter old) => old.c != c || old.ratio != ratio;
}

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  final dark = brightness == Brightness.dark;
  final solid = dark
      ? const [Color(0xFF131418), Color(0xFF16171B), Color(0xFF1A1B20), Color(0xFF1E1F25), Color(0xFF24252C)]
      : const [Color(0xFFFFFFFF), Color(0xFFFCFBF9), Color(0xFFF8F7F4), Color(0xFFF4F3F0), Color(0xFFEDECE8)];
  final scheme = ColorScheme.fromSeed(seedColor: c.accent, brightness: brightness).copyWith(
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: c.accentSoft,
    onPrimaryContainer: c.text,
    secondary: c.accent,
    onSecondary: c.onAccent,
    secondaryContainer: c.accentSoft,
    onSecondaryContainer: c.text,
    tertiary: c.info,
    surface: c.canvas,
    onSurface: c.text,
    onSurfaceVariant: c.text2,
    surfaceContainerLowest: solid[0],
    surfaceContainerLow: solid[1],
    surfaceContainer: solid[2],
    surfaceContainerHigh: solid[3],
    surfaceContainerHighest: solid[4],
    surfaceBright: solid[3],
    surfaceDim: c.canvas,
    inverseSurface: dark ? const Color(0xFFF3F3F5) : const Color(0xFF1C1D22),
    onInverseSurface: dark ? const Color(0xFF16171B) : const Color(0xFFF3F3F5),
    inversePrimary: dark ? AppColors.light.accent : AppColors.dark.accent,
    outline: c.strokeStrong,
    outlineVariant: c.stroke,
    error: c.negative,
    onError: c.onAccent,
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(colorScheme: scheme, scaffoldBackgroundColor: Colors.transparent);
  final type = _type(base.textTheme, c);
  const control = BorderRadius.all(Radius.circular(Radii.control));
  const controlShape = RoundedRectangleBorder(borderRadius: control);
  const buttonSize = Size(64, 44);
  const buttonPadding = EdgeInsets.symmetric(horizontal: 18);
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: control,
    borderSide: BorderSide(color: color, width: width),
  );
  final pressedOverlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.pressed)) return c.text.withValues(alpha: .10);
    if (states.contains(WidgetState.hovered) || states.contains(WidgetState.focused)) {
      return c.text.withValues(alpha: .06);
    }
    return null;
  });
  final raisedShape = RoundedRectangleBorder(
    borderRadius: const BorderRadius.all(Radius.circular(Radii.panel)),
    side: BorderSide(color: c.strokeStrong),
  );

  return base.copyWith(
    extensions: [c],
    canvasColor: solid[1],
    splashFactory: InkSparkle.splashFactory,
    highlightColor: Colors.transparent,
    splashColor: c.text.withValues(alpha: .06),
    hoverColor: c.text.withValues(alpha: .04),
    focusColor: c.accentSoft,
    textTheme: type,
    primaryTextTheme: type,
    iconTheme: IconThemeData(color: c.text2, size: 22),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FrostPageTransitions(),
        TargetPlatform.iOS: FrostPageTransitions(),
        TargetPlatform.fuchsia: FrostPageTransitions(),
        TargetPlatform.linux: FrostPageTransitions(),
        TargetPlatform.macOS: FrostPageTransitions(),
        TargetPlatform.windows: FrostPageTransitions(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: c.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: Space.page,
      systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
      ),
      iconTheme: IconThemeData(color: c.text, size: 22),
      actionsIconTheme: IconThemeData(color: c.text2, size: 22),
      actionsPadding: const EdgeInsets.only(right: 8),
      titleTextStyle: type.titleMedium,
      toolbarTextStyle: type.bodyMedium,
    ),
    cardTheme: CardThemeData(
      color: c.glass2,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(cardRadius),
        side: BorderSide(color: c.stroke),
      ),
    ),
    dividerTheme: DividerThemeData(color: c.stroke, space: 1, thickness: 1),
    listTileTheme: ListTileThemeData(
      iconColor: c.text2,
      textColor: c.text,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
      minVerticalPadding: 12,
      minLeadingWidth: 24,
      horizontalTitleGap: 14,
      titleTextStyle: type.bodyLarge?.copyWith(fontWeight: FontWeight.w500, fontSize: 15.5),
      subtitleTextStyle: type.bodySmall?.copyWith(color: c.text2, fontSize: 13.5),
      leadingAndTrailingTextStyle: type.bodySmall?.copyWith(color: c.text2),
      selectedColor: c.accentText,
      selectedTileColor: c.accentSoft,
      shape: const RoundedRectangleBorder(borderRadius: control),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(buttonSize),
        padding: const WidgetStatePropertyAll(buttonPadding),
        shape: const WidgetStatePropertyAll(controlShape),
        textStyle: WidgetStatePropertyAll(type.labelLarge),
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.fill;
          if (states.contains(WidgetState.pressed)) return c.accentPressed;
          if (states.contains(WidgetState.hovered)) return c.accentHover;
          return c.accent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? c.faint : c.onAccent,
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: controlShape,
        elevation: 0,
        backgroundColor: c.glass2,
        foregroundColor: c.text,
        textStyle: type.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(buttonSize),
        padding: const WidgetStatePropertyAll(buttonPadding),
        shape: const WidgetStatePropertyAll(controlShape),
        textStyle: WidgetStatePropertyAll(type.labelLarge),
        backgroundColor: WidgetStatePropertyAll(c.glass2),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? c.disabled : c.text,
        ),
        iconColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? c.disabled : c.text2,
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(color: states.contains(WidgetState.focused) ? c.accent : c.strokeStrong),
        ),
        overlayColor: pressedOverlay,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(controlShape),
        textStyle: WidgetStatePropertyAll(type.labelLarge),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? c.disabled : c.accentText,
        ),
        iconColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? c.disabled : c.accentText,
        ),
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.pressed) ? c.accentSoft : null,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(overlayColor: pressedOverlay, iconSize: const WidgetStatePropertyAll(22)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.accent,
      foregroundColor: c.onAccent,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      splashColor: c.onAccent.withValues(alpha: .12),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
      extendedTextStyle: type.labelLarge,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.glass2,
      isDense: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      hintStyle: type.bodyMedium?.copyWith(color: c.faint),
      labelStyle: type.bodyMedium?.copyWith(color: c.text2),
      floatingLabelStyle: type.bodySmall?.copyWith(color: c.accentText, fontWeight: FontWeight.w500),
      helperStyle: type.bodySmall?.copyWith(color: c.text2),
      errorStyle: type.bodySmall?.copyWith(color: c.negative),
      prefixIconColor: c.text3,
      suffixIconColor: c.text2,
      border: border(c.strokeStrong),
      enabledBorder: border(c.strokeStrong),
      focusedBorder: border(c.accent, 2),
      errorBorder: border(c.negative),
      focusedErrorBorder: border(c.negative, 2),
      disabledBorder: border(c.stroke),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionColor: c.accent.withValues(alpha: .28),
      selectionHandleColor: c.accent,
    ),
    checkboxTheme: CheckboxThemeData(
      side: BorderSide(color: c.text3, width: 1.5),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.badge))),
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? (states.contains(WidgetState.disabled) ? c.disabled : c.accent)
            : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(c.onAccent),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.accent : c.text3,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return c.disabled;
        return states.contains(WidgetState.selected) ? c.onAccent : c.text2;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return states.contains(WidgetState.disabled) ? c.accentSoft : c.accent;
        }
        return c.fill;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Colors.transparent : c.strokeStrong,
      ),
      trackOutlineWidth: const WidgetStatePropertyAll(1),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.glass2,
      selectedColor: c.accentSoft,
      disabledColor: c.fill,
      secondarySelectedColor: c.accentSoft,
      side: WidgetStateBorderSide.resolveWith(
        (states) =>
            BorderSide(color: states.contains(WidgetState.selected) ? c.accent.withValues(alpha: .45) : c.stroke),
      ),
      labelStyle: type.labelMedium?.copyWith(color: c.text, fontSize: 13.5),
      secondaryLabelStyle: type.labelMedium?.copyWith(color: c.accentText, fontSize: 13.5),
      iconTheme: IconThemeData(color: c.text2, size: 16),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
      showCheckmark: false,
      checkmarkColor: c.accentText,
      shape: const StadiumBorder(),
      elevation: 0,
      pressElevation: 0,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
        visualDensity: VisualDensity.standard,
        textStyle: WidgetStatePropertyAll(type.labelMedium?.copyWith(fontSize: 13.5)),
        shape: const WidgetStatePropertyAll(controlShape),
        side: WidgetStatePropertyAll(BorderSide(color: c.stroke)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? c.accentSoft : c.glass2,
        ),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.disabled;
          return states.contains(WidgetState.selected) ? c.accentText : c.text2;
        }),
        iconColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? c.accentText : c.text3,
        ),
        overlayColor: pressedOverlay,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      height: 64,
      indicatorColor: c.accentSoft,
      indicatorShape: const StadiumBorder(),
      overlayColor: pressedOverlay,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => type.labelMedium?.copyWith(
          fontSize: 11.5,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? c.text : c.text2,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(size: 22, color: states.contains(WidgetState.selected) ? c.accentText : c.text2),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.glass1,
      indicatorColor: c.accentSoft,
      indicatorShape: const StadiumBorder(),
      selectedIconTheme: IconThemeData(color: c.accentText, size: 22),
      unselectedIconTheme: IconThemeData(color: c.text2, size: 22),
      selectedLabelTextStyle: type.labelMedium?.copyWith(color: c.text, fontWeight: FontWeight.w600),
      unselectedLabelTextStyle: type.labelMedium?.copyWith(color: c.text2),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.text,
      unselectedLabelColor: c.text2,
      indicatorColor: c.accent,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: c.stroke,
      dividerHeight: 1,
      overlayColor: pressedOverlay,
      labelStyle: type.labelLarge?.copyWith(fontSize: 14.5),
      unselectedLabelStyle: type.labelLarge?.copyWith(fontSize: 14.5, fontWeight: FontWeight.w500),
      tabAlignment: TabAlignment.start,
      labelPadding: const EdgeInsets.symmetric(horizontal: 14),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.glass3,
      modalBackgroundColor: c.glass3,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: c.scrim,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: c.strokeStrong,
      dragHandleSize: const Size(36, 4),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
        side: BorderSide(color: c.strokeStrong),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.glass3,
      surfaceTintColor: Colors.transparent,
      barrierColor: c.scrim,
      elevation: 0,
      shadowColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        side: BorderSide(color: c.strokeStrong),
      ),
      titleTextStyle: type.titleLarge,
      contentTextStyle: type.bodyMedium?.copyWith(color: c.text2),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: solid[2],
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: raisedShape,
      headerForegroundColor: c.text,
      dividerColor: c.stroke,
      todayBorder: BorderSide(color: c.accent),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: solid[2],
      elevation: 0,
      shape: raisedShape,
      dialBackgroundColor: c.fill,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: dark ? const Color(0xFF1E2026) : const Color(0xFFFFFFFF),
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: dark ? .5 : .18),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(Radii.card)),
        side: BorderSide(color: c.strokeStrong),
      ),
      textStyle: type.bodyMedium,
      labelTextStyle: WidgetStatePropertyAll(type.bodyMedium),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(dark ? const Color(0xFF1E2026) : const Color(0xFFFFFFFF)),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(Radii.card)),
            side: BorderSide(color: c.strokeStrong),
          ),
        ),
      ),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: type.bodyMedium,
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(solid[2]),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xE62A2C33) : const Color(0xEB1C1D22),
      contentTextStyle: type.bodyMedium?.copyWith(color: const Color(0xFFF3F3F5)),
      actionTextColor: AppColors.dark.accentText,
      closeIconColor: const Color(0xFFB5B7BF),
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(Radii.card)),
        side: BorderSide(color: Colors.white.withValues(alpha: .10)),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.stroke,
      circularTrackColor: c.stroke,
      linearMinHeight: 4,
      borderRadius: const BorderRadius.all(Radius.circular(2)),
      strokeCap: StrokeCap.round,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: c.accent,
      inactiveTrackColor: c.strokeStrong,
      thumbColor: c.accent,
      overlayColor: c.accentSoft,
      trackHeight: 4,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? const Color(0xF22A2C33) : const Color(0xF21C1D22),
        borderRadius: const BorderRadius.all(Radius.circular(8)),
      ),
      textStyle: type.labelMedium?.copyWith(color: const Color(0xFFF3F3F5)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      waitDuration: const Duration(milliseconds: 400),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      iconColor: c.text2,
      collapsedIconColor: c.text3,
      textColor: c.text,
      collapsedTextColor: c.text,
      shape: const Border(),
      collapsedShape: const Border(),
    ),
    badgeTheme: BadgeThemeData(backgroundColor: c.accent, textColor: c.onAccent),
    searchBarTheme: SearchBarThemeData(
      backgroundColor: WidgetStatePropertyAll(c.glass2),
      elevation: const WidgetStatePropertyAll(0),
      side: WidgetStatePropertyAll(BorderSide(color: c.strokeStrong)),
      shape: const WidgetStatePropertyAll(controlShape),
    ),
  );
}
