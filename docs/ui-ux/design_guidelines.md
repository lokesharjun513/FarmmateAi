# FarmMate AI – Modern Agricultural Design Guidelines

## Overview
The home dashboard presents a clean, farmer‑first visual language that communicates key information at a glance. The design is built on the **Farmer‑First** and **Visual‑First** principles from the design system, using a single primary action per section and high‑contrast, legible typography.

## Color Palette
| Token | Hex | Usage |
|-------|-----|-------|
| `primary` | `#0B5737` | Brand, primary actions, selected states |
| `primaryDark` | `#103D2B` | Headings, brand title, text on primary surfaces |
| `primaryLight` | `#3E7D5E` | Elevated primary variants |
| `primarySurface` | `#E7F2E8` | Soft green fills, icon chips, empty‑state surfaces |
| `secondaryGreen` | `#E7F2E8` | Alias of `primarySurface` |
| `weatherBlue` | `#2169EF` | GPS/device weather card, weather accents |
| `teal` | `#0799B5` | Farm weather cards, night‑time icons |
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

All colors are defined in `lib/app/theme/app_colors.dart` and referenced via `DesignSystem` constants.

## Typography
| Role | Size (sp) | Weight | Color | Notes |
|------|-----------|--------|-------|-------|
| Greeting | 24 | w800 | primaryDark (or white on green) | Letter‑spacing −0.6, height 1.1 |
| Section title | 18 | w800 | textPrimary | Letter‑spacing −0.3 |
| Farm/card title | 16 | w800 | textPrimary | Letter‑spacing −0.2 |
| Brand title | 18 | w800 | primaryDark | Letter‑spacing −0.3 |
| Body / values | 13–14 | w600–w800 | textPrimary | Metric values, short text |
| Secondary label | 11.5–12 | w500–w700 | textSecondary | Dates, subtitles |
| Micro‑label | 9–10 | w700–w800 | textHint | Badges, tiles, meta |
| Card temperature | 34 | w800 | white | Large temperature display, letter‑spacing −1.2 |

All text styles are defined in `lib/app/theta/design_system.dart` (or the consolidated `design_system.dart`).

## Layout
- **Root**: Full‑screen `Column` centered vertically.
- **Spacing**: Use the base unit **4 dp** (`s1`‑`s7`). Primary gaps are `s4` (16 dp) between major sections, `s5` (20 dp) between metric blocks, `s6` (24 dp) between sections.
- **Alignment**: All content is **center‑aligned** vertically and horizontally.
- **Component hierarchy**:
  1. **Logo tile** – 44 × 44 dp circular image with primary‑color fill, radius 14, subtle shadow.
  2. **Title** – large brand text (brandTitle style) with high contrast.
  3. **Tagline** – smaller body text (bodyValue style) for supporting copy.
  4. **Loading indicator** – `CircularProgressIndicator` in white, stroke width 2.
  5. **Status text** – micro‑label style, 12 sp, `Colors.white70` for secondary information.
- **Touch targets**: Minimum 44 × 44 dp for interactive elements (logo, loading area). Text elements meet minimum 48 dp height for readability.

## Component Structure (Flutter example)

```dart
Scaffold(
  body: Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Logo tile (circular image)
        CircleAvatar(
          radius: 14,
          backgroundColor: DesignSystem.primary,
          child: SvgPicture.asset(
            'assets/icons/leaf.dart',
            color: Colors.white,
          ),
        ),
        const SizedBox(height: DesignSystem.s4), // 16 dp gap
        // Title
        Text(
          'FarmMate AI',
          style: DesignSystem.brandTitle.copyWith(
            color: Colors.white, // contrast on primary green
          ),
        ),
        const SizedBox(height: DesignSystem.s2), // 8 dp gap
        // Tagline
        Text(
          'Your intelligent farming companion',
          style: DesignSystem.bodyValue.copyWith(
            color: Colors.white,
          ),
        ),
        const SizedBox(height: DesignSection.s4),
        // Loading indicator
        CircularProgressIndicator(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
        ),
        const SizedBox(height: DesignSection.s1), // 4 dp gap
        // Loading status
        Text(
          'Loading your AI insights...',
          style: DesignSystem.microLabel.copyWith(
            color: Colors.white70,
          ),
        ),
      ],
    ),
  ),
);
```

## Interaction Guidelines
- **Loading state**: Keep the loading indicator mounted even when the screen is scrolled out of view; do not re‑resolve GPS or refetch data on scroll‑back.
- **Contrast**: Ensure all text meets WCAG AA contrast on the primary green background (white text on `#0B5737` yields ~6.9:1).
- **Touch targets**: All interactive elements (logo, loading area) must be at least 44 × 44 dp; text elements must have a minimum height of 48 dp.
- **Reduced motion**: Disable any auto‑scroll animations when `MediaQuery.disableAnimationsOf` is true.

## Alignment with Design System Principles
- **Farmer‑first**: Large, high‑contrast elements; legible typography even at 2× text scale.
- **Visual‑first**: Information is conveyed through color, icon, and number; no dense text walls.
- **Simple words**: One clear primary action per screen (here, “Loading…” indicates the system is working; no fake voice controls).
- **One primary action per section**: The loading screen has no actionable UI; the primary interaction will be on the next screen (e.g., “Add Crop”).

These guidelines lock the visual language for the home dashboard and provide a reusable foundation for Phase 3 – establishing the premium design system across the app.