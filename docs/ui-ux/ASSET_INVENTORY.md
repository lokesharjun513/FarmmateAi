# FarmMate AI — Asset Inventory

**Status: IMAGE-DIRECTION CANCELLED — 2026-12-08.**

The "Premium Minimal Agricultural Dashboard" redesign **cancels the
photographic/illustration asset gate**. Per direction approval:

- **No** photographic backgrounds, farm photographs, generated
  illustrations, or external image assets are required for the Home
  dashboard redesign.
- **No missing-image asset gate** — the dashboard ships clean without any
  of the assets listed below.
- Custom icons are **not yet provided**; the dashboard renders with the
  existing supported icon family via the centralized `DashboardIconRole` /
  `DashboardGlyph` system (`mobile/lib/features/dashboard/presentation/widgets/dashboard_icons.dart`),
  which is the single swap point for future custom SVG/PNG assets without
  layout changes.
- The crop raster images in `mobile/assets/crops/` (pre-existing) remain in
  use by crop cards/recommendations.
- The code-painted `seedling_illustration.dart` was **removed** from the
  dashboard empty state (replaced by a simple crop icon inside a compact
  soft-sage card).

The sections below are retained as the historical record of the earlier
approved "Modern Agricultural (photorealistic)" direction. They are
**superseded** for the dashboard redesign and are not required deliverables.
If a future direction re-open generation, re-approve against this list.

---

## Historical (Superseded) — Modern Agricultural asset requirements

**Status (historical):** requirements list for the Modern Agricultural redesign —
revised 2026-12-08 per approved style direction (photorealistic landscapes, 3D
weather/quick-action/mascot/seedling, photographic farm thumbnails, SVG only
for simple navigation/interface icons).

---

## 1. Style Direction (approved — supersedes all earlier "flat vector" notes)

1. **Photorealistic** agricultural landscape backgrounds.
2. **Realistic premium 3D** weather illustrations — with **day AND night**
   variants driven by the actual weather context (sunrise/sunset).
3. **Photographic** farm thumbnails — illustrative imagery (stock-style
   original photography/licensed), *not* actual photographs of registered
   farms.
4. **Consistent 3D** quick-action icons (one shared render style).
5. **Realistic** seedling illustration.
6. **Premium 3D** FarmMate AI robot mascot.
7. **Natural lighting, subtle shadows, visual depth** on all raster assets.
8. **Forest-green and olive colour treatment** per the approved palette.
9. **SVG is used only for simple interface and navigation icons.** SVG or
   CustomPainter must NOT be used as a substitute for realistic illustrations.
10. **Existing application logo, launcher icon and branding are preserved** —
    no regeneration.

## 2. Approved Palette (exclusive for all generated assets)

| Role | Hex |
|---|---|
| Deep forest green | `#233D21` |
| Olive green | `#405B30` |
| Leaf green (bright) | `#87BD51` |
| Mint surface | `#EDF3E8` |
| Background light | `#F7F9F4` |
| Amber / gold accent | `#E9B949` |
| Ink (near-black green) | `#17251A` |
| White | `#FFFFFF` |

## 3. Current Assets

| Path | Type | Used by | Notes |
|---|---|---|---|
| `mobile/assets/crops/banana.png` | Raster | Crop cards / recommendations | ~7.6 KB |
| `mobile/assets/crops/chili.png` | Raster | Crop cards / recommendations | ~7.7 KB |
| `mobile/assets/crops/cotton.png` | Raster | Crop cards / recommendations | ~7.6 KB |
| `mobile/assets/crops/generic.png` | Raster | Fallback for unknown crops | ~7.5 KB |
| `mobile/assets/crops/groundnut.png` | Raster | Crop cards / recommendations | ~7.3 KB |
| `mobile/assets/crops/maize.png` | Raster | Crop cards / recommendations | ~8.1 KB |
| `mobile/assets/crops/rice.png` | Raster | Crop cards / recommendations | ~9.2 KB |
| `mobile/assets/crops/sugarcane.png` | Raster | Crop cards / recommendations | ~7.7 KB |
| `mobile/assets/crops/tomato.png` | Raster | Crop cards / recommendations | ~7.9 KB |
| `mobile/lib/widgets/seedling_illustration.dart` | Code-painted | Crop empty state | **To be replaced** by realistic seedling asset |
| `android/app/src/main/res/mipmap-*/ic_launcher.png` | Raster | Launcher | **Preserved** — no regeneration |
| `android/app/src/main/res/drawable(‑v21)/launch_background.xml` | XML | Splash | **Preserved** |

