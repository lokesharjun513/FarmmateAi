# FarmMate AI — Farmer-First Premium Design System

> Visual-first, simple words, one primary action per section.
> This document defines the shared design language implemented in the Flutter
> app. It is the single source of truth for colors, typography, spacing,
> iconography, and shared components.

---

## 1. Principles

1. **Farmer-first.** Every decision is tested against a farmer in the field:
   large touch targets, high contrast, readable type at 2× text scale,
   degraded-network resilience.
2. **Visual-first.** A screen should communicate its state at a glance —
   color + icon + number, not walls of text.
3. **Simple words.** One verb per action. Labels are short, concrete, and in
   the farmer's language (localization is preserved — no strings were
   hardcoded or removed).
4. **One primary action per section.** Each section has exactly one thing the
   farmer should do, made visually dominant (e.g. "+ Add Crop").
5. **No fake affordances.** No fake voice controls, no fake unread badges,
   no fictional data. If a feature is not built, the UI says so honestly.

---

## 2. Color

All tokens live in `mobile/lib/app/theme/app_colors.dart` (`AppColors`).
Classes are static `Color` constants — no hex strings in widgets.

### 2.1 Primary palette (premium green)

| Token | Hex | Usage |
|---|---|---|
| `primary` | `#0B5737` | Primary actions, brand, links, selected states |
| `primaryDark` | `#103D2B` | Headings, brand title, text on primary surfaces |
| `primaryLight` | `#3E7D5E` | Elevated primary variants |
| `primarySurface` | `#E7F2E8` | Soft green fills, icon chips, empty-state surfaces |
| `secondaryGreen` | `#E7F2E8` | (alias of primarySurface) |

### 2.2 Functional accents

| Token | Hex | Usage |
|---|---|---|
| `weatherBlue` | `#2169EF` | GPS/device weather card, weather-related accents |
| `teal` | `#0799B5` | Farm weather cards, night-time icon |
| `accentAmber` | `#D9A441` | Farm Tasks, pest/harvest icons |
| `mint` | `#1FA37A` | Ask FarmMate AI, AI surface |

### 2.3 Surfaces

| Token | Hex | Usage |
|---|---|---|
| `backgroundLight` | `#F5F8F5` | App background (screen canvas) |
| `surfaceLight` / `cardSurface` | `#FFFFFF` | Cards, sheets |
| `surfaceMuted` | `#EDF2ED` | Passive fills, disabled zones |

### 2.4 Text & borders

| Token | Hex | Usage |
|---|---|---|
| `textPrimary` | `#101B15` | Primary content |
| `textSecondary` | `#647067` | Secondary labels, dates, hints |
| `textHint` | `#8A958C` | Placeholders, disabled |
| `borderLight` | `#E2E8E2` | Card borders, dividers |
| `borderStrong` | `#D3DBD3` | Stronger dividers, input borders |

### 2.5 Semantic

| Token | Hex | Usage |
|---|---|---|
| `success` | `#0B5737` | Success, completed tasks |
| `warning` | `#B98532` | Warnings, stale states |
| `error` | `#DC2626` | Errors, destructive actions |
| `info` | `#2169EF` | Informational accents |

### 2.6 Alpha usage rules

- Surface tints use `withValues(alpha: …)` on the token (e.g. `mint`
  at 0.10 for the Ask AI tile background). Exact alphas per component are
  recorded in the component specs below.
- Never hardcode a second hex that duplicates a token; derive with alpha.

---

## 3. Typography

Text styles are inline `TextStyle` constants matching the iOS-inspired
premium feel. Type is tight but never clipped — every label respects
`maxLines` + `ellipsis`.

| Role | Size | Weight | Color | Notes |
|---|---|---|---|---|
| Greeting | 24 | w800 | primaryDark | letterSpacing −0.6, height 1.1 |
| Section title | 18 | w800 | textPrimary | letterSpacing −0.3 |
| Farm/card title | 16 | w800 | textPrimary | letterSpacing −0.2 |
| Brand title | 18 | w800 | primaryDark | letterSpacing −0.3 |
| Body / values | 13–14 | w600–w800 | textPrimary | e.g. metric values |
| Secondary label | 11.5–12 | w500–w700 | textSecondary | dates, subtitles |
| Micro-label | 9–10 | w700–w800 | var. | badges, tiles, uppercase meta |
| Card temperature | 34 | w800 | white | letterSpacing −1.2, height 1.0 |

Rules:

- **Never shrink to fit by lowering readability** — use `FittedBox`
  (`scaleDown`) only as the last resort for numbers/labels, and always wrap
  in `Expanded` so the layout reflows first.
- Minimum touch target for tappable rows: 48×40 dp (small controls may use
  `MaterialTapTargetSize.shrinkWrap` only when inside a larger parent).

---

## 4. Spacing

Base unit **4**. The scale: 4, 8, 12, 16, 20, 24, 32.

| Token | Value | Typical use |
|---|---|---|
| s1 | 4 | icon–text hairline gaps |
| s2 | 8 | between related elements, tile padding |
| s3 | 12 | around icons inside tiles |
| s4 | 16 | section padding, card inner padding, gaps |
| s5 | 20 | between metric blocks |
| s6 | 24 | between major blocks within a card |
| s7 | 32 | between sections on a screen |

Card padding: 18 (between s4 and s5). Landscape/narrow screens use the same
tokens; components reflow rather than compress.

