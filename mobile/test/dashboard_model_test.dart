// Unit tests for dashboard model formatting (land area pluralization).
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter/material.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/features/dashboard/data/models/dashboard_model.dart';
import 'package:mobile/shared/farm_numbers.dart';

FarmDashboard _farm({required double landArea, required String landUnit}) {
  return FarmDashboard.fromJson({
    'id': 'farm-1',
    'farm_name': 'North Field',
    'village': 'Ramapuram',
    'mandal': 'Kavali',
    'district': 'Nellore',
    'state': 'Andhra Pradesh',
    'land_area': landArea,
    'land_unit': landUnit,
  });
}

void main() {
  group('localized land-area display', () {
    test('formats a singular acre with the active locale', () {
      expect(
        FarmNumbers.forLocale(
          const Locale('en'),
        ).areaWithUnit(1, 'Acres', const AppLocalizations(Locale('en'))),
        '1 Acre',
      );
      expect(
        FarmNumbers.forLocale(
          const Locale('te'),
        ).areaWithUnit(1, 'Acres', const AppLocalizations(Locale('te'))),
        '1 ఎకరం',
      );
      expect(
        FarmNumbers.forLocale(
          const Locale('hi'),
        ).areaWithUnit(1, 'Acres', const AppLocalizations(Locale('hi'))),
        '1 एकड़',
      );
    });

    test('retains decimals and handles missing area', () {
      final numbers = FarmNumbers.forLocale(const Locale('en'));
      const l10n = AppLocalizations(Locale('en'));
      expect(numbers.areaWithUnit(2.5, 'Acres', l10n), '2.5 Acres');
      expect(
        numbers.areaWithUnit(null, 'Acres', l10n),
        'Land area unavailable',
      );
    });
  });

  group('formattedLandArea', () {
    test('singularizes acres when the area is exactly 1', () {
      expect(_farm(landArea: 1, landUnit: 'Acres').formattedLandArea, '1 Acre');
    });

    test('keeps the plural unit for other values', () {
      expect(
        _farm(landArea: 2.5, landUnit: 'Acres').formattedLandArea,
        '2.5 Acres',
      );
    });

    test('singularizes cents/guntas-style units too', () {
      expect(
        _farm(landArea: 1, landUnit: 'Guntas').formattedLandArea,
        '1 Gunta',
      );
      expect(_farm(landArea: 1, landUnit: 'Cents').formattedLandArea, '1 Cent');
    });

    test('singularizes compound units too', () {
      expect(
        _farm(landArea: 1, landUnit: 'Sq Yards').formattedLandArea,
        '1 Sq Yard',
      );
    });

    test('leaves units without a trailing s untouched', () {
      expect(
        _farm(landArea: 1, landUnit: 'Sq. Ft.').formattedLandArea,
        '1 Sq. Ft.',
      );
    });
  });

  group('timezone', () {
    test('parses the IANA timezone identifier', () {
      final farm = FarmDashboard.fromJson({
        'id': 'farm-1',
        'farm_name': 'North Field',
        'village': 'Ramapuram',
        'mandal': 'Kavali',
        'district': 'Nellore',
        'state': 'Andhra Pradesh',
        'timezone': 'Asia/Kolkata',
      });
      expect(farm.timezone, 'Asia/Kolkata');
    });

    test('is null when the backend sends none', () {
      final farm = _farm(landArea: 2.5, landUnit: 'Acres');
      expect(farm.timezone, isNull);
    });

    test('is null for an empty string', () {
      final farm = FarmDashboard.fromJson({
        'id': 'farm-1',
        'farm_name': 'North Field',
        'village': 'Ramapuram',
        'mandal': 'Kavali',
        'district': 'Nellore',
        'state': 'Andhra Pradesh',
        'timezone': '  ',
      });
      expect(farm.timezone, isNull);
    });
  });

  group("P2 portfolio and task summary", () {
    test("parses farm count, land totals and active crop count", () {
      final model = DashboardModel.fromJson({
        "greeting": "Hello",
        "farmer": {"id": "farmer-1", "full_name": "Test"},
        "farm": null,
        "farm_count": 3,
        "land_totals": [
          {"unit": "Acres", "total_area": 5.5},
          {"unit": "Hectares", "total_area": 2},
        ],
        "active_crop_count": 2,
        "active_crop": null,
        "weather": {"is_available": false, "condition": "Unavailable"},
        "advisor": {"summary": "None", "priority": "LOW", "available": false},
        "stats": {},
        "activities": [],
        "ask_fm": {"active_session": false},
      });

      expect(model.farmCount, 3);
      expect(model.activeCropCount, 2);
      expect(model.landTotals, hasLength(2));
      expect(model.landTotals.first.label, "5.5 Acres");
      expect(model.landTotals.last.label, "2 Hectares");
    });

    test("parses extended task counters and keeps skipped out of progress", () {
      final stats = DashboardStats.fromJson({
        "total_tasks": 10,
        "pending_tasks": 3,
        "in_progress_tasks": 1,
        "completed_tasks": 5,
        "skipped_tasks": 1,
        "today_tasks": 4,
        "today_completed_tasks": 2,
        "today_pending_tasks": 2,
        "today_in_progress_tasks": 0,
      });

      expect(stats.inProgressTasks, 1);
      expect(stats.skippedTasks, 1);
      expect(stats.completionPercentage, 50);
      expect(stats.todayCompletionPercentage, 50);
      expect(stats.todayOpenTasks, 2);
    });

    test("activity carries its owning farm", () {
      final activity = ActivityDashboard.fromJson({
        "id": "activity-1",
        "title": "Irrigate",
        "activity_type": "IRRIGATION",
        "priority": "HIGH",
        "status": "PENDING",
        "scheduled_date": "2026-12-19",
        "farm_id": "farm-1",
        "farm_name": "North Field",
      });

      expect(activity.farmId, "farm-1");
      expect(activity.farmName, "North Field");
    });

    test("missing weather measurements stay null instead of zero", () {
      final weather = WeatherDashboard.fromJson({
        "temperature": 31,
        "condition": "Sunny",
        "is_available": true,
      });

      expect(weather.humidity, isNull);
      expect(weather.humidityLabel, "--");
      expect(weather.windSpeed, isNull);
      expect(weather.feelsLike, isNull);
    });
  });
}
