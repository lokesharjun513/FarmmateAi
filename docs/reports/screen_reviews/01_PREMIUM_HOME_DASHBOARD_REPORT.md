# Screen 01 — Premium Home Dashboard Redesign Report

**Scope:** `mobile/lib/features/dashboard/presentation/screens/home_tab.dart` (Screen 01 only) and its extracted section widgets.
**Workspace:** `.claude/integration_workspace` (original checkout and other worktrees untouched).
**Deliverable status:** Implementation complete, verified. No commit/push/APK built (manual by user).

---

## 1. Executive Summary

The Home dashboard was rebuilt as a premium agricultural dashboard with eight ordered sections, each rendered exactly once: brand header (with greeting + farm-local date) → stale-data banner (conditional) → quick actions → weather carousel → My Farms (white cards with header count + View All) → Crop Overview (merged "No active crop" / "No crop advice yet" empty state with seedling illustration + "Plan a Crop") → Today's Tasks (calendar empty state) → Ask FarmMate AI banner (dark-green gradient) → last updated.

All prior behavior was preserved: weather carousel auto-scroll/pause/stale/cache semantics, timezone handling, farm card actions (details/edit/delete/two-step deletion), quick-action navigation to existing routes only (no fake screens), and no fabricated counts. Verification: full suite **413/413 passing** (407 baseline + 6 new targeted tests), `flutter analyze` clean on all changed code (12 pre-existing infos only), `git diff --check` clean.

## 2. Current UI Problems (before redesign)

1. **Teal gradient farm cards** dominated the screen; text contrast and hierarchy were weak, and the layout read as utilitarian rather than premium.
2. **Crop section confusion:** the empty states "No active crop" and "No crop advice yet" were separate, duplicated conceptual prompts with no illustration and no single clear CTA.
3. **Task metrics clutter:** top-level "Today / Crop pending / Crop completed" number rows duplicated info already visible in activities and stats, adding noise.
4. **Ask FarmMate card** was a plain tonal block without brand presence; it did not read as the primary AI action.
5. **Header** showed only greeting; no brand row, no stable date context (device-local date previously).
6. **Sections had inconsistent spacing, header styling, and whitespace**; no shared section header component.
7. **Weather required the dashboard payload** to render a card at all; the fallback device-card existed but the whole section was monolithic inside home_tab.dart (~1000 lines).

## 3. Duplicate Section Investigation

The design mock showed the "My Farms" header appearing twice in one screenshot. Source investigation:

- The source builds each section exactly once (see widget tree in §5 and test `sections render exactly once and land area singularizes`).
- The repetition is a **scrolling artifact**: the screenshot was stitched across a scroll position where the bottom of one viewport and the top of the next both contained the My Farms header.
- Cross-checked with `home_dashboard_test.dart` test "sections render exactly once" — passes.

**Conclusion:** no duplicate sections in code; reported as artifact, no fix needed.

## 4. Design Reference Comparison

| Reference intent | Implementation |
|---|---|
| Brand header with app identity | `DashboardHeader`: grass logo tile, "FarmMate AI" wordmark + "Your Smart Farming Assistant" tagline, notification bell, profile avatar, farm-local date, greeting + "Your farm, growing smarter". |
| Greeting/date | `Hello, <firstName>` (fallback to "Hello" when empty) + long date via `farmLocalToday(timezone)` when a timezone is resolved; device date otherwise. |
| Weather carousel | `DashboardWeatherCarousel`: same auto-scroll (5s), pause on interaction/backgrounding, `viewportFraction 0.87`, stale/cache chips, tap → weather detail. |
| Quick actions | `DashboardQuickActions`: Add Crop / Add Farm / Activities / AI Advice tiles — all navigate to existing routes/screens. |
| My Farms | White cards (`surfaceLight`, border + soft shadow), header with count pill + "View All" (→ Farms tab). Active-crop and pending-task chips. |
| Crop Overview | `DashboardCropOverview`: active crops preview (up to 2) + FarmMate advice card when a crop is active; merged empty state with shared `SeedlingIllustration` + "Plan a Crop" outlined CTA. |
| Today's Tasks | `DashboardTasksSection`: up to 3 activity tiles with type + status; calendar icon empty state. |
| Ask FarmMate AI banner | `DashboardAiBanner`: dark-green gradient (`#0B5737 → #103D2B`), white icon tile, title/subtitle, forward arrow, decorative eco accents at 5–6% alpha. |
| Last updated | `_UpdatedLabel` with UTC-offset-aware wall-clock formatting. |

## 5. Final Widget Architecture

