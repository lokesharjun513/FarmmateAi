import 'package:flutter/material.dart';

/// Liquid Glass dashboard tokens.
///
/// Registered as a [ThemeExtension] on the app theme so widgets resolve them
/// through `Theme.of(context).extension<DashboardTokens>()`. The light palette
/// is the approved P4.11 brief; the dark variant is a compatible fallback
/// until a dedicated Liquid Glass dark design is approved.
@immutable
class DashboardTokens extends ThemeExtension<DashboardTokens> {
  const DashboardTokens({
    required this.background,
    required this.ink,
    required this.inkSecondary,
    required this.inkTertiary,
    required this.paddy,
    required this.paddyDark,
    required this.paddyLight,
    required this.paddyGradientStart,
    required this.paddyGradientEnd,
    required this.turmeric,
    required this.atmosphereBlue,
    required this.atmosphereGreen,
    required this.weatherGradient,
    required this.glassFill,
    required this.glassBorder,
    required this.glassHighlight,
    required this.contactShadow,
    required this.ambientShadow,
    required this.isDark,
  });

  final Color background;
  final Color ink;
  final Color inkSecondary;
  final Color inkTertiary;

  final Color paddy;
  final Color paddyDark;
  final Color paddyLight;
  final Color paddyGradientStart;
  final Color paddyGradientEnd;

  final Color turmeric;

  final Color atmosphereBlue;
  final Color atmosphereGreen;

  final List<Color> weatherGradient;

  final Color glassFill;
  final Color glassBorder;
  final Color glassHighlight;

  final Color contactShadow;
  final Color ambientShadow;

  final bool isDark;

  static const DashboardTokens light = DashboardTokens(
    background: Color(0xFFEDF2F5),
    ink: Color(0xFF101A2C),
    inkSecondary: Color(0xFF56637A),
    inkTertiary: Color(0xFF8995A8),
    paddy: Color(0xFF1F8F5F),
    paddyDark: Color(0xFF13653F),
    paddyLight: Color(0xFFDCEFE5),
    paddyGradientStart: Color(0xFF2BB078),
    paddyGradientEnd: Color(0xFF13653F),
    turmeric: Color(0xFFF2B632),
    atmosphereBlue: Color(0xFF78A0D2),
    atmosphereGreen: Color(0xFF6EC8A0),
    weatherGradient: [Color(0xFF18264B), Color(0xFF2C4879), Color(0xFF4F7A9E)],
    glassFill: Color(0xA8FFFFFF), // 66% white
    glassBorder: Color(0x80FFFFFF),
    glassHighlight: Color(0x33FFFFFF),
    contactShadow: Color(0x0D101A2C),
    ambientShadow: Color(0x17112E22),
    isDark: false,
  );

  static const DashboardTokens dark = DashboardTokens(
    background: Color(0xFF0A0F0C),
    ink: Color(0xFFF5F5F7),
    inkSecondary: Color(0xFFAEAEB2),
    inkTertiary: Color(0xFF8E8E93),
    paddy: Color(0xFF30D158),
    paddyDark: Color(0xFF248A3D),
    paddyLight: Color(0xFF133322),
    paddyGradientStart: Color(0xFF30D158),
    paddyGradientEnd: Color(0xFF1B6E3A),
    turmeric: Color(0xFFFFD60A),
    atmosphereBlue: Color(0xFF3D5F8F),
    atmosphereGreen: Color(0xFF2C6E52),
    weatherGradient: [Color(0xFF0D1526), Color(0xFF1B2C4A), Color(0xFF2F4A63)],
    glassFill: Color(0x1AFFFFFF), // 10% white on dark
    glassBorder: Color(0x29FFFFFF),
    glassHighlight: Color(0x1FFFFFFF),
    contactShadow: Color(0x19000000),
    ambientShadow: Color(0x29000000),
    isDark: true,
  );

