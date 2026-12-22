# Screen 01 — Home Dashboard: Final Premium Polish (Phase B)

**Scope:** Home dashboard only (`mobile/lib/features/dashboard/presentation/`).
No other screens, backend, migrations, scheduler, or FCM touched. No APK
built, no commit/push/deploy — the user builds and tests manually.

**Baseline:** 413 mobile tests passing before Phase B. **After:** 417
passing (413 original + 4 new regression tests).

---

## 1. What changed

### Design tokens (`home_tab.dart`)
- Horizontal padding 20 → **16dp**; section gap 16 → **20dp**.
- Header date typography: 11 → 12px, letter-spacing 0.5 → 0.4 (readability).
- Rest of the token set (primary #0B5737, dark green #103D2B, bg #F5F8F5,
  surface #FFFFFF, text #101B15/#647067, radius 16–20, minimal shadows) were
  already applied in Phase A; only the two deltas above changed now.

### Weather carousel (`dashboard_weather_carousel.dart`) — content-driven height
- **Offstage measurement probe:** a worst-case card (long condition, 34°C,
  100% humidity/rain, wind 1, sun rise/set, freshness line, plus skeleton,
  error and unavailable variants in a `Stack` — sized to the tallest) is laid
  out offstage at the real card width and measured post-frame. The PageView
  height adopts the measured height, so the carousel grows with text scale and
  never clips (`_scheduleMeasure` sets state only when the delta > 0.5px).
- Real card width formula matches the PageView: `(screenW − 32) × 0.88 − 10`.
- Temperature row is now `Flexible` + `FittedBox(scaleDown)` so "34°C" scales
  down gracefully on narrow screens / large text scales instead of overflowing.
- Header labels: **"Current Location • village"** (GPS card) vs
  **"Farm Weather • Primary • village"** / **"Farm Weather • village"**;
  stale chip amber, chevron, sunrise/sunset metric when available, freshness
  line ("Updated 5m ago"). Redundant badges and repeated location names removed.
- Weather API contracts, coordinate-keyed cache, 30-min stale guard,
  auto-scroll (5s), manual swipe pause + 8s resume, and timezone logic are
  unchanged.

### My Farms header (`dashboard_farm_card.dart`)
- Trailing count chip + "View All" button wrapped in `Flexible` +
  `FittedBox(scaleDown)`; chip text ellipsizes. Overflow-proof at 320dp /
  1.5× text scale (was overflowing by 6.5px).
- Farm card address shortened to village + district (e.g. "Ramapuram, Nellore").

### Crop Overview empty state (`dashboard_crop_overview.dart`)
- Replaced the tall empty card with a compact premium horizontal card: seedling
  illustration left, "No active crop yet" + "Plan a season for stage-wise
  guidance.", solid dark-green **Plan a Crop** button (full-width below 360dp).

### Today's Tasks empty state (`dashboard_tasks_section.dart`)
- Replaced the large centered empty card with a compact horizontal card:
  calendar icon in a soft green circle + "No tasks for today" / "You're all
  caught up." Rendered only when the request succeeds with no tasks.

### Ask FarmMate AI banner (`dashboard_ai_banner.dart`)
- Subtitle now exactly **"Get guidance on crops, pests and weather."**
  (dark-green gradient banner, clear arrow, no external images — unchanged).

### Bottom nav (`main_shell_screen.dart`)
- Selected state now uses a **subtle mint** (`AppColors.primarySurface`)
  indicator with `primaryDark` icon/label; icon sizes (23) and labels (11px)
  consistent across all five destinations; system nav insets respected via
  `SafeArea`.

### §9 repeated-section investigation
- Source builds each section exactly once. Prior screenshot duplication was a
  scroll artifact. Verified by a new **tall-viewport test** (390×4000) that
  asserts each section header `findsOneWidget`.

---

## 2. New regression tests (4, in `mobile/test/home_dashboard_test.dart`)

| Test | Covers |
| --- | --- |
| `no overflow across width and text-scale matrix` | **§12** widths 320/360/390/412/480 × scales 1.0/1.3/1.5 — `takeException()` null at top and after scrolling to bottom. **Found and fixed two real overflows** (carousel temp row at 320/1.3; My Farms header at 320/1.5). |
| `each dashboard section appears exactly once in tall view` | **§9** — all sections `findsOneWidget` in a 4000px-tall viewport. |
| `carousel shows Current Location label for device card` | **§4** — device card header label with a resolved GPS location. |
| `carousel shows Farm Weather label for farm cards` | **§4** — farm card header label (hit-testable, excludes the offstage probe copy). |

---

## 3. Verification results

- `flutter test` — **417/417 pass** (413 baseline + 4 new).
- `flutter analyze` — 0 errors; 12 `withOpacity` deprecation infos are
  pre-existing in untouched files (`crops_tab.dart`, `seedling_illustration.dart`).
- `git diff --check` — clean (only CRLF line-ending warnings from git).
- No backend, migrations, scheduler, or FCM files modified.
- No APK built; nothing committed or pushed.

---

## 4. Remaining limitations (unchanged)

- Carousel auto-scroll pauses while the user is reading (8s resume) — by
  design.
- Sun rise/set only shows when the backend supplies them; otherwise the metric
  row renders three columns.
- The offstage probe is laid out offscreen each frame; overhead is small
  (one extra card layout) and it is not painted.
- "Theme" and "Settings" menu items on Profile remain no-ops (out of scope for
  Screen 01).
- GPS resolution still depends on device permission; when denied, only farm
  cards render (device card omitted intentionally).

---

## 5. Constraints honored

- Polish limited to the Home dashboard (widgets + bottom nav selected state).
- No timezone behavior changed (dashboard.timezone → farm.timezone fallback
  untouched; dates still use `farmLocalToday`).
- No fabricated weather/farm data added anywhere in lib/.
- Stop after implementation + verification — user builds and tests manually.