```
HomeTab (StatelessWidget, public)
└─ _HomeTabContent / _HomeTabContentState
   ├─ DashboardHeader            (widgets/dashboard_header.dart)
   │    ├─ _NotificationBell     (honest placeholder — no fake unread badge)
   │    └─ _ProfileAvatar
   ├─ _StaleDataBanner          (only when dashboardProvider.hasError)
   ├─ DashboardQuickActions      (widgets/dashboard_quick_actions.dart)
   ├─ DashboardWeatherCarousel   (widgets/dashboard_weather_carousel.dart)
   │    └─ state exposes deviceCard + loadAll() for _refresh()
   ├─ _MyFarmsSection
   │    ├─ DashboardMyFarmsHeader(farmCount, View All → onOpenFarms)
   │    ├─ DashboardSkeletonCard ×2 (loading)
   │    ├─ _EmptyFarmsCard      (add-farm CTA only here — no duplicate key)
   │    └─ DashboardFarmCard     (widgets/dashboard_farm_card.dart)
   │         ├─ Primary badge, location, Wrap chips
   │         └─ PopupMenuButton (View Details / Edit Farm / Delete Farm)
   ├─ DashboardCropOverview      (widgets/dashboard_crop_overview.dart)
   │    ├─ _ActiveCropList → _CropPreviewTile (tap → CropDetailScreen)
   │    ├─ _AdviceCard           (advice/retry, key home_advisor_retry_button)
   │    └─ _EmptyState (SeedlingIllustration 132×120 + Plan a Crop)
   ├─ DashboardTasksSection      (widgets/dashboard_tasks_section.dart)
   │    ├─ _TaskTile (type + status)
   │    └─ _EmptyState (calendar icon)
   ├─ DashboardAiBanner         (widgets/dashboard_ai_banner.dart)
   └─ _UpdatedLabel
```

Shared: `dashboard_section_header.dart` (title+subtitle+trailing), `dashboard_skeleton.dart` (surface placeholder cards).

**Keys retained/added:** `home_dashboard_scroll`, `home_dashboard_load_button`, `home_dashboard_retry_button`, `home_stale_retry_button`, `home_profile_button`, `home_notification_button`, `home_weather_carousel`, `carousel_card_skeleton`, `carousel_retry_button`, `carousel_empty`, `quick_action_add_crop/add_farm/activities/ai_advice`, `farm_card_<id>`, `home_add_farm_button`, `home_my_farms_view_all`, `home_crop_overview_view_all`, `home_active_crop_<id>`, `home_plan_crop_button`, `home_advisor_retry_button`, `home_tasks_view_all`, `home_ask_farmmate_button`.

## 6. Assets Used / Missing

- **Used:** shared `SeedlingIllustration` (existing `mobile/lib/widgets/seedling_illustration.dart`) — reused, no new artwork.
- **Missing:** no raster/vector brand assets exist in the repo. The brand mark uses Material icons (`grass_rounded`, `auto_awesome_rounded`, `eco_rounded`) inside colored containers, matching the existing app style. A dedicated brand logo asset is a future enhancement (not blocking).

## 7. Changed Files

New (9 widgets, under `mobile/lib/features/dashboard/presentation/widgets/`):

| File | Role |
|---|---|
| `dashboard_header.dart` | Brand row, date, greeting, bell, avatar. Date row wrapped in `Expanded` (overflow fix). |
| `dashboard_quick_actions.dart` | 4 nav tiles. |
| `dashboard_weather_carousel.dart` | Verbatim carousel extraction (skeleton/error/unavailable/content/pagination/metrics helpers). |
| `dashboard_farm_card.dart` | `DashboardMyFarmsHeader` + white `DashboardFarmCard`. |
| `dashboard_crop_overview.dart` | Active crops + advice card + merged empty state. |
| `dashboard_tasks_section.dart` | Today's Tasks list + calendar empty state. |
| `dashboard_ai_banner.dart` | Dark-green gradient banner. |
| `dashboard_section_header.dart` | Shared section header. |
| `dashboard_skeleton.dart` | Skeleton surface card. |

Modified:

| File | Change |
|---|---|
| `mobile/lib/features/dashboard/presentation/screens/home_tab.dart` | Full rewrite composing the above; `_openAddCrop` mirrors crops_tab; `_openActivities` → primary farm detail; `_openAskFarmMate` → `/ask-fm`; `_openCropDetails` via `CropFarmGroup` lookup (`firstOrNull`); two-step delete preserved. |
| `…/screens/main_shell_screen.dart` | `HomeTab(onOpenFarms: () => _selectTab(1))` (View All → Farms tab). |
| `mobile/test/home_dashboard_test.dart` | Updated assertions to new texts/keys; added 6 tests (quick-action navigation ×2, View All callback, merged crop empty state, tasks empty state, brand header); `buildHomeApp` passes `onOpenFarms` and wraps Home in a Scaffold (snackbar host). |
| `mobile/test/home_weather_fallback_test.dart` | Scroll target text → "Ask FarmMate AI". |

## 8. Navigation Verification

