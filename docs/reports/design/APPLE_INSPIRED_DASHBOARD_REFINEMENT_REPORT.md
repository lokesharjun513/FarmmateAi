# Apple-Inspired Premium Dashboard Refinement Report

**Date:** 2026-12-08
**Scope:** Flutter mobile home dashboard (`mobile/lib/features/dashboard/`)
**Status:** Complete — awaiting manual Android visual approval

---

## 1. Mandate

Refine the home dashboard to an Apple-inspired premium standard while
preserving all data logic, and stop for manual on-device approval.

**Final section order (strict):**

1. Compact brand header
2. Date and greeting
3. Weather carousel
4. Quick actions
5. My Farms
6. Crop Overview
7. Today's Farm Tasks
8. Ask FarmMate AI
9. Last updated

Floating bottom nav is fixed independently of scroll.

---

## 2. Design tokens applied

| Token | Value | Usage |
|---|---|---|
| Deep Forest | `#233D21` | Carousel card, bottom nav, brand tile |
| Olive | `#405B30` | Secondary accents |
| Fresh Leaf | `#87BD51` | Primary badge, active accents |
| Soft Sage | `#EDF3E8` | Icon tiles, avatar/bell circles |
| Canvas | `#F6F8F5` | Screen background |
| Primary Text | `#17251A` | Headings |
| Secondary Text | `#667568` | Supporting labels |
| Harvest Gold | `#E9B949` | Sunrise/sunset icons |

**Typography scale (summary):** greeting 29sp w600 (-0.5 tracking);
section headers 17sp w600; card titles 15–16sp w600; temperature 44sp w500
(-0.8 tracking); metrics 16sp w600 value / 11.5sp w400 label; supporting
12–13sp; nav labels 11sp w600/w500.

**Spacing:** 20dp horizontal padding, 24dp section gaps, 16–18dp card
padding, radii 24dp (cards) / 24–28dp (nav).

## 3. Design changes by section

### 3.1 Brand header + date/greeting (`dashboard_header.dart`)
- Removed unused day/night logic (`_hourOfDay`, `isDaytime`) — analyzer clean.
- Date renders in sentence case via the shared `formatLong()` (e.g.
  "Monday, 8 December"), falling back to the device date when no backend
  timezone exists (graceful degradation, no silent tz substitution).
- Greeting renders as two lines: `Hello,\nTest` — 29sp w600 deep-forest
  hierarchy with tightened letter-spacing.

