# Screen Review 01 — Home Dashboard

> Premium farmer-first redesign of the Home dashboard.
> Implements the shared design system (`docs/ui-ux/FARMER_FIRST_PREMIUM_DESIGN_SYSTEM.md`)
> on this screen only. All other screens are untouched.

---

## 1. Section order (exactly 9)

1. **Header** — clean/open, no enclosing card. Brand row (logo tile +
   "FarmMate AI" + "Let's grow better today."), notification bell, profile
   avatar. Below: date row (sun/moon icon + geographical local date), then
   greeting ("Hello, {firstName}").
2. **Weather carousel** — GPS blue card + farm teal cards, 3 metrics
   (Humidity / Rain / Wind) in wide tiles + separate Sunrise/Sunset row.
3. **Quick Actions** — Add Crop, Add Farm, Farm Tasks, Ask AI. One row of
   4 at default text scale; 2×2 grid at large text scales.
4. **My Farms** — header with farm count + "View All"; white farm cards
   with metric rows (icon + number + label).
5. **Crop Overview** — soft green empty state "Ready to grow?" with
   "+ Add Crop" primary button.
6. **Today's Farm Tasks** — type-specific task icons, check icon when done.
7. **Ask FarmMate AI** — deep green banner, "Your personal farming
   assistant.", no fake voice controls.
8. **Bottom navigation** — Home / Farms / Ask AI / Crops / Profile.
9. Order is fixed and asserted by tests.

---

## 2. Visual spec per section

### Header
- Logo tile 44×44, `primary` fill, radius 14, shadow `primary` @ 0.22.
- Notification bell: 42×42 circle, `primary` @ 0.08 fill, honest snackbar
  ("Notifications are not available yet.") — no fake badge.
- Profile avatar: circle with initials on `primarySurface`, border `primary`
  @ 0.16.
- Date: `farmLocalToday(timezone)` when the backend supplied a timezone,
  else device date; sun/moon icon from the timezone hour (06–18 = sun,
  `warning`; else moon, `teal`).

### Weather carousel
- Device card gradient `#2169EF` → `#4FA0F5`; farm card gradient
  `#087F91` → `#0799B5`; radius 18; shadow at gradient start @ 0.25.
- Metric tiles: white @ 0.18 fill, radius 12, vertical padding 8, icon 18
  white, value 13 w800, label 10 white70.
- Sunrise/Sunset row: same tile treatment, 6px gap.
- Auto-scroll 5s / 500ms transition; pauses on drag, resumes after 8s idle;
  disabled under reduced motion or when backgrounded.
- Keep-alive: the carousel stays mounted when scrolled out of view, so it
  never re-resolves GPS or refetches on scroll-back (regression-tested).
- Height is measured from an offstage probe (skeleton + worst-case content +
  unavailable + error), so nothing clips at large text scales.

### Quick actions
| Tile | Icon | Tint bg | Accent |
|---|---|---|---|
| Add Crop | `spa_outlined` | `primarySurface` | `primaryDark` |
| Add Farm | `agriculture_outlined` | `weatherBlue` @ .08 | `weatherBlue` |
| Farm Tasks | `calendar_month_outlined` | `accentAmber` @ .14 | `warning` |
| Ask AI | `smart_toy_outlined` | `mint` @ .10 | `mint` |

Grid switch: when `textScaler.scale(11.5) >= 14` (i.e. large text scale)
the row becomes a 2×2 grid with 10px gaps.

### Farm cards
- White (`surfaceLight`), border `borderLight`, shadow `primaryDark` @ 0.05
  blur 16 offset (0,7), radius 22, padding 18.
- Header: 48×48 `primarySurface` icon tile (tractor, `primary`), name
  16 w800, location (village + district shortened), "Primary" chip when
  primary, three-dot menu.
- Metrics: `Row` of `Expanded(FittedBox(scaleDown))` rows — Land (only when
  > 0; whole number when integral, e.g. "1 Acres"), Crops (active count),
  Tasks (pending count). Icon 15 in 28×28 `primarySurface` tile, value
  14 w800 `primaryDark`, label 12 w600 `textSecondary`.

