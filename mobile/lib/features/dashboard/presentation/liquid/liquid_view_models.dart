import 'package:flutter/material.dart';

/// Plain view models used by the Liquid Glass sections.
///
/// They keep widgets provider-free and testable while every value is mapped
/// from authoritative providers in `liquid_dashboard_screen.dart`.

class FarmWeatherView {
  const FarmWeatherView({
    required this.available,
    required this.farmName,
    required this.location,
    this.temperature,
    this.condition = '',
    this.feelsLike,
    this.humidity,
    this.rainChance,
    this.windSpeed,
    this.lastUpdated,
    this.sunrise,
    this.sunset,
    this.timezone,
    this.providerLocation,
    this.isDeviceLocation = false,
  });

  final bool available;
  final String farmName;
  final String location;
  final double? temperature;
  final String condition;
  final double? feelsLike;
  final int? humidity;
  final int? rainChance;
  final double? windSpeed;
  final DateTime? lastUpdated;
  final DateTime? sunrise;
  final DateTime? sunset;
  final String? timezone;
  final String? providerLocation;
  final bool isDeviceLocation;

  bool get isRainy {
    final text = condition.toLowerCase();
    return text.contains('rain') ||
        text.contains('drizzle') ||
        text.contains('thunder') ||
        text.contains('shower');
  }

  bool get isClear {
    final text = condition.toLowerCase();
    return text.contains('clear') ||
        text.contains('sun') ||
        text.contains('fair');
  }
}

class FarmCardView {
  const FarmCardView({
    required this.id,
    required this.name,
    required this.location,
    required this.isPrimary,
    required this.landLabel,
    required this.cropCount,
    required this.taskCount,
    this.progressPercentage,
  });

  final String id;
  final String name;
  final String location;
  final bool isPrimary;
  final String landLabel;
  final int cropCount;
  final int taskCount;
  final int? progressPercentage;

  bool get hasActivities => progressPercentage != null;
}

class CropCardView {
  const CropCardView({
    required this.id,
    required this.name,
    required this.stage,
    required this.daysSinceSowing,
    this.seasonLabel,
    this.progressPercentage,
    this.variety,
  });

  final String id;
  final String name;
  final String stage;
  final int? daysSinceSowing;
  final String? seasonLabel;

  /// Schedule/plan completion (never biological health).
  final int? progressPercentage;
  final String? variety;
}

class TaskTileView {
  const TaskTileView({
    required this.id,
    required this.title,
    required this.farmName,
    required this.status,
    this.timeLabel,
    this.cropName,
    this.farmId,
  });

  final String id;
  final String title;
  final String farmName;
  final String status;
  final String? timeLabel;
  final String? cropName;
  final String? farmId;

  bool get isCompleted => status == 'COMPLETED';
  bool get isSkipped => status == 'SKIPPED';
}

class LiquidNavItem {
  const LiquidNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.semanticLabel,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final String semanticLabel;
}
