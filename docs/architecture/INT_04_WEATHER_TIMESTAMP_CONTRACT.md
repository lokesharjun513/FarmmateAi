# INT-04 WEATHER TIMESTAMP CONTRACT

## 1. Purpose
Defines how weather timestamps are produced (backend), serialized (wire), parsed (Flutter), and converted to display time (geographical IANA timezone). Prevents the observed Vasili-AP bug (all times shifted −5:30h) and any future double-conversion or device-timezone leakage.

## 2. Root Cause (recap)
1. Backend serializes **aware** datetimes (e.g. `2026-12-03T06:22:00+05:30`).
2. Dart `DateTime.parse` discards the offset → `isUtc` true, `timeZoneOffset` 0.
3. Old `_wallClock` rendered `dt.timeZoneOffset` (always 0) → UTC wall clock shown on any device not in the observation zone.

**Fix:** mobile converts the parsed instant into the requested geographical zone via `toFarmLocal(dt, weather.timezone)` (IANA, DST-safe, null-safe). No blind `+05:30`, no `DateTime.toLocal()` authority.

## 3. Field-by-Field Contract
| Field | Backend origin | Wire format | Mobile handling |
|---|---|---|---|
| `last_updated` | WeatherAPI local string + `location.tz_id` → ZoneInfo aware datetime | RFC 3339 w/ offset (`...+05:30`) | `DateTime.parse` → `toFarmLocal(dt, weather.timezone)` |
| `sunrise` / `sunset` | `_parse_astro_time` (same pattern) | same | same |
| `fetched_at` | `datetime.now(timezone.utc)` at fetch time | ISO 8601 UTC (`Z`/`+00:00`) | parse → relative `Fetched Xm ago` (fetch time, distinct from observation) |
| `timezone` | WeatherAPI `location.tz_id` (IANA) | string | IANA conversion + abbreviation chip (`tzAbbreviation`) |
| `last_updated`/`fetched_at` null | tolerated | null | hidden/`--` states |

Date-only agricultural values (sowing/harvest) remain date-only — never timezone-converted.

## 4. Conversion Rules
- Provider-local clock strings → interpret in **provider's** IANA `tz_id` (ZoneInfo) → aware UTC instant.
- Display: aware instant → convert **once** into requested geographical zone (GPS-resolved for the device card; farm zone for farm cards).
- `fetched_at` is always UTC; displayed relative, never zone-shifted.
- No hardcoded offsets anywhere; DST handled by IANA DB on both sides (e.g. `America/New_York` alternates EST/EDT).

## 5. Before / After Examples
| Scenario | Before (buggy) | After (contract) |
|---|---|---|
| IST observation, 06:22 UTC | device UTC wall clock 00:52 (any zone) | 06:22 IST (`+05:30`) |
| Sunrise in Kolkata | 12:54 AM (UTC) | 6:24 AM IST |
| Sunset in Kolkata | 12:11 PM (UTC) | 5:41 PM IST |
| Same instant on NY device | same UTC wall clock | 4:15 PM IST if zone=Asia/Kolkata; 5:45 AM EST if zone=America/New_York |
| Fetch time | shown as observation | `Fetched 2m ago` (UTC-relative) |

## 6. Independent Contexts
Each context (GPS / per-farm) carries: source, farmId, lat/lng, location name, authoritative tz, observation timestamp, last-successful-fetch timestamp, measurements, sunrise/sunset, forecast. Cache keyed per coordinate pair; shared cache allowed for identical coords, but identity/labels/refresh state remain per-context. GPS never overwrites farm; no cross-farm overwrite.

## 7. Fresh Refresh Semantics
- `bypass_cache=true` → 30s module-level rate-limit per coordinates; bypasses fresh TTL but keeps in-flight dedup + stale fallback.
- Mobile `refreshCurrentWeather({forceRefresh})` returns `(weather, wasStale)`; stale = cache hit older than freshness window (banner: "Showing last available weather data…") — never reported as fresh.
- `fetched_at` always stamped on real fetch; last-successful timestamp updated only on success; previous data preserved on failure.

## 8. Edge Cases
- **DST transitions:** IANA conversion on both ends.
- **Local midnight:** date changes follow the geographical zone, not device/server.
- **Unresolved tz:** no timezone → device-local date for header/sowing defaults (see INT-04 report §3 fixes); never UTC/silent farm time.
- **Invalid IANA:** fallback to unchanged instant; backend greeting falls back to server-local.
- **Provider vs requested tz differ:** provider `tz_id` authoritative for parsing provider-local fields; requested zone authoritative for display.
