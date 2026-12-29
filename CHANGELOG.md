# Change log

## Frozen release — 1.0.8+27 (2026-12-29)

- Fixed hourly forecast temperature formatting to emit Unicode U+00B0 (`°`) via
  the shared `_temperatureValue` formatter; root cause was a literal `?` in
  `_HourlyForecastSection`, not API, localization or font rendering.
- Sized hourly forecast cards to their tallest content (136dp minimum height,
  70dp width) to eliminate Telugu unavailable-rain-probability vertical overflow
  without truncation or layout redesign.
- Added multilingual temperature formatting tests and 48 responsive cases
  across three languages, five widths and three text scales.
- Production arm64-v8a APK `FarmMate-AI-1.0.8-27-PRODUCTION.apk`
  (SHA-256 `A772FD4119B28AA6A380B0A55ABA8B3E8DB46AA3AEDEE27C3307A899C8FAD764`)
  installed in place on RMX3031 with existing session and data preserved.
- Commits `970a616`, `b95ba6b`, `8027ede` pushed to `origin/main`.

## 1.0.7+26 (2026-12-29)

- Controlled production release with confirmed Super Admin TOTP enrollment,
  narrow AI Gateway RBAC seed (`ai_gateway.view`, `ai_gateway.manage`), and
  weather verification. Identified hourly temperature `?` defect on device.

## 1.0.6+25 (2026-12-28)

- Weather Details redesign, coordinate-based forecast mapping, rain probability
  separation and premium home dashboard refinements. Debug-signed production
  endpoint APK retained for internal in-place testing.

## 1.0.1 / 1.0.5 pilot history

- Crop journey/Tasks separation: Crops shows the read-only crop journey and
  Tasks owns activity execution, with exact farm/crop navigation and live
  synchronization.
- Database credential rotation and TLS (`sslmode=require`); client-to-pooler
  TLS verified.
- Release candidate repository cleanup, PII redaction, signing preparation and
  Phase 8 readiness work.
- Limitations at that time: debug signing (internal only), free-tier Render
  sleeps so scheduled notifications are not reliable without `SCHEDULER_ENABLED`
  on an always-on instance, Firebase/Maps credentials not configured.

Backend package and mobile build versions are independent. Authoritative
verification and unresolved release gates are in
[docs/reports/FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md](docs/reports/FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md).