### Crop overview empty state
- `primarySurface` fill, border `primary` @ 0.10, radius 22, **no shadow**.
- Title "Ready to grow?" (`primaryDark`, 18 w800), subtitle "Add your crop.
  We'll guide you from sowing to harvest.", primary button "+ Add Crop"
  (`primaryDark`).

### Tasks section
- Title "Today's Farm Tasks".
- Icons: irrigation → `water_drop_rounded` on `weatherBlue` @ .12; fertilizer
  → `eco_rounded` on `primarySurface`; pest → `bug_report_rounded` on
  `accentAmber` @ .14; harvest → `shopping_basket_rounded` on
  `accentAmber` @ .14; default → `schedule_rounded` on `surfaceMuted`.
  Completed tasks show `check_rounded` on `primarySurface` with `success`.

### Ask FarmMate AI banner
- Deep green (primary-based) gradient, subtitle "Your personal farming
  assistant.", arrow affordance. No mic/voice UI.

### Bottom navigation
- Labels: Home, Farms, Ask AI, Crops, Profile.

---

## 3. Responsive verification matrix

Run against `home_dashboard_test.dart` (responsive tests) with no overflow
exceptions at every combination:

| Width | 1.0× | 1.3× | 1.5× | 2.0× |
|---|---|---|---|---|
| 320 | ✅ | ✅ | ✅ | ✅ |
| 360 | ✅ | ✅ | ✅ | ✅ |
| 390 | ✅ | ✅ | ✅ | ✅ |
| 412 | ✅ | ✅ | ✅ | ✅ |
| 480 | ✅ | ✅ | ✅ | ✅ |

Notes:

- Quick actions switch to 2×2 before 360dp @ 1.3× would overflow.
- Farm metric rows scale down via `FittedBox` before any overflow (e.g.
  320dp @ 1.3×).
- Weather card content height grows with text scale via the offstage
  measurement probe; the PageView never clips.

---

## 4. Functional coverage (tests)

| Behavior | Test file |
|---|---|
| Header greeting, name, date, sun/moon | `home_dashboard_test.dart` |
| Notification bell → honest snackbar, no badge | `home_dashboard_test.dart` |
| Weather carousel loads device + farm cards once | `home_weather_fallback_test.dart` |
| Fallback weather requested only once across rebuilds/scroll | `home_weather_fallback_test.dart` |
| Failed fallback → unavailable card; retry recovers | `home_weather_fallback_test.dart` |
| Keeps last observation when a later fetch fails | `home_weather_fallback_test.dart` |
| Carousel loads farm cards regardless of dashboard weather | `home_weather_fallback_test.dart` |
| Quick actions tap targets navigate | `home_dashboard_test.dart` |
| Farm card metrics (Land/Crops/Tasks), Primary chip, menu | `home_dashboard_test.dart` |
| Crop overview empty state text + Add Crop button | `home_dashboard_test.dart` |
| Tasks section title + type icons + completed check | `home_dashboard_test.dart` |
| Ask AI banner subtitle | `home_dashboard_test.dart` |
| Bottom nav labels & switching (Home/Farms/Ask AI/Crops/Profile) | `home_dashboard_test.dart`, `main_shell_provider_regression_test.dart` |
| Weather detail regression (unchanged screen) | `weather_detail_regression_test.dart` |
| Dashboard truth states (loaded/empty/error) | `dashboard_truth_states_test.dart` |

---

## 5. Verification status

- `flutter test` on the dashboard batch: **69/69 pass** (home_dashboard,
  home_weather_fallback, main_shell_provider_regression,
  dashboard_truth_states, weather_detail_regression).
- `flutter analyze`: clean (only pre-existing `withOpacity` infos in
  `crops_tab.dart` / `seedling_illustration.dart`, untouched by this work).
- `git diff --check`: clean (no whitespace errors).

---

## 6. Out of scope (unchanged)

Weather Details screen, crop recommendation screens, all backend APIs,
database schemas/migrations, scheduler and FCM, other tabs' internals.
No commits, pushes, builds, or deploys were made.
