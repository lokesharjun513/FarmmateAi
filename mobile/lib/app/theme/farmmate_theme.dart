import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dashboard_tokens.dart';
import 'farm_motion.dart';
import '../../shared/widgets/press_scale.dart';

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
    systemBackground: Color(0xFFF3F6F4),
    surface: Color(0xFFFFFFFF),
    surfaceSecondary: Color(0xFFF6F9F7),
    textPrimary: Color(0xFF192721),
    textSecondary: Color(0xFF52635B),
    textTertiary: Color(0xFF63726B),
    separator: Color(0xFFDDE6E0),
    primaryAction: Color(0xFF197643),
    green: Color(0xFF34C759),
    blue: Color(0xFF276DA6),
    orange: Color(0xFFB66119),
    critical: Color(0xFFFF3B30),
    warning: Color(0xFFB26A00),
    fillSubtle: Color(0xFFE8EFEB),
    onAccent: Color(0xFFFFFFFF),
    isDark: false,
  );

  static const FarmMateColors dark = FarmMateColors(
    systemBackground: Color(0xFF0E1411),
    surface: Color(0xFF19221E),
    surfaceSecondary: Color(0xFF24302A),
    textPrimary: Color(0xFFF5F5F7),
    textSecondary: Color(0xFFAEAEB2),
    textTertiary: Color(0xFF8E8E93),
    separator: Color(0xFF35433B),
    primaryAction: Color(0xFF30D158),
    green: Color(0xFF30D158),
    blue: Color(0xFF0A84FF),
    orange: Color(0xFFFF9F0A),
    critical: Color(0xFFFF453A),
    warning: Color(0xFFFFD60A),
    fillSubtle: Color(0xFF24302A),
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
  static const double buttonRadius = cardRadius - s2;
  static const double groupRadius = cardRadius - s1;
  static const double glassSigma = 12;
  static BoxShadow shadow(bool dark) => BoxShadow(
    color: dark ? const Color(0x26060908) : const Color(0x0F123A28),
    blurRadius: 18,
    offset: const Offset(0, 5),
  );

  static const EdgeInsets screenPadding = EdgeInsets.fromLTRB(20, 12, 20, 24);
}

class FarmMateTheme {
  static SystemUiOverlayStyle systemBars(Brightness background) {
    final icons = background == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: background,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  const FarmMateTheme._();

  static Widget _button(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => PressScale(
    enabled: !states.contains(WidgetState.disabled),
    child: child ?? const SizedBox.shrink(),
  );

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
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FarmPageTransition(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      iconTheme: IconThemeData(
        color: colors.textPrimary,
        size: 22,
        opticalSize: 22,
        weight: 400,
      ),
      elevatedButtonTheme: const ElevatedButtonThemeData(
        style: ButtonStyle(
          backgroundBuilder: _button,
          animationDuration: FarmMotion.standard,
          elevation: WidgetStatePropertyAll(0),
        ),
      ),
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(
          backgroundBuilder: _button,
          animationDuration: FarmMotion.standard,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: FarmMateMetrics.shadow(colors.isDark).color,
        elevation: 4,
        position: PopupMenuPosition.under,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FarmMateMetrics.groupRadius),
          side: BorderSide(color: colors.separator),
        ),
      ),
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
        systemOverlayStyle: systemBars(brightness),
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
          backgroundBuilder: _button,
          animationDuration: FarmMotion.standard,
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
          backgroundBuilder: _button,
          animationDuration: FarmMotion.standard,
          foregroundColor: colors.primaryAction,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: colors.separator),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FarmMateMetrics.buttonRadius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.primaryAction,
          backgroundBuilder: _button,
          animationDuration: FarmMotion.standard,
        ),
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
