# FarmMate premium dashboard redesign

## Summary

Refined the existing Liquid dashboard rather than creating a parallel screen.
The update gives the dashboard a restrained paddy/sage visual system, stronger
header hierarchy, a localized device-clock date/time, and the approved amber
notification control. The weather carousel now resolves condition and
farm-local day/night palettes from the existing weather facts and solar times,
uses palette-matched text and metric colors, and allows additional card height
for accessibility text scaling.

Existing dashboard providers, navigation, weather refresh/cache behavior,
startup animation, and production safeguards remain the source of truth.
No new package or backend/database/signing configuration was added.

## Data and behavior

- Current weather, humidity, rain probability, wind, sunrise, sunset, and
  update time continue to come from the existing weather payload.
- Unknown weather or solar phase uses a neutral palette; no condition is
  inferred to be sunny.
- The new weather palette test checks WCAG AA contrast at both gradient ends.
- The dashboard keeps the device-local greeting clock separate from the
  selected farm's solar phase.
- The current backend dashboard schema does not provide reliable crop-specific
  irrigation/spray recommendations. No such agricultural advice was fabricated
  as part of this visual pass.

## Validation

- `dart format` — scoped dashboard and test files.
- `flutter analyze` — clean.
- `flutter test test/home_dashboard_test.dart` — passed, including responsive
  width/text-scale coverage.
- `flutter test --update-goldens test/home_dashboard_test.dart --plain-name
  "premium dashboard visual evidence - phone"` — passed and created the
  deterministic 390×844 mocked-dashboard capture at
  `docs/screenshots/Premium_Dashboard_Redesign/dashboard_390x844.png`.
- `flutter test test/weather_theme_resolver_test.dart
  test/weather_theme_screen_test.dart test/home_dashboard_test.dart` — initially
  exposed header date-format and large-text sizing mismatches; those were
  corrected and the dashboard suite passed afterward.
- `flutter test` — 1,132 passed; only the two documented crop-overview golden
  tests failed. The new dashboard screenshot and focused dashboard/weather
  tests passed; the crop goldens were left unchanged.
- The two documented crop-overview golden failures remain out of scope. Only
  the dashboard screenshot and the changed header/greeting goldens were
  refreshed; crop-overview baselines were not updated.

## Release and visual evidence

Version remains `1.0.6+25`. No APK was built or installed, and there was no
push, deploy, backend change, or signing/package change. The previously
verified production APK was not touched.

The screenshot is a deterministic widget-test capture, not a production-device
capture. Physical-device review remains a release check.