| Trigger | Destination | Status |
|---|---|---|
| Quick action Add Crop (farms exist) | `AddCropScreen` (MultiProvider wrapper, mirrors crops_tab) | existing flow |
| Quick action Add Crop (no farms) | snackbar "Add a farm before creating a crop." | honest, no fake screen |
| Quick action Add Farm | `/add-farm` | existing route |
| Quick action Activities | primary farm detail `/farm/:farmId` — **no standalone activities route exists; reported, not faked** | existing route |
| Quick action AI Advice | `/ask-fm` | existing route |
| Weather card tap | weather detail (unchanged) | preserved |
| Farm card body / View Details | `/farm/:farmId` | existing route |
| Farm card edit | `/farm/:farmId/edit` | existing route |
| Farm card delete | two-step confirmation flow (`confirmDeleteFarm`) | preserved |
| My Farms View All | `onOpenFarms` → shell `_selectTab(1)` | new wiring |
| Crop preview tile | `CropDetailScreen` wrapped in `ChangeNotifierProvider<CropProvider>.value`, then `refreshCrops()` | existing flow |
| Plan a Crop | same AddCropScreen flow as quick action | existing flow |
| View Advice | `/ask-fm` | existing route |
| Ask FarmMate AI banner | `/ask-fm` | existing route |
| Profile avatar | `onOpenProfile` → shell tab 4 | preserved |

## 9. Weather / Timezone Preservation

- **Carousel logic preserved verbatim** (moved to `dashboard_weather_carousel.dart`): 5s auto-scroll timer, `WidgetsBindingObserver` pause on background/inactive, drag-pause with 8s resume, `MediaQuery.disableAnimationsOf` reduced-motion, `viewportFraction 0.87`, `_initialPageMultiple = 5000`.
- **Cache/stale semantics preserved:** coordinate-keyed `WeatherCarouselProvider` cache, dedup on rebuild, 30-min stale guard, `WeatherCardStatus` loading/error/success, "Stale"/"Cached"/"My Location"/"Primary" chips.
- **Stateful helpers retained:** public `deviceCard` getter + `loadAll()` on the carousel state; Home's `_refresh()` reuses the resolved GPS fix so the backend computes greeting/date in the user's geographical timezone.
- **Timezone rules unchanged:** dashboard `timezone` (GPS-resolved) falls back to `dashboard.farm?.timezone`; never hardcoded IST; never silently substituting farm timezone for GPS; `farmLocalToday(timezone)?.formatLong()` for header date; `_UpdatedLabel` formats with the UTC offset's own wall clock, not device local.
- **GPS denial handling preserved:** device card omitted gracefully; farm cards independent of GPS.

## 10. Responsive Verification

- Standard phone (390×844): all sections fit; no overflow.
- Narrow (320×568) + textScale 1.25: `narrow screens and larger text do not overflow` test passes. During verification it caught a real overflow (header date row at `dashboard_header.dart:136`); fixed by wrapping the date `Text` in `Expanded` so it ellipsizes.
- Test asserts no `FlutterError` during initial layout, scrolling to the AI banner, and full-page scroll.

## 11. Test Results

- Targeted file `test/home_dashboard_test.dart`: **23/23 pass** (17 prior + 6 new).
- Full suite `flutter test`: **413/413 pass** (407 baseline + 6 new; one pre-existing fallback test updated only for renamed banner text).
- No tests removed to make anything pass; changed tests document the new UI expectations.

## 12. Analyzer Results

- `flutter analyze`: **0 errors, 0 warnings** in all new/changed files.
- 12 remaining `info`-level `withOpacity` deprecations in **untouched** files (`crops_tab.dart`, `seedling_illustration.dart`) — pre-existing, out of scope.
- `git diff --check`: exit 0 (only CRLF line-ending warnings from `core.autocrlf`; no whitespace errors).

## 13. Remaining Limitations

1. **Notification bell** shows an honest "Notifications are not available yet." snackbar — no inbox/unread state exists in the app (FCM plumbing only); no fake badge.
2. **Activities** has no standalone screen/route; the quick action and tasks "View All" open the primary farm detail. Reported rather than faked.
3. **Crop Overview previews the first 2 active crops**; extras are reachable via "View Advice" and the farm's crop screens.
4. **Crop counts** on farm cards come from `CropProvider` groups; if crops are not yet loaded, the chip shows 0 until refresh (same source as the Crops tab).
5. **Brand logo** is iconographic (no image asset — see §6).
6. **Advisor summary** is shown only when an active crop exists (matches prior "advisor tied to crop" behavior).
7. Weather detail screen, tasks screens, backend logic, scheduler/FCM, migrations, DBs, and credentials were **not touched** (per instructions; Screen 01 only).

## 14. Android Acceptance Checklist (manual)

- [ ] Build & install APK (`flutter build apk --debug` is a manual step for the user).
- [ ] Header shows brand row + `Hello, <name>` + farm-local date (matches timezone of user/farm).
- [ ] Weather carousel auto-scrolls; tapping a card opens weather detail; pause on app background/resume.
- [ ] Quick actions navigate: Add Crop (with and without farms), Add Farm, Activities (farm detail), AI Advice.
- [ ] My Farms: white cards, count pill + "View All" switches to Farms tab; overflow menu View Details/Edit Farm/Delete Farm (two-step delete) work.
- [ ] Crop Overview: empty state (seedling + Plan a Crop) when no active crop; active crops preview with advice card when present.
- [ ] Today's Tasks: up to 3 activities with status; calendar empty state when none; View All → farm detail.
- [ ] Ask FarmMate AI banner opens `/ask-fm`.
- [ ] Last updated label shows local wall-clock time.
- [ ] No overflow at 320dp width and large font scale.
- [ ] No fake counts anywhere (all numbers come from backend models/providers).