### 3.2 Weather carousel (`dashboard_weather_carousel.dart`)
- Radius 24dp, padding 18dp, deep-forest surface, subtle 10% white dividers.
- Temperature 44sp w500; condition 15sp w500; role label ("Current
  Location" / "Farm Weather") 10sp w600 tracked caps-free; title 16sp w600.
- Metrics: three equal columns (humidity / rain chance / wind), value above
  label, inline units, `FittedBox` scale-down so large text scales cannot
  overflow (e.g. 320dp @ 1.3x).
- Sunrise/sunset: equal columns, correct rounded glyphs, harvest-gold icons.
- Rain icon replaced with `water_drop_rounded` (was a carrot-like glyph);
  other glyphs centralized in `dashboard_icons.dart` (`umbrella_rounded`,
  `water_drop_rounded`).
- Height is content-measured via an offstage probe (skeleton + worst-case
  content + error states) so the card grows with text scale and never clips.

### 3.3 Quick actions, My Farms, Crop Overview, Tasks, AI banner
- Quick actions: 52×52 soft-sage containers, 25dp glyphs, 12.5sp w500 labels.
- Farm cards: header 17sp w600, count 13sp w500, "View All" 13sp w600,
  44dp icon container, metrics 18sp w600 / 12sp w400.
- Crop overview: advice 13.5sp w600, crop name 15sp w600, empty state
  "Ready to grow?" 16sp w600.
- Tasks: tile titles w700→w600; empty state "No tasks for today" w800→w600
  with w400 supporting line; "View All" 13sp w600; status text 11sp w600
  (was 10.5 w800).
- AI banner: radius 24, 16.5sp w600 headline.

### 3.4 Bottom nav (`main_shell_screen.dart`)
- SafeArea insets `EdgeInsets.fromLTRB(20, 0, 20, 12)`; labels 11sp
  w600/w500; shadow softened (alpha 0.28→0.16, blur 20→14, offset y 8→5).
- Preserved `Center(heightFactor: 1, widthFactor: 1)` shrink-wrap — the
  body-collapse regression guard.

---

## 4. Weather carousel duplication — investigation & root cause

**Symptom:** a single-location carousel rendered the same card twice with
infinite paging enabled, and pagination dots appeared for one page.

**Root cause:** the `PageView.builder` used `itemCount: null` (infinite)
with `index % n` mapping. With `n == 1`, the modulus always returned 0, so
every adjacent page rendered the identical card — the "duplicate" was
infinite paging of a one-page deck. `_clampedInitialPage()` also computed
`n * 5000`, leaving the controller mid-deck.

**Fix (production code):**
- `itemCount: showEmpty || n < 2 ? 1 : null` — single location renders
  exactly one card; multi-location keeps smooth infinite paging.
- `_clampedInitialPage(n)` returns `0` for `n <= 1`, else `n * 5000`.
- Auto-scroll guard: skips entirely when `maxScrollExtent == 0` (single
  page cannot advance) and when `locations.length < 2`.
- Pagination dots hidden when `pages <= 1` (`if (pages > 1)`).

**Fix (test support):** `_PaginationIndicator` now takes `super.key`, and
the dashboard supplies `Key('carousel_pagination_indicator')` so tests can
assert dot visibility and count.

---

## 5. Changed files

Production (`mobile/lib/`):
- `features/dashboard/presentation/widgets/dashboard_header.dart`
- `features/dashboard/presentation/widgets/dashboard_weather_carousel.dart`
- `features/dashboard/presentation/widgets/dashboard_tasks_section.dart`
- `features/dashboard/presentation/widgets/dashboard_farm_card.dart`
- `features/dashboard/presentation/widgets/dashboard_quick_actions.dart`
- `features/dashboard/presentation/widgets/dashboard_section_header.dart`
- `features/dashboard/presentation/widgets/dashboard_ai_banner.dart`
- `features/dashboard/presentation/widgets/dashboard_crop_overview.dart`
- `features/dashboard/presentation/widgets/dashboard_icons.dart`
- `features/dashboard/presentation/screens/main_shell_screen.dart`
- `features/dashboard/presentation/screens/home_tab.dart` (order already 1–9)
- `app/theme/app_colors.dart` (Canvas `#F6F8F5`)

Tests (`mobile/test/`):
- `home_dashboard_test.dart` — updated expectations (two-line greeting,
  sentence-case date, scroll-to for below-the-fold slivers); covers
  section order, header alignment, farm cards, responsive matrix
  (320/360/390/412/480dp × 1.0/1.3/1.5 scale).
- `home_weather_fallback_test.dart` — two new targeted tests:
  - *single-context carousel renders one card and hides pagination*
    (single card, no dots, auto-scroll cannot advance past one card)
  - *multi-context carousel shows dots and swipes between contexts*
    (two dots, device card leads, swipe reveals farm card, dots correct)

> Workspace note: this workspace is a backup-derived copy; most dashboard
> widget files are untracked in the workspace git repo, so verification
> used `git status --short` and full-file reads rather than `git diff`.

---

## 6. Skills used

- `ui-ux-pro-max` — typography/color/spacing rationale, touch-target and
  responsive checks, pre-delivery checklist.
- `frontend-design` — restraint principles (one hero moment per card,
  quiet discipline elsewhere), sentence-case copy, no decorative excess.

---

## 7. Responsive verification

- Automated overflow test matrix: widths 320/360/390/412/480dp × text
  scales 1.0/1.3/1.5 — `no overflow across width and text-scale matrix`
  passes.
- Carousel temperature/metrics use `FittedBox(scaleDown)`; card height is
  content-measured, so larger text grows the card instead of clipping.
- Quick actions drop from grid to rows below the 15dp label-scale threshold.

---

## 8. Regression

| Gate | Result |
|---|---|
| `flutter analyze` | No issues found |
| `flutter test` (full suite) | **467/467 passed** |
| `git diff --check` | Clean (no whitespace errors) |

No tests were skipped; no analyzer issues were suppressed. Existing
fallback, retry, cache, timezone, and shell tests all pass unchanged.

---

## 9. Screenshots

Not available in this environment (no device/emulator attached). Manual
on-device screenshots are the next verification step.

---

## 10. Limitations & follow-ups

- The infinite-paging fix intentionally disables looping for a single
  location (a 1-page loop is the artifact itself). Multi-location
  infinite paging is unchanged.
- Reduced-motion is honored for auto-scroll; press feedback uses the
  platform default InkWell ripple within the 150–220ms transition band.
- The scheduler limitation documented in memory (timezone-based task
  scheduling) stands until Phase 05/06 — untouched per restrictions.

---

## 11. Restrictions honored

UI refinement only. No images, no photographic backgrounds, no new
illustration assets. No backend, database, or API changes; no timezone
logic changes. No canonical checkout synchronization, no APK build or
installation, no commit, push, or deployment.

**→ STOP: awaiting manual Android visual approval.**
