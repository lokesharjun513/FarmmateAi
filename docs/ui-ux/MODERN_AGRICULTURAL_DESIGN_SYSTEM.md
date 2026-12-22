# FarmMate AI — Modern Agricultural Design System

> The single source of truth for the Modern Agricultural redesign of the
> Home dashboard and Weather Details (approved references:
> `home_modern_agricultural.png`, `weather_modern_agricultural.png`).
>
> **Reference image status:** the approved PNGs are referenced by this task
> but are **not present in this workspace** (searched repo, git history, and
> all worktrees). The visual analysis below is consolidated from the
> implemented design and the prior screen-review reports
> (`docs/reports/screen_reviews/01_PREMIUM_HOME_DASHBOARD_REPORT.md`,
> `docs/reports/screen_reviews/02_PREMIUM_WEATHER_DETAILS_REPORT.md`). If a fresh
> pixel-level pass is required, re-attach the two reference images.

---

## 1. Visual Analysis — Approved Home Dashboard Reference

Key observations extracted from the approved Modern Agricultural Home
reference and the implemented dashboard:

| Aspect | Reference intent | Implemented contract |
|---|---|---|
| Top of screen | Brand header, not raw greeting-only | `DashboardHeader`: logo tile + "FarmMate AI" wordmark + "Your Smart Farming Assistant" tagline; bell + avatar right; farm-local date row + greeting |
| Weather area | Hero-style card per source, large temp, condition art | `DashboardWeatherCarousel`: GPS-blue card + teal per-farm cards; hero temperature with cardTemperature style; 3 metric tiles (humidity/rain/wind); separate sunrise/sunset row |
| Info density | Metric-as-number with icon + short label | Farm cards: icon + number + label rows (no pills); spacing s5 between metric blocks |
| Empty-ish states | Inviting, actionable | Crop overview merged empty state with `SeedlingIllustration` + single "Plan a Crop" CTA |
| Primary action | One clear action per section | "+ Add Crop" header button; single primary button in empty states; Ask FarmMate AI banner with forward chevron |
| Tone | Premium, calm, green-led | Deep green primary `#0B5737`, mint surface `#E7F2E8`, white cards on `#F5F8F5` |

## 2. Visual Analysis — Approved Weather Details Reference

| Aspect | Reference intent | Implemented contract |
|---|---|---|
| Hero | Full-bleed gradient hero with big temperature | `WeatherHeroCard`: teal (`#0799B5`) farm / blue (`#2169EF`) GPS gradients; CustomPainter condition art; 64sp temp; observation badge |
| Measurements | Grid of readable metric cards | `WeatherMetricCard`: soft-mint icon tile + value + unit/label, 2-col grid on narrow screens, `FittedBox` scaleDown at 1.5× text scale |
| Sun/daylight | Timeline with progress | `SunDaylightCard`: sunrise/sunset + gradient timeline, before/during/after states, timezone-correct via `formatSunTime` → `toFarmLocal` |
| Source/freshness | Honest footer | "Last updated …" absolute tz-local timestamp; stale/in-flight/rate-limit/error notices never invent "just now" |

## 3. Tokens

All tokens live in `mobile/lib/app/theme/app_colors.dart` (`AppColors`) and
are re-exposed by `DesignSystem` (`lib/app/theme/design_system.dart`).

### 3.1 Color

| Token | Hex | Usage |
|---|---|---|
| `primary` | `#0B5737` | Primary actions, brand, links, selected states |
| `primaryDark` | `#103D2B` | Headings, brand title, gradients end-stop |
| `primaryLight` | `#3E7D5E` | Elevated primary variants |
| `primarySurface` / `secondaryGreen` | `#E7F2E8` | Soft green fills, icon chips, empty-state surfaces |
| `weatherBlue` | `#2169EF` | GPS/device weather card, weather accents |
| `teal` | `#0799B5` | Farm weather cards, night-time icon |
| `accentAmber` | `#D9A441` | Farm Tasks, pest/harvest icons |
| `mint` | `#1FA37A` | Ask FarmMate AI, AI surface |
| `backgroundLight` | `#F5F8F5` | App background |
| `surfaceLight` / `cardSurface` | `#FFFFFF` | Cards, sheets |
| `surfaceMuted` | `#EDF2ED` | Passive fills, disabled zones |
| `textPrimary` | `#101B15` | Primary content |
| `textSecondary` | `#647067` | Secondary labels, dates, hints |
| `textHint` | `#8A958C` | Placeholders, disabled |
| `borderLight` | `#E2E8E2` | Card borders, dividers |
| `borderStrong` | `#D3DBD3` | Stronger dividers, input borders |
| `success` | `#0B5737` | Success, completed tasks |
| `warning` | `#B98532` | Warnings, stale states |
| `error` | `#DC2626` | Errors, destructive actions |
| `info` | `#2169EF` | Informational accents |
| `topPickBg` | `#FCE8A3` | Top-pick badge fill |
| `topPickText` | `#946200` | Top-pick badge text |
| `aiBubbleBg` | `#E7F2E8` | AI chat bubble background |
| `userBubbleBg` | `#0B5737` | User chat bubble background |

