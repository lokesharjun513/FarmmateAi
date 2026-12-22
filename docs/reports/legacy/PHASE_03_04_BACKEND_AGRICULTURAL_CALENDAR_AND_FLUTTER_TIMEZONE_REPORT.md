# Phase 03 & Phase 04 Implementation Report

**Farmate AI — Backend Agricultural Calendar + Flutter Location-Based Timezone**

Date: 2026-12-07 | Branch: `main` (working tree, **nothing committed**)

---

## 1. Scope

| Phase | Title | Status |
|-------|-------|--------|
| 03 | Backend Agricultural Calendar (farm-local dates end-to-end) | ✅ Complete |
| 04 | Flutter Location-Based Timezone (client-side farm-local dates) | ✅ Complete |

Restrictions honoured: the scheduler was **not** rewritten, scheduled FCM reminders were **not** implemented, no screens were redesigned, production Supabase was **not** touched, no migrations were executed, no APK was built/installed, the running backend was **not** started/restarted, nothing was committed/pushed/deployed.

---

## 2. Phase 03 — Backend (recap of delivered work)

### 2.1 Central timezone resolution — `app/core/timezone_utils.py`
- `farm_today(farm) -> date | None` — resolves the farm's **"today"** using, in order:
  1. persisted `farm.timezone` (IANA), else
  2. `timezonefinder` from farm coordinates, else
  3. `None` — **never** a silent fallback.
- Callers use `farm_today(farm) or date.today()` only after the policy decision.

### 2.2 Farm-local dates applied across services
- **crop_season service** — sowing/harvest expectations, season framing, durations computed on farm-local calendar.
- **crop_stage service** — stage windows, day counts, "started/completed" timestamps compared on farm-local dates.
- **activity service** — scheduled dates, overdue/today frames, due-in-N-days logic on farm-local dates.
- **AI advisory / recommendation context** — recommendation date context (sowing window, season) built from farm-local "today".
- **dashboard service** — farm-local aggregation for home stats (tasks due today, crop age, etc.).

### 2.3 Missing-timezone policy (Phase 03)
- A farm with no resolvable timezone gets UTC-persisted instants and explicit `None`/fallback semantics; no guessed timezone is ever assigned.
- Tests cover the resolution order and the no-guess policy.

### 2.4 Backend tests
- Full `pytest` suite: **1747 passed** (includes new Phase 03 tests: timezone utils, services, policy, frozen-clock farm-local date tests).

---

## 3. Phase 04 — Flutter

### 3.1 Timezone utilities — `mobile/lib/core/utils/timezone_utils.dart` (new)
- `utcNow()` — single source of "now" (UTC) for consistent, overrideable behavior.
- `ensureTimeZonesInitialized()` — lazy, idempotent sync init of the embedded IANA database (`timezone` package 0.10.1).
- `toFarmLocal(DateTime instant, String? ianaTimezone)` — converts a UTC instant to the farm's wall clock via IANA (DST-correct). Returns the instant unchanged for null/unknown timezone (never throws, never guesses).
- `farmLocalToday(String? ianaTimezone, {DateTime? now})` — returns the farm-local **date** (`Date`), correct even across the UTC-vs-farm-local calendar boundary.
- `Date` — pure year/month/day value with `formatShort()` ("07 Dec 2026"), `formatLong()` ("MONDAY, 07 December"), and `weekday` via **Zeller's congruence (corrected — see 3.5)**.

### 3.2 Dependency & app bootstrap
- Added `timezone: ^0.10.0` to `mobile/pubspec.yaml` (resolved `0.10.1`).
- `main.dart` initializes the IANA database once at startup, guarded by try/catch.

### 3.3 Home dashboard farm-local date (#39)
- Backend `FarmCard` (dashboard) now carries `timezone` (IANA identifier) resolved server-side.
- Mobile `FarmDashboard` model parses `timezone`; `home_tab.dart` header renders `farmLocalToday(farmTimezone)?.formatLong()`, falling back to the device-formatted date only when the farm has no timezone.

### 3.4 Crop planning screen default dates (#41)
- `crop_create_screen.dart` — default sowing date is **farm-local today** (`farmLocalToday(farm.timezone)`), falling back to device today only when the farm has no timezone; a passed-in `initialSowingDate` still wins.
- `add_crop_screen.dart` — selecting a farm sets the default sowing date to that farm's local today; a **manually picked** date is never overwritten by later farm selection (tracked via `_dateManuallyPicked`).