  @override
  DashboardTokens copyWith({
    Color? background,
    Color? ink,
    Color? inkSecondary,
    Color? inkTertiary,
    Color? paddy,
    Color? paddyDark,
    Color? paddyLight,
    Color? paddyGradientStart,
    Color? paddyGradientEnd,
    Color? turmeric,
    Color? atmosphereBlue,
    Color? atmosphereGreen,
    List<Color>? weatherGradient,
    Color? glassFill,
    Color? glassBorder,
    Color? glassHighlight,
    Color? contactShadow,
    Color? ambientShadow,
    bool? isDark,
  }) {
    return DashboardTokens(
      background: background ?? this.background,
      ink: ink ?? this.ink,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkTertiary: inkTertiary ?? this.inkTertiary,
      paddy: paddy ?? this.paddy,
      paddyDark: paddyDark ?? this.paddyDark,
      paddyLight: paddyLight ?? this.paddyLight,
      paddyGradientStart: paddyGradientStart ?? this.paddyGradientStart,
      paddyGradientEnd: paddyGradientEnd ?? this.paddyGradientEnd,
      turmeric: turmeric ?? this.turmeric,
      atmosphereBlue: atmosphereBlue ?? this.atmosphereBlue,
      atmosphereGreen: atmosphereGreen ?? this.atmosphereGreen,
      weatherGradient: weatherGradient ?? this.weatherGradient,
      glassFill: glassFill ?? this.glassFill,
      glassBorder: glassBorder ?? this.glassBorder,
      glassHighlight: glassHighlight ?? this.glassHighlight,
      contactShadow: contactShadow ?? this.contactShadow,
      ambientShadow: ambientShadow ?? this.ambientShadow,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  DashboardTokens lerp(ThemeExtension<DashboardTokens>? other, double t) {
    if (other is! DashboardTokens) return this;

    return DashboardTokens(
      background: Color.lerp(background, other.background, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkTertiary: Color.lerp(inkTertiary, other.inkTertiary, t)!,
      paddy: Color.lerp(paddy, other.paddy, t)!,
      paddyDark: Color.lerp(paddyDark, other.paddyDark, t)!,
      paddyLight: Color.lerp(paddyLight, other.paddyLight, t)!,
      paddyGradientStart: Color.lerp(
        paddyGradientStart,
        other.paddyGradientStart,
        t,
      )!,
      paddyGradientEnd: Color.lerp(
        paddyGradientEnd,
        other.paddyGradientEnd,
        t,
      )!,
      turmeric: Color.lerp(turmeric, other.turmeric, t)!,
      atmosphereBlue: Color.lerp(atmosphereBlue, other.atmosphereBlue, t)!,
      atmosphereGreen: Color.lerp(atmosphereGreen, other.atmosphereGreen, t)!,
      weatherGradient: [
        for (var i = 0; i < weatherGradient.length; i++) ...[
          Color.lerp(
            weatherGradient[i],
            other.weatherGradient[i % other.weatherGradient.length],
            t,
          )!,
        ],
      ],
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      glassHighlight: Color.lerp(glassHighlight, other.glassHighlight, t)!,
      contactShadow: Color.lerp(contactShadow, other.contactShadow, t)!,
      ambientShadow: Color.lerp(ambientShadow, other.ambientShadow, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension DashboardTokensX on BuildContext {
  DashboardTokens get dash =>
      Theme.of(this).extension<DashboardTokens>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? DashboardTokens.dark
          : DashboardTokens.light);
}

/// 4-point spacing grid and radii from the P4.11 brief.
class DashboardMetrics {
  const DashboardMetrics._();

  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s7 = 30;
  static const double s8 = 32;
  static const double s9 = 40;

  static const double screenMargin = 20;
  static const double sectionGap = 20;

  // Dashboard section containers (2026 refinement brief).
  static const double sectionRadius = 24;
  static const double sectionPadding = 16;
  static const double sectionBorderWidth = 1;
  static const double innerCardRadius = sectionRadius - s2;
  static const double innerCardGap = 12;

  static const double weatherRadius = 32;
  static const double cardRadius = 26;
  static const double dockRadius = 30;
  static const double chipRadius = 20;
  static const double pillRadius = 999;

  static const double navHeight = 68;
  static const double navSideMargin = 16;
  static const double navBottomOffset = 8;
  static const double navRadius = 30;
  static const double navRaisedSize = 56;
  static const double navRaisedProtrusion = 24;

  /// Gap between the raised button and the notch cutout.
  static const double navNotchClearance = 6;

  /// Radius of the transparent notch around the raised button.
  static const double navNotchRadius = navRaisedSize / 2 + navNotchClearance;

  /// Vertical distance from the bar's top edge to the raised button's centre.
  static const double navNotchCenterY =
      navRaisedSize - navRaisedProtrusion - navRaisedSize / 2;

  /// Space above the icon row. Keeps every label below the notch cutout.
  static const double navItemTopPadding = 13;

  /// Bar height for the current text scale: the 68dp minimum expands when an
  /// 11sp label (with the icon, dot and padding) needs more room.
  static double navBarHeight(double textScale) {
    final labelHeight = 11 * textScale * 1.15;
    final content = navItemTopPadding + 24 + 3 + labelHeight + 4 + 5 + 6;
    return content > navHeight ? content : navHeight;
  }

  /// Bottom scroll clearance so the last card always clears the floating
  /// navigation (bar + raised button + margin + safe area + breathing room).
  static double dashboardBottomClearance({
    required double safeAreaBottom,
    double textScale = 1,
  }) {
    // Scaffold.extendBody reports the complete dock as bottom padding.
    // Outside the shell only the system inset is present.
    final dock = navBarHeight(textScale) + navRaisedProtrusion;
    if (safeAreaBottom >= dock) return safeAreaBottom + 16;
    return dock +
        (safeAreaBottom > navBottomOffset ? safeAreaBottom : navBottomOffset) +
        16;
  }
}

/// Floating navigation palette.
///
/// The 2026 nav brief specifies one light surface for both themes, so these
/// are plain constants rather than theme-resolved tokens.
class DashboardNavTokens {
  const DashboardNavTokens._();

  static const Color surface = Color(0xFFFFFFFF);
  static const Color active = Color(0xFF26845E);
  static const Color inactive = Color(0xFF65716A);
  static const Color centerButton = Color(0xFF26845E);

  static const Color shadow = Color(0x1F1E3D2B);
}

/// Typography scale from the brief. Colours are always supplied by tokens.
class DashboardType {
  const DashboardType._();

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static TextStyle greeting(Color color) => TextStyle(
    color: color,
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.2,
    height: 1.05,
  );

  static TextStyle sectionTitle(Color color) => TextStyle(
    color: color,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
  );

  static TextStyle weatherTemperature(Color color) => TextStyle(
    color: color,
    fontSize: 84, // up to 104 via FittedBox in the widget
    fontWeight: FontWeight.w200,
    letterSpacing: -3,
    height: 1,
    fontFeatures: tabular,
  );

  static TextStyle cardTitle(Color color) => TextStyle(
    color: color,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
  );

  static TextStyle body(Color color) => TextStyle(
    color: color,
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  static TextStyle caption(Color color) => TextStyle(
    color: color,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );

  static TextStyle numeric(
    Color color, {
    double size = 16,
    FontWeight weight = FontWeight.w600,
  }) => TextStyle(
    color: color,
    fontSize: size,
    fontWeight: weight,
    fontFeatures: tabular,
    height: 1.1,
  );
}
