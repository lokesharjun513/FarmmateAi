//
// Design System for FarmMate AI
// This file consolidates the design system tokens as defined in FARMER_FIRST_PREMIUM_DESIGN_SYSTEM.md

import 'package:flutter/material.dart';
import 'app_colors.dart';

class DesignSystem {
  // Colors
  static const Color primary = AppColors.primary;
  static const Color primaryDark = AppColors.primaryDark;
  static const Color primaryLight = AppColors.primaryLight;
  static const Color primarySurface = AppColors.primarySurface;
  static const Color secondaryGreen = AppColors.secondaryGreen;
  static const Color weatherBlue = AppColors.weatherBlue;
  static const Color teal = AppColors.teal;
  static const Color accentAmber = AppColors.accentAmber;
  static const Color mint = AppColors.mint;
  static const Color backgroundLight = AppColors.backgroundLight;
  static const Color surfaceLight = AppColors.surfaceLight;
  static const Color cardSurface = AppColors.cardSurface;
  static const Color surfaceMuted = AppColors.surfaceMuted;
  static const Color textPrimary = AppColors.textPrimary;
  static const Color textSecondary = AppColors.textSecondary;
  static const Color textHint = AppColors.textHint;
  static const Color borderLight = AppColors.borderLight;
  static const Color borderStrong = AppColors.borderStrong;
  static const Color success = AppColors.success;
  static const Color warning = AppColors.warning;
  static const Color error = AppColors.error;
  static const Color info = AppColors.info;
  static const Color topPickBg = AppColors.topPickBg;
  static const Color topPickText = AppColors.topPickText;
  static const Color aiBubbleBg = AppColors.aiBubbleBg;
  static const Color userBubbleBg = AppColors.userBubbleBg;

  // Spacing (base unit = 4dp)
  static const double s1 = 4.0;
  static const double s2 = 8.0;
  static const double s3 = 12.0;
  static const double s4 = 16.0;
  static const double s5 = 20.0;
  static const double s6 = 24.0;
  static const double s7 = 32.0;

  // Typography
  static const TextStyle greeting = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w800,
    color: primaryDark,
    letterSpacing: -0.6,
    height: 1.1,
  );

  static const TextStyle sectionTitle = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w800,
    color: textPrimary,
    letterSpacing: -0.3,
  );

  static const TextStyle farmCardTitle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w800,
    color: textPrimary,
    letterSpacing: -0.2,
  );

  static const TextStyle brandTitle = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w800,
    color: primaryDark,
    letterSpacing: -0.3,
  );

  static const TextStyle bodyValue = TextStyle(
    fontSize: 14.5,
    fontWeight: FontWeight.w600,
    color: textPrimary,
  );

  static const TextStyle secondaryLabel = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: textSecondary,
  );

  static const TextStyle microLabel = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: textHint,
  );

  static const TextStyle cardTemperature = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w800,
    color: Colors.white,
    letterSpacing: -1.2,
    height: 1.0,
  );
}