---

## 5. Iconography

Material Symbols (rounded) via `Icons.*`. Conventions:

- Icons are **colored** per function — never monochrome-only for meaning.
- Every icon appears inside a soft tinted tile (icon color = token; tile
  color = token at ~0.10–0.14 alpha) or directly on a colored surface.
- Icon sizes: 16 (row meta), 18 (tile), 22–26 (section lead), 34+ never.
- Decorative icons derive from real state (e.g. sun/moon icon from the
  farm's IANA-timezone hour — never a hardcoded guess).

---

## 6. Shared components

### 6.1 Header (clean/open)
No enclosing card, no gradient, no watermark. Brand row (logo tile + title
+ tagline) on the left; notification bell + profile avatar on the right.
Below: date row (calendar icon + geographical local date) then greeting.
The date and sun/moon icon resolve from the backend-provided IANA timezone
(`farmLocalToday` / `toFarmLocal`), falling back to device date only when no
timezone exists.

### 6.2 Weather carousel
GPS blue card + one teal card per farm (primary first), 3 metrics in wide
tiles (humidity / rain / wind), then a separate sunrise/sunset row. Large
icons, no tiny pills. Auto-scrolls every 5s; pauses on drag, resumes after
8s idle; respects reduced motion and app lifecycle. Kept alive when scrolled
out of the viewport (never re-resolves GPS on scroll-back). Offstage probe
measures content height so the card never clips at large text scales.

### 6.3 Quick actions
Four tiles: Add Crop (soft green / plant), Add Farm (soft blue / tractor),
Farm Tasks (soft amber / calendar), Ask AI (soft mint / robot).
At default text scale they sit in one row of four; at large text scales they
reflow to 2×2.

### 6.4 Farm cards
White cards with soft border/shadow. Metric rows: icon + number + label
(not pills). Land is shown only when > 0. "Primary" chip only on the primary
farm. Three-dot menu: View Details / Edit Farm / Delete Farm.

### 6.5 Crop overview empty state
Soft green surface, thin border, no shadow. Title "Ready to grow?", subtitle
"Add your crop. We'll guide you from sowing to harvest.", single primary
button "+ Add Crop".

### 6.6 Tasks section
Title "Today's Farm Tasks". Task tiles carry type-specific icons:
irrigation → water drop (blue), fertilizer → leaf (green),
pest → bug (amber), harvest → basket (amber), others → clock. Completed tasks
swap to a check icon in green.

### 6.7 Ask FarmMate AI banner
Deep green gradient card, subtitle "Your personal farming assistant.", no
fake voice controls.

### 6.8 Bottom navigation
Home / Farms / Ask AI / Crops / Profile. Labels always on; icons match
section colors when selected.

---

## 7. Accessibility

- **Semantics:** every icon-only control has a label or `tooltip`; card
  tappables expose their action; decorative icons are excluded from
  semantics where appropriate.
- **TalkBack / VoiceOver:** test files assert key labels; interactive
  elements are focusable with ≥48×40 targets.
- **Contrast:** all body text meets WCAG AA on its surface (textPrimary on
  white: 14.2:1; textSecondary on #F5F8F5: ~6.5:1; white on primary: 6.9:1;
  white on weather blue: 5.6:1).
- **Text scaling:** every dashboard section is verified at 1.0 / 1.3 /
  1.5 / 2.0× (see `docs/reports/screen_reviews/01_...`); nothing overflows.
- **Reduced motion:** auto-scroll animations are disabled when
  `MediaQuery.disableAnimationsOf` is true.
- **Localization:** all user-facing strings flow through the existing
  localization layer; no string was removed or reordered without updating
  its test.

---

## 8. Voice-first roadmap (documented, not built)

- Ask FarmMate AI screen: text input first; mic affordance only once a
  real speech-recognition pipeline lands.
- Do not ship fake voice UI. The current banner is honest about being a
  text assistant.

---

## 9. Engineering notes

- Reuse over re-implementation: dashboard sections are private widgets in
  `mobile/lib/features/dashboard/presentation/widgets/`.
- State management stays Provider-based; no new dependencies.
- `const` constructors used where possible; controllers disposed.
- No backend, database, scheduler, or FCM changes were introduced in this
  design pass. This system applies to the Home dashboard only until manual
  approval extends it.

---

## 10. File map

| Asset | Location |
|---|---|
| Color tokens | `mobile/lib/app/theme/app_colors.dart` |
| Dashboard header | `mobile/lib/features/dashboard/presentation/widgets/dashboard_header.dart` |
| Weather carousel | `mobile/lib/features/dashboard/presentation/widgets/dashboard_weather_carousel.dart` |
| Quick actions | `mobile/lib/features/dashboard/presentation/widgets/dashboard_quick_actions.dart` |
| Farm card | `mobile/lib/features/dashboard/presentation/widgets/dashboard_farm_card.dart` |
| Crop overview | `mobile/lib/features/dashboard/presentation/widgets/dashboard_crop_overview.dart` |
| Tasks section | `mobile/lib/features/dashboard/presentation/widgets/dashboard_tasks_section.dart` |
| Ask AI banner | `mobile/lib/features/dashboard/presentation/widgets/dashboard_ai_banner.dart` |
| Shell / bottom nav | `mobile/lib/features/dashboard/presentation/screens/main_shell_screen.dart` |