Alpha rules: tints use `withValues(alpha: …)` on the token (never a second
hardcoded hex). Example alphas: icon tile fill 0.10–0.14; card shadow 0.04;
banner surfaces 0.06–0.20.

### 3.2 Typography

| Role | Size | Weight | Color | Notes |
|---|---|---|---|---|
| Greeting | 24 | w800 | primaryDark | letterSpacing −0.6, height 1.1 |
| Section title | 18 | w800 | textPrimary | letterSpacing −0.3 |
| Farm/card title | 16 | w800 | textPrimary | letterSpacing −0.2 |
| Brand title | 18 | w800 | primaryDark | letterSpacing −0.3 |
| Body / values | 13–14 | w600–w800 | textPrimary | metric values, short text |
| Secondary label | 11.5–12 | w500–w700 | textSecondary | dates, subtitles |
| Micro-label | 9–10 | w700–w800 | textHint | badges, tiles, meta |
| Card temperature | 34 | w800 | white | letterSpacing −1.2, height 1.0 |

Rules: `FittedBox(scaleDown)` only as last resort inside `Expanded`;
never shrink below readable size. Touch targets ≥48×40 dp.

### 3.3 Spacing

Base unit 4: s1 4 · s2 8 · s3 12 · s4 16 · s5 20 · s6 24 · s7 32.
Card inner padding 18. Components reflow on narrow/landscape screens rather
than compress.

### 3.4 Iconography

Material Symbols (rounded). Icons colored per function, always inside a soft
tinted tile (token at 0.10–0.14 alpha) or directly on a colored surface.
Sizes: 16 row meta · 18 tile · 22–26 section lead · 34 max.
Decorative icons derive from real state (sun/moon from farm timezone hour).

## 4. Component Specs

The full component inventory (header, weather carousel, quick actions, farm
cards, crop overview, tasks, Ask AI banner, weather hero/metrics/sun cards,
bottom nav) is documented in
`docs/ui-ux/FARMER_FIRST_PREMIUM_DESIGN_SYSTEM.md` (§6). The Modern
Agricultural pass layers the following changes on top of that base:

| Component | Modern Agricultural change |
|---|---|
| Weather hero | Gradient hero (`WeatherHeroCard`) replaces flat card; CustomPainter condition art; 64sp temp; observation badge |
| Sun/daylight | New `SunDaylightCard` timeline with progress states |
| Metric tiles | Soft-mint icon tile treatment; `FittedBox`-safe at 1.5× text scale |
| Banner | Deep-green gradient (`#0B5737 → #103D2B`) with white icon tile and eco accents |

## 5. Accessibility & Behavior Contracts (unchanged from base)

- Text scale 1.0–2.0× verified per section; no overflow (offstage probe).
- WCAG AA contrast on all body text (documented ratios).
- Reduced motion respected (`MediaQuery.disableAnimationsOf`).
- Auto-scroll carousel pauses on interaction and app background.
- Honest fallbacks: no fake unread badges, no fake voice controls, no
  fabricated metrics; stale/cache/error states are explicit.

## 6. File Map

| Asset | Location |
|---|---|
| Color tokens | `mobile/lib/app/theme/app_colors.dart` |
| Design system facade | `mobile/lib/app/theme/design_system.dart` |
| Dashboard header | `mobile/lib/features/dashboard/presentation/widgets/dashboard_header.dart` |
| Weather carousel | `mobile/lib/features/dashboard/presentation/widgets/dashboard_weather_carousel.dart` |
| Quick actions | `mobile/lib/features/dashboard/presentation/widgets/dashboard_quick_actions.dart` |
| Farm card | `mobile/lib/features/dashboard/presentation/widgets/dashboard_farm_card.dart` |
| Crop overview | `mobile/lib/features/dashboard/presentation/widgets/dashboard_crop_overview.dart` |
| Tasks section | `mobile/lib/features/dashboard/presentation/widgets/dashboard_tasks_section.dart` |
| Ask AI banner | `mobile/lib/features/dashboard/presentation/widgets/dashboard_ai_banner.dart` |
| Weather widgets | `mobile/lib/features/weather/widgets/weather_widgets.dart` |
| Weather details screen | `mobile/lib/features/weather/presentation/screens/weather_detail_screen.dart` |
| Shell / bottom nav | `mobile/lib/features/dashboard/presentation/screens/main_shell_screen.dart` |
| Timezone utils | `mobile/lib/core/utils/timezone_utils.dart` |
| Seedling illustration | `mobile/lib/widgets/seedling_illustration.dart` |