### 3.5 Fixes surfaced during implementation
- `Date.weekday` (Zeller) was found to be incorrect for some dates (non-standard month term / full-year `k`); replaced with the standard Gregorian Zeller congruence and verified against known calendar facts (e.g. 2000-01-01 Saturday, 2026-12-07 Monday).

### 3.6 Weather dashboard/details formatting (#40) — verified, no change needed
- Audit confirmed `weather_detail_screen.dart` `_wallClock`/`_formatTime` render each value's **own** UTC offset (`dt.timeZoneOffset`), not the device zone; `_formatRelative` is instant-correct. No hardcoded offsets in code. Existing offset-aware sun-time test retained. (Note: in a UTC test environment `DateTime.parse` normalizes offset strings to UTC, so the own-offset rendering is not variable in-process there; it is verified by construction and documented.)

---

## 4. Date formatting rules (Phase 04)

| Context | Format | Source |
|---------|--------|--------|
| Home header date | `MONDAY, 07 December` (uppercase weekday) | `Date.formatLong()` / fallback |
| Crop/sowing date fields | `7 Dec 2026` (day month year) | `crop_form_utils.formatDate` |
| Weather sun times | `h:mm AM/PM` in the value's own offset | `_formatTime` |
| Weather "Updated X ago" | relative | `_formatRelative` |

No `DateTime.toLocal()` anywhere in app code; no hardcoded `+05:30`/`+5:30` offsets (matches are comments only).

---

## 5. Test verification

| Suite | Result |
|-------|--------|
| Backend `pytest` (full) | **1747 passed** (1 deprecation warning, pre-existing) |
| Flutter `flutter test` (full) | **363 passed** |
| `flutter analyze` | 12 issues, all pre-existing `withOpacity` deprecation **info** lints in untouched files (`crops_tab.dart`, `seedling_illustration.dart`); zero errors/warnings from Phase 04 changes |
| Grep: hardcoded offsets in `mobile/lib` | none (2 comment mentions) |
| Grep: `toLocal()` in `mobile/lib` + tests | none (2 comment mentions) |
| Grep: backend hardcoded offsets | none in code (test fixtures/comments only) |

### New tests added (Phase 04)
- `test/timezone_utils_test.dart` (new): 18 tests — UTC now, idempotent init, null/empty/unknown timezone passthrough, Kolkata +05:30 conversion, UTC→farm-local date rollover, DST summer/winter (New York), negative offset (LA), farm-local today with injected instants (incl. DST boundary), `Date` formatShort/formatLong/weekday (known calendar dates)/equality.
- `test/dashboard_model_test.dart`: +3 timezone parsing tests (present / absent / blank → null).
- `test/add_crop_screen_test.dart`: +4 — farm-select defaults to farm-local today, no-timezone keeps device today, switching farms updates default per-farm, manual pick survives later selection.
- `test/crop_create_screen_test.dart`: +1 — default sowing date is farm-local today when farm has a timezone.

(26 new tests total.)

---

## 6. Known limitations (unchanged, per instructions)

- The **global 6 AM scheduler remains a known limitation** until Phase 05/06 — we do **not** claim scheduler timing was fixed in Phase 03/04. The dispatch architecture note lives in `docs/reports/legacy/FARM_LOCATION_TIMEZONE_AND_SCHEDULER_AUDIT.md`.
- Farms without a resolvable timezone show device-local fallback dates (policy mirrors backend `None` semantics; no guessing).
- Scheduler-driven FCM reminders remain out of scope.

---

## 7. Files touched (working tree, uncommitted)

**Backend:** `app/core/timezone_utils.py` (Phase 03), `app/modules/{crop_season,crop_stage,activity}/service.py`, `app/modules/ai_engine/*`, `app/modules/crop_recommendation/*`, `app/modules/dashboard/{schemas,service}.py` (+FarmCard.timezone), plus tests.

**Mobile:** `pubspec.yaml`, `lib/main.dart`, `lib/core/utils/timezone_utils.dart` (new), `lib/features/dashboard/data/models/dashboard_model.dart`, `lib/features/dashboard/presentation/screens/home_tab.dart`, `lib/features/crops/presentation/screens/{crop_create_screen,add_crop_screen}.dart`, and tests above.

---

## 8. Next steps (for approval)

1. Review this report and the working tree.
2. On approval: Phase 05 (scheduler/timezone-aware dispatch) can be planned; commit/push of Phases 03+04 only once explicitly authorized.
