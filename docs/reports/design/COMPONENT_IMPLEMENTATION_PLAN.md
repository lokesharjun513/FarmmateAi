# Modern Agricultural Dashboard — Component Implementation Plan

**Status:** Ready for approval
**Analyst:** Claude Code
**Date:** 2026-12-08
**Target:** Phase 1 — Premium Home Dashboard Redesign

---

## 1. Component Inventory (Existing → Reusable)

| Component | Current Location | Status | Notes |
|---|---|---|---|
| `DashboardHeader` | `widgets/dashboard_header.dart` | ✅ Good | Keep, enhance brand logo tile |
| `DashboardWeatherCarousel` | `widgets/dashboard_weather_carousel.dart` | ✅ Refactor | Replace with `WeatherHeroCard` + `WeatherMetricCard` |
| `DashboardQuickActions` | `widgets/dashboard_quick_actions.dart` | ✅ Keep | Minor token alignment |
| `FarmCard` | `widgets/dashboard_farm_card.dart` | ✅ Keep | Token update needed |
| `CropOverview` | `widgets/dashboard_crop_overview.dart` | ✅ Keep | Empty-state uses `SeedlingIllustration` |
| `TasksSection` | `widgets/dashboard_tasks_section.dart` | ✅ Keep | Minor updates |
| `AI Banner` | `widgets/dashboard_ai_banner.dart` | ✅ Keep | Token color adjustments |
| `WeatherHeroCard` | **NEW** | - | To create per design system specification |
| `WeatherMetricCard` | **NEW** | - | To create per design system specification |
| `SunDaylightCard` | **NEW** | - | New component for modern design |

---

## 2. Public API Specifications

### 2.1 `WeatherHeroCard` (NEW)
```dart
class WeatherHeroCard extends StatelessWidget {
  const WeatherHeroCard({
    super.key,
    required this.temperature,
    required this.condition,
    required this.locationLabel,
    required this.isDeviceLocation,
    this.rainProbability,
    this.isStale = false,
    this.onTap,
  });

  final double temperature;           // 34sp temp display
  final String condition;              // "Clear Sky"
  final String locationLabel;          // "Ramapuram, Kavali"
  final bool isDeviceLocation;         // true = blue gradient
  final int? rainProbability;          // Optional badge
  final bool isStale;                  // Amber "Stale" chip
  final GestureTapCallback? onTap;     // Full-bleed tap target
}
```

**Design Requirements:**
- Gradient hero: `teal (#0799B5) → dark (#103D2B)` for farm, `weatherBlue (#2169EF) → lighter` for GPS
- Full-bleed gradient with `CustomPainter` condition art overlay
- Temperature 64sp, white, letterSpacing -1.2
- Observation badge: white circle with gray text
- Tap ripple: `InkWell` with 18-radius borderRadius

### 2.2 `WeatherMetricCard` (NEW)
```dart
class WeatherMetricCard extends StatelessWidget {
  const WeatherMetricCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.unit = '',
  });

  final IconData icon;
  final String label;     // "Humidity", "Rain", "Wind"
  final String value;     // "85%", "--", "12 km/h"
  final String unit;
}
```

**Design Requirements:**
- Soft-mint background: `mint (#1FA37A)` at 0.10 alpha
- 2-col grid on narrow screens
- `FittedBox(scaleDown)` for values ≤ 1.5x text scale
- Icon 18–22dp, padding 16dp

### 2.3 `SunDaylightCard` (NEW)
```dart
class SunDaylightCard extends StatelessWidget {
  const SunDaylightCard({
    super.key,
    required this.sunrise,
    required this.sunset,
    required this.timezone,
  });

  final DateTime sunrise;    // UTC instant, formatted in farm timezone
  final DateTime sunset;
  final String timezone;    // IANA timezone ID
}
```

**Design Requirements:**
- Timeline with gradient fill (sun color)
- Before/during/after states (sun position relative to horizon)
- Times formatted using `formatSunTime` → `toFarmLocal`

---

## 3. State Management Map

| Component | State Source | Provider | Callbacks |
|---|---|---|---|
| `DashboardHeader` | `FarmProvider` | Context watch for farm count | On bell tap → notifications |
| `WeatherHeroCard` | `WeatherProvider` | Location key | Tap → `/weather` with extras |
| `WeatherCarousel` | `WeatherCarouselProvider` | Location-indexed cache | Auto-scroll via `Timer` |
| `FarmCard` | `FarmProvider` | Direct read | Tap → edit/delete |
| `CropOverview` | `CropRecommendationProvider` | Direct read | Empty → SeedlingIllustration |

---

## 4. Token Alignment Checklist

| Design Token | Current Usage | Change Needed |
|---|---|---|
| `primary` `#0B5737` | ✅ Used | None |
| `primaryDark` `#103D2B` | ✅ Used | None |
| `weatherBlue` `#2169EF` | ✅ Used in GPS cards | Align to weatherBlue token |
| `teal` `#0799B5` | ✅ Used in farm cards | Align to teal token |
| `mint` `#1FA37A` | ✅ Used | Ensure 0.10 alpha background |
| `backgroundLight` `#F5F8F5` | ✅ Used | None |

---

## 5. Implementation Steps (Ordered)

### Phase 1A: Weather Component Refactor
1. Create `widgets/weather/weather_hero_card.dart` (NEW)
2. Create `widgets/weather/weather_metric_card.dart` (NEW)
3. Create `widgets/weather/sun_daylight_card.dart` (NEW)
4. Update `dashboard_weather_carousel.dart` to use new components

### Phase 1B: Header & Brand
5. Update `dashboard_header.dart` to use SVG logo mark when available
6. Apply brand token alignments

### Phase 1C: Card & Metrics Alignment
7. Update `dashboard_farm_card.dart` token usage
8. Update `crop_overview.dart` empty state

### Phase 1D: Verification
9. `flutter analyze` → 0 issues
10. `flutter test` → 450/450 passing

---

## 6. Dependencies

| File | Imports |
|---|---|
| `weather_hero_card.dart` | `app/theme/app_colors.dart`, `weather/models/weather_model.dart` |
| `weather_metric_card.dart` | `app/theme/app_colors.dart` |
| `sun_daylight_card.dart` | `app/theme/app_colors.dart`, `core/utils/timezone_utils.dart` |
| `dashboard_weather_carousel.dart` | `widgets/weather/*.dart` |

---

## 7. Testing Strategy

Each new component will have a lightweight test covering:
- Text scale 1.0–2.0× without overflow
- Tap target ≥48×48dp
- Theme token application (light/dark)
- Accessibility semantics

Existing tests continue to pass unchanged (450 baseline).