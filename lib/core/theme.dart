/// TaskPulse's look: the desktop software's palettes as Flutter themes.
library;

import 'package:flutter/material.dart';

/// Colours beyond Material's own scheme. Read with `context.colors`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surface,
    required this.raised,
    required this.line,
    required this.lineStrong,
    required this.text,
    required this.muted,
    required this.faint,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.positive,
    required this.negative,
    required this.warning,
    required this.chart,
  });

  final Color background, surface, raised, line, lineStrong, text, muted, faint;
  final Color accent, onAccent, accentSoft, positive, negative, warning;

  /// Series colours for charts, in order.
  final List<Color> chart;

  static const light = AppColors(
    background: Color(0xFFF6F5F2),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFF1EFEB),
    line: Color(0xFFE4E1DB),
    lineStrong: Color(0xFFCFCBC3),
    text: Color(0xFF1E1D1B),
    muted: Color(0xFF66625B),
    faint: Color(0xFF827D75),
    accent: Color(0xFFB85432),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFF5E6DF),
    positive: Color(0xFF3F7A4E),
    negative: Color(0xFFB23B3B),
    warning: Color(0xFF8F5D0E),
    chart: [
      Color(0xFFB85432), Color(0xFF3F6E8C), Color(0xFF6E8B3D), Color(0xFFC49A2C), //
      Color(0xFF7A5C8E), Color(0xFF4E9A92), Color(0xFF9C6B4E),
    ],
  );

  static const dark = AppColors(
    background: Color(0xFF191816),
    surface: Color(0xFF211F1D),
    raised: Color(0xFF2A2825),
    line: Color(0xFF33302C),
    lineStrong: Color(0xFF46423D),
    text: Color(0xFFECE9E4),
    muted: Color(0xFFA29D95),
    faint: Color(0xFF8A847C),
    accent: Color(0xFFE07B54),
    onAccent: Color(0xFF1A1312),
    accentSoft: Color(0xFF3A2A23),
    positive: Color(0xFF7FB38A),
    negative: Color(0xFFE07A7A),
    warning: Color(0xFFD9A54A),
    chart: [
      Color(0xFFE07B54), Color(0xFF6FA3C4), Color(0xFF9DBA6A), Color(0xFFD9B85A), //
      Color(0xFFAC8FC0), Color(0xFF73BDB4), Color(0xFFC79877),
    ],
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

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  final scheme = ColorScheme.fromSeed(seedColor: c.accent, brightness: brightness).copyWith(
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: c.accentSoft,
    onPrimaryContainer: c.text,
    secondary: c.accent,
    onSecondary: c.onAccent,
    secondaryContainer: c.accentSoft,
    onSecondaryContainer: c.text,
    surface: c.background,
    onSurface: c.text,
    onSurfaceVariant: c.muted,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.surface,
    surfaceContainer: c.surface,
    surfaceContainerHigh: c.surface,
    surfaceContainerHighest: c.raised,
    outline: c.lineStrong,
    outlineVariant: c.line,
    error: c.negative,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(colorScheme: scheme, scaffoldBackgroundColor: c.background);
  const radius = BorderRadius.all(Radius.circular(8));
  final shape = RoundedRectangleBorder(borderRadius: radius);
  const buttonSize = Size(0, 46);
  OutlineInputBorder border(Color color) =>
      OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: color));

  return base.copyWith(
    extensions: [c],
    textTheme: base.textTheme
        .copyWith(
          headlineSmall: base.textTheme.headlineSmall?.copyWith(fontSize: 24, fontWeight: FontWeight.w600),
          titleLarge: base.textTheme.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w600),
          titleMedium: base.textTheme.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
          titleSmall: base.textTheme.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 16, letterSpacing: 0),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 14, letterSpacing: 0),
          bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 13, letterSpacing: 0),
        )
        .apply(bodyColor: c.text, displayColor: c.text),
    appBarTheme: AppBarTheme(
      backgroundColor: c.background,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(fontSize: 22, fontWeight: FontWeight.w600, color: c.text),
    ),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: c.line)),
    ),
    dividerTheme: DividerThemeData(color: c.line, space: 1, thickness: 1),
    listTileTheme: ListTileThemeData(iconColor: c.muted, minVerticalPadding: 12),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: buttonSize, shape: shape)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          minimumSize: buttonSize, shape: shape, foregroundColor: c.text, side: BorderSide(color: c.lineStrong)),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: shape)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.accent,
      foregroundColor: c.onAccent,
      elevation: 1,
      highlightElevation: 1,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: TextStyle(color: c.faint),
      border: border(c.lineStrong),
      enabledBorder: border(c.lineStrong),
      focusedBorder: border(c.accent),
      errorBorder: border(c.negative),
      focusedErrorBorder: border(c.negative),
      disabledBorder: border(c.line),
    ),
    checkboxTheme: CheckboxThemeData(
      side: BorderSide(color: c.lineStrong, width: 1.5),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(5))),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface,
      selectedColor: c.accentSoft,
      side: BorderSide(color: c.line),
      labelStyle: base.textTheme.bodySmall?.copyWith(color: c.text, fontSize: 13),
      showCheckmark: false,
      shape: shape,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: c.surface,
        selectedBackgroundColor: c.accentSoft,
        foregroundColor: c.muted,
        selectedForegroundColor: c.text,
        side: BorderSide(color: c.line),
        shape: shape,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      elevation: 0,
      height: 68,
      indicatorColor: c.accentSoft,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? c.text : c.muted,
          )),
      iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(size: 23, color: states.contains(WidgetState.selected) ? c.accent : c.muted)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.surface,
      indicatorColor: c.accentSoft,
      selectedIconTheme: IconThemeData(color: c.accent),
      unselectedIconTheme: IconThemeData(color: c.muted),
      selectedLabelTextStyle: TextStyle(color: c.text, fontWeight: FontWeight.w600, fontSize: 12),
      unselectedLabelTextStyle: TextStyle(color: c.muted, fontSize: 12),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.text,
      unselectedLabelColor: c.muted,
      indicatorColor: c.accent,
      dividerColor: c.line,
      labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
      tabAlignment: TabAlignment.start,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.background,
      showDragHandle: true,
      dragHandleColor: c.lineStrong,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.text,
      contentTextStyle: TextStyle(color: c.background),
      actionTextColor: brightness == Brightness.dark ? AppColors.light.accent : AppColors.dark.accent,
      shape: shape,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.accent, linearTrackColor: c.line, linearMinHeight: 5, borderRadius: BorderRadius.circular(3)),
  );
}
