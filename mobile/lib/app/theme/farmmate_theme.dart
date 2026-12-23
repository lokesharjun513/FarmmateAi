import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'dashboard_tokens.dart';

/// FarmMate's Apple-inspired semantic design tokens.
///
/// Light and dark palettes are tuned independently; dark mode is not an
/// inversion of light mode. Agricultural brand green is preserved as the
/// primary action colour.
@immutable
class FarmMateColors extends ThemeExtension<FarmMateColors> {
  const FarmMateColors({
    required this.systemBackground,
    required this.surface,
    required this.surfaceSecondary,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.separator,
    required this.primaryAction,
    required this.green,
    required this.blue,
    required this.orange,
    required this.critical,
    required this.warning,
    required this.fillSubtle,
    required this.onAccent,
    required this.isDark,
  });

  final Color systemBackground;
  final Color surface;
  final Color surfaceSecondary;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color separator;
  final Color primaryAction;
  final Color green;
  final Color blue;
  final Color orange;
  final Color critical;
  final Color warning;
  final Color fillSubtle;
  final Color onAccent;
  final bool isDark;

  static const FarmMateColors light = FarmMateColors(
    systemBackground: Color(0xFFF2F2F7),
    surface: Color(0xFFFFFFFF),
    surfaceSecondary: Color(0xFFF7F7FA),
    textPrimary: Color(0xFF1C1C1E),
    textSecondary: Color(0xFF636366),
    textTertiary: Color(0xFF8E8E93),
    separator: Color(0xFFE5E5EA),
    primaryAction: Color(0xFF248A3D),
    green: Color(0xFF34C759),
    blue: Color(0xFF007AFF),
    orange: Color(0xFFFF9500),
    critical: Color(0xFFFF3B30),
    warning: Color(0xFFB26A00),
    fillSubtle: Color(0xFFEDEDF2),
    onAccent: Color(0xFFFFFFFF),
    isDark: false,
  );

  static const FarmMateColors dark = FarmMateColors(
    systemBackground: Color(0xFF000000),
    surface: Color(0xFF1C1C1E),
    surfaceSecondary: Color(0xFF2C2C2E),
    textPrimary: Color(0xFFF5F5F7),
    textSecondary: Color(0xFFAEAEB2),
    textTertiary: Color(0xFF8E8E93),
    separator: Color(0xFF38383A),
    primaryAction: Color(0xFF30D158),
    green: Color(0xFF30D158),
    blue: Color(0xFF0A84FF),
    orange: Color(0xFFFF9F0A),
    critical: Color(0xFFFF453A),
    warning: Color(0xFFFFD60A),
    fillSubtle: Color(0xFF2C2C2E),
    onAccent: Color(0xFF000000),
    isDark: true,
  );