Declared in `pubspec.yaml` → `assets: [assets/crops/]`.

## 4. Required New Assets

> Names are kebab-case under `assets/` by domain. Raster assets are PNG at
> 2×/3× densities (logical dp in parentheses). SVG is used only for simple
> navigation/interface icons. All prompts live in
> `IMAGE_GENERATION_PROMPTS.md`.

### 4.1 Agricultural backgrounds (photorealistic)

| Asset | Filename | Destination | Dimensions | Format | Transparency | Widget |
|---|---|---|---|---|---|---|
| Home landscape backdrop | `farm_landscape_home.png` | `assets/backgrounds/` | 1280×640 (2× 2560×1280) | PNG | No (full-bleed layer) | `HomeTab` scroll backdrop + `DashboardHeader` hero band |
| Weather landscape backdrop (optional) | `farm_landscape_weather.png` | `assets/backgrounds/` | 1280×640 | PNG | No | Weather detail hero backdrop |

### 4.2 Weather illustrations (realistic 3D — day + night)

| Asset | Filename | Destination | Dimensions | Format | Transparency | Widget |
|---|---|---|---|---|---|---|
| Clear — day | `weather_clear_day.png` | `assets/weather/` | 192×192 (2×), 288×288 (3×) | PNG | Yes | Weather hero / `_WeatherConditionOrb` (96dp box) |
| Clear — night | `weather_clear_night.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Cloudy — day | `weather_cloud_day.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Cloudy — night | `weather_cloud_night.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Rain — day | `weather_rain_day.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Rain — night | `weather_rain_night.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Storm — day | `weather_storm_day.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Storm — night | `weather_storm_night.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Fog — day | `weather_fog_day.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Fog — night | `weather_fog_night.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Snow — day | `weather_snow_day.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Snow — night | `weather_snow_night.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Same |
| Partly cloudy — day (optional) | `weather_partly_cloudy_day.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Future partly-cloudy distinction |
| Partly cloudy — night (optional) | `weather_partly_cloudy_night.png` | `assets/weather/` | 192×192, 288×288 | PNG | Yes | Future partly-cloudy distinction |

Day/night selection is driven by the model's `sunrise`/`sunset` context; fall
back to day variant when unavailable.

### 4.3 Farm thumbnails (photographic illustrative)

| Asset | Filename | Destination | Dimensions | Format | Transparency | Widget |
|---|---|---|---|---|---|---|
| Farm thumbnail placeholder | `farm_thumbnail_placeholder.png` | `assets/farms/` | 240×240 (2× 480×480, 3× 720×720) | PNG | No (rounded-card fill) | `DashboardFarmCard` thumbnail slot (120dp box) |
| Farm thumbnail variant 2 (optional) | `farm_thumbnail_field.png` | `assets/farms/` | 240×240 → 720×720 | PNG | No | Alternate card visual |
| Farm thumbnail variant 3 (optional) | `farm_thumbnail_orchard.png` | `assets/farms/` | 240×240 → 720×720 | PNG | No | Alternate card visual |

### 4.4 Quick-action icons (consistent 3D)

