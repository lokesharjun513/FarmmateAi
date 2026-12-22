# Screen 01 — Crops Dashboard

**Screen:** Crops tab of the FarmMate AI dashboard (`MainShellScreen` → `CropsTab`)
**Date:** 2026-12-06
**Status:** Implemented — pending on-device visual approval

---

## Files changed

| File | Change |
| --- | --- |
| `mobile/lib/features/crops/presentation/screens/crops_tab.dart` | Full rewrite of the dashboard UI (header, empty state, seedling illustration, crop list) |
| `mobile/test/crops_tab_test.dart` | Updated assertions to the new UI; replaced the summary-metric test with a "no summary metrics" guard |

No other screens, providers, repositories, or backend files were touched.

---

## UI changes

### Header (always visible)
- Title **"Crops"** — 24sp, `FontWeight.w800`, color `#14251C`.
- Subtitle **"Plan and manage your crop seasons"** — 14sp, color `#647067`.
- Compact **"+ New crop"** button, top-right — solid `#075E35`, white `Icons.add_rounded` (18dp), 10dp radius, 13sp label. Key: `crops_create_button`.

### Empty state (shown only when no crop seasons exist)
- Seedling illustration, 210 × 200dp, on a soft mint (`#E7F4E3`) organic blob background with decorative accent circles, a brown soil mound with texture dots, visible roots, a curved stem and three veined leaves.
- Heading **"No crop seasons yet"** — 22sp, `FontWeight.w800`.
- Description: *"Start your first crop season and get AI-powered guidance, stage plan and timely tasks."* — 14sp, `#647067`, centered.
- Full-width **"Plan a crop"** button — 52dp height, 12dp radius, deep green `#075E35`, white `Icons.auto_awesome` sparkle icon, 16sp label. Key: `crops_empty_plan_button`.

### Populated state (when crops exist)
- Empty state is hidden; the header is followed directly by the farm sections.
- No AI hero card, no summary metric cards, and no crop filters — removed per the revised spec.
- No duplicate "Add Crop" buttons — a single primary action lives in the header.

### Preserved behaviour
- Pull-to-refresh (`RefreshIndicator`, spinner tinted `#075E35`).
- Bottom navigation (owned by `MainShellScreen`; untouched).
- Loading skeleton, error view with retry, and stale-data banner with retry.
- Per-farm sections, crop cards (status chip, season, area, sow/harvest dates, cancellation reason), and crop-detail navigation.

---

## Functional changes

- **None.** No provider, repository, data model, or API changes. `CropProvider` is read exactly as before; the header button and the empty-state button both call the same `_openCreateCrop` path (navigate to `AddCropScreen`, then refresh crops on return).
- The "Add a farm before creating a crop" guard is unchanged.

---

## Assets used

| Asset | Path | Note |
| --- | --- | --- |
| Seedling illustration | *(none — drawn at runtime)* | See limitation below |

No new asset files were added to `mobile/assets/`.

---

## Colours

| Token | Value | Used for |
| --- | --- | --- |
| Background | `#F7F9F5` | Screen background spec (applied by the parent shell) |
| Primary green | `#075E35` | Buttons, active status, primary badge, refresh spinner |
| Text primary | `#14251C` | Titles, headings, card values |
| Text secondary | `#647067` | Subtitles, meta pills, date labels |
| Illustration background | `#E7F4E3` | Seedling illustration blob |

These are declared as static constants on `CropsTab` (`_primaryGreen`, `_textPrimary`, `_textSecondary`) rather than reusing `AppColors`, because the existing theme tokens (`#0B5737`, `#101B15`, `#F5F8F5`) differ from the spec hex values.

---

## Verification

| Check | Command | Result |
| --- | --- | --- |
| Static analysis | `flutter analyze` | **0 errors**, 0 warnings. 12 `info` deprecation notices for `Color.withOpacity` (Flutter now recommends `withValues`; the project SDK resolves to a version where `withValues` was not yet stable, so `withOpacity` was used to keep the file compiling). |
| Targeted widget tests | `flutter test test/crops_tab_test.dart` | **11/11 passed** |
| Full suite | `flutter test` | **279/279 passed** |

Targeted tests cover: honest loading state, retryable error (not a false empty state), empty state after successful load, status/season/area/date rendering, grouping by farm with primary badge, stale-data retry banner, per-farm empty message, empty-state plan action, absence of summary metrics, crop-detail navigation, and cancellation reason.

---

## Limitations and visual notes

1. **No bundled seedling asset exists.** `mobile/assets/crops/` contains only crop photographs (`banana.png`, `chili.png`, `cotton.png`, `generic.png`, `groundnut.png`, `maize.png`, `rice.png`, `sugarcane.png`, `tomato.png`). There is no seedling / empty-state illustration PNG or WebP in the repo, and no asset was supplied with the spec. The illustration is therefore a `CustomPainter` (`_SeedlingPainter`) that draws the mint blob, soil mound, roots, stem and leaves procedurally. It approximates the reference but is **not** the exact illustration from the design image — swap it for a real asset (e.g. `assets/illustrations/seedling_empty_state.png`) once one is available.
2. **Screen background.** `#F7F9F5` is documented above but the tab itself does not paint it; the colour comes from the parent shell's scaffold. If the shell background changes, this screen will inherit the new value.
3. **The empty state is scrollable, not fixed.** It lives inside the `CustomScrollView` alongside the header, so on very short viewports it scrolls rather than being vertically centred. This was chosen to keep pull-to-refresh consistent between the empty and populated states.
4. **Deprecation notices.** The 12 `withOpacity` infos are deliberate (see the analysis row above); converting them to `withValues` requires bumping the Flutter SDK constraint in `mobile/pubspec.yaml`, which is outside this screen's scope.