  @override
  FarmMateColors copyWith({
    Color? systemBackground,
    Color? surface,
    Color? surfaceSecondary,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? separator,
    Color? primaryAction,
    Color? green,
    Color? blue,
    Color? orange,
    Color? critical,
    Color? warning,
    Color? fillSubtle,
    Color? onAccent,
    bool? isDark,
  }) {
    return FarmMateColors(
      systemBackground: systemBackground ?? this.systemBackground,
      surface: surface ?? this.surface,
      surfaceSecondary: surfaceSecondary ?? this.surfaceSecondary,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      separator: separator ?? this.separator,
      primaryAction: primaryAction ?? this.primaryAction,
      green: green ?? this.green,
      blue: blue ?? this.blue,
      orange: orange ?? this.orange,
      critical: critical ?? this.critical,
      warning: warning ?? this.warning,
      fillSubtle: fillSubtle ?? this.fillSubtle,
      onAccent: onAccent ?? this.onAccent,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  FarmMateColors lerp(ThemeExtension<FarmMateColors>? other, double t) {
    if (other is! FarmMateColors) {
      return this;
    }

    return FarmMateColors(
      systemBackground: Color.lerp(
        systemBackground,
        other.systemBackground,
        t,
      )!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSecondary: Color.lerp(
        surfaceSecondary,
        other.surfaceSecondary,
        t,
      )!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      separator: Color.lerp(separator, other.separator, t)!,
      primaryAction: Color.lerp(primaryAction, other.primaryAction, t)!,
      green: Color.lerp(green, other.green, t)!,
      blue: Color.lerp(blue, other.blue, t)!,
      orange: Color.lerp(orange, other.orange, t)!,
      critical: Color.lerp(critical, other.critical, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      fillSubtle: Color.lerp(fillSubtle, other.fillSubtle, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension FarmMateColorsX on BuildContext {
  FarmMateColors get colors =>
      Theme.of(this).extension<FarmMateColors>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? FarmMateColors.dark
          : FarmMateColors.light);
}

/// 8-point spacing, shared radii and typography.
class FarmMateMetrics {
  const FarmMateMetrics._();

  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s7 = 32;
  static const double s8 = 40;

  static const double screenMargin = 20;
  static const double cardRadius = 22;
  static const double buttonRadius = 15;

  static const EdgeInsets screenPadding = EdgeInsets.fromLTRB(20, 12, 20, 24);
}

class FarmMateTheme {
  const FarmMateTheme._();

  static ThemeData get light => _build(FarmMateColors.light, Brightness.light);

  static ThemeData get dark => _build(FarmMateColors.dark, Brightness.dark);

  static ThemeData _build(FarmMateColors colors, Brightness brightness) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: colors.primaryAction,
      onPrimary: colors.onAccent,
      secondary: colors.blue,
      onSecondary: colors.onAccent,
      error: colors.critical,
      onError: colors.onAccent,
      surface: colors.surface,
      onSurface: colors.textPrimary,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.systemBackground,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );

    return base.copyWith(
      extensions: [
        colors,
        brightness == Brightness.dark
            ? DashboardTokens.dark
            : DashboardTokens.light,
      ],
      // Physical keyboard / mouse focus cues (web, desktop, tablets).
      focusColor: colors.primaryAction.withValues(alpha: 0.12),
      textTheme: _textTheme(base.textTheme, colors),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.systemBackground,
        surfaceTintColor: Colors.transparent,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: colors.textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.separator,
        thickness: 0.6,
        space: 0.6,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.primaryAction,
          foregroundColor: colors.onAccent,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FarmMateMetrics.buttonRadius),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.primaryAction,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: colors.separator),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FarmMateMetrics.buttonRadius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: colors.primaryAction),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        hintStyle: TextStyle(color: colors.textTertiary),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.separator),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.separator),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.primaryAction, width: 1.4),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: colors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        showDragHandle: true,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colors.isDark
            ? colors.surfaceSecondary
            : const Color(0xFF1C1C1E),
        contentTextStyle: const TextStyle(color: Color(0xFFF5F5F7)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? colors.textPrimary
                : colors.textSecondary;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? colors.surface
                : Colors.transparent;
          }),
          side: WidgetStatePropertyAll(BorderSide(color: colors.separator)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? colors.onAccent
              : colors.surface;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? colors.green
              : colors.fillSubtle;
        }),
      ),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: colors.primaryAction,
        scaffoldBackgroundColor: colors.systemBackground,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  static TextTheme _textTheme(TextTheme base, FarmMateColors colors) {
    TextStyle style(double size, FontWeight weight, {double? height}) {
      return TextStyle(
        color: colors.textPrimary,
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: size >= 28 ? -0.6 : (size >= 20 ? -0.3 : 0),
      );
    }

    return base.copyWith(
      displaySmall: style(32, FontWeight.w700, height: 1.15),
      headlineMedium: style(28, FontWeight.w700, height: 1.18),
      headlineSmall: style(23, FontWeight.w600, height: 1.22),
      titleLarge: style(21, FontWeight.w600),
      titleMedium: style(18, FontWeight.w600),
      titleSmall: style(16, FontWeight.w600),
      bodyLarge: style(16.5, FontWeight.w400, height: 1.45),
      bodyMedium: style(15, FontWeight.w400, height: 1.45),
      bodySmall: style(13, FontWeight.w400, height: 1.4),
      labelLarge: style(16, FontWeight.w600),
      labelMedium: style(14, FontWeight.w500),
      labelSmall: style(12, FontWeight.w500),
    );
  }
}