| Asset | Filename | Destination | Dimensions | Format | Transparency | Widget |
|---|---|---|---|---|---|---|
| Add Crop | `quick_add_crop.png` | `assets/icons/quick_actions/` | 72×72 (3× of 24dp) | PNG | Yes | `DashboardQuickActions` tile 1 |
| Add Farm | `quick_add_farm.png` | `assets/icons/quick_actions/` | 72×72 | PNG | Yes | `DashboardQuickActions` tile 2 |
| Tasks / Activities | `quick_tasks.png` | `assets/icons/quick_actions/` | 72×72 | PNG | Yes | `DashboardQuickActions` tile 3 |
| Ask AI / Advice | `quick_ai.png` | `assets/icons/quick_actions/` | 72×72 | PNG | Yes | `DashboardQuickActions` tile 4 |

All four share one render style (same camera angle, lighting, depth, palette)
so the row reads as a consistent set.

### 4.5 Seedling illustration (realistic)

| Asset | Filename | Destination | Dimensions | Format | Transparency | Widget |
|---|---|---|---|---|---|---|
| Premium seedling | `seedling_premium.png` | `assets/illustrations/` | 480×480 (2× 960×960) | PNG | Yes | `DashboardCropOverview` empty state (240dp box); replaces `SeedlingIllustration` painter |

### 4.6 FarmMate AI robot mascot (premium 3D)

| Asset | Filename | Destination | Dimensions | Format | Transparency | Widget |
|---|---|---|---|---|---|---|
| AI mascot (3D render) | `ai_mascot.png` | `assets/brand/` | 512×512 | PNG | Yes | `DashboardAiBanner` |
| AI mascot — badge crop (optional) | `ai_mascot_badge.png` | `assets/brand/` | 256×256 | PNG | Yes | Small avatar / Ask AI header |

### 4.7 Branding & navigation icons (SVG only)

> Existing logo and launcher icon are preserved. SVG is used **only** for
> these simple interface/navigation icons.

| Asset | Filename | Destination | Dimensions | Format | Transparency | Widget |
|---|---|---|---|---|---|---|
| Nav — Home | `nav_home.svg` | `assets/icons/navigation/` | 24×24 (viewBox) | SVG | Yes | Bottom nav item 1 |
| Nav — Farms | `nav_farms.svg` | `assets/icons/navigation/` | 24×24 | SVG | Yes | Bottom nav item 2 |
| Nav — Ask AI | `nav_ask_ai.svg` | `assets/icons/navigation/` | 24×24 | SVG | Yes | Bottom nav item 3 |
| Nav — Crops | `nav_crops.svg` | `assets/icons/navigation/` | 24×24 | SVG | Yes | Bottom nav item 4 |
| Nav — Profile | `nav_profile.svg` | `assets/icons/navigation/` | 24×24 | SVG | Yes | Bottom nav item 5 |

## 5. Asset Conventions

- **Raster-first for all realistic content** — PNG @2×/@3×; photorealistic
  backgrounds as full-bleed PNG (optionally high-quality JPG/WebP if the
  size cap is exceeded).
- **SVG only for simple icons** (navigation/interface); never for
  illustrations.
- **Naming:** kebab-case under `assets/` by domain.
- **Palette:** strictly the approved palette (§2) — no off-palette hues;
  lighting introduces natural highlights/shadows within these hues.
- **Originality:** every asset is original (generated per the prompts in
  `IMAGE_GENERATION_PROMPTS.md`); no third-party stock raster; record
  generator/date in `assets/ATTRIBUTION.md`.

## 6. Size Caps

| Asset class | Max file size |
|---|---|
| Weather icons (@3×) | 24 KB each |
| Quick-action icons (@3×) | 24 KB each |
| Seedling / mascot | 120 KB each |
| Backgrounds | 250 KB each |
| Farm thumbnails | 60 KB each |
| SVG icons | 8 KB each |

## 7. Non-Asset Decisions

- **Typography:** system font (no custom font asset).
- **Material icons:** may remain for non-visual utility actions; all
  *visible* dashboard/nav iconography will use the assets above.
- **Logo / launcher:** preserved as-is per approval.
