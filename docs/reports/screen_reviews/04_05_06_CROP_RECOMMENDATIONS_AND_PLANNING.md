# Screens 04/05/05A/06 — Crop Recommendations, Season Details and AI Plan Generation

**Screens:** AI Recommended Crops (`RecommendedCropsScreen`), Crop Season Details (`CropSeasonDetailsScreen`), Manual Crop Entry (`CropCreateScreen`), Crop Plan Generation (`CropPlanScreen`)
**Date:** 2026-12-06
**Status:** Implemented — all tests pass; pending on-device visual approval

---

## Scope

Redesigned Screen 04 and built Screen 05 (new), 05A (dedicated manual entry) and 06 (new). No backend changes were made. No production Supabase changes. No APK build/install, no commit/push/deploy.

---

## Files changed

| File | Change |
| --- | --- |
| `mobile/lib/features/crops/presentation/screens/recommended_crops_screen.dart` | Rewritten for Screen 04 (photo cards, `% Match` chip, radio selection, compact Re-recommend, sticky bottom actions) |
| `mobile/lib/features/crops/presentation/screens/crop_season_details_screen.dart` | New Screen 05 (review/edit form, season preservation, validation) |
| `mobile/lib/features/crops/presentation/screens/crop_create_screen.dart` | Rewritten as Screen 05A (manual entry, no AI badge/percentage; plan generation moved to Screen 06) |
| `mobile/lib/features/crops/presentation/screens/crop_plan_screen.dart` | New Screen 06 (indeterminate ring around seedling, planned-work checklist, regenerate/continue) |
| `mobile/lib/features/crops/presentation/crop_form_utils.dart` | New shared helpers (`dateOnly`, `seasonForDate`, `normalizeLandUnit`, `sameLandUnit`, `farmAreaText`, `formatNumber`, `formatDate`, `farmLocation`) used by 05 and 05A |
| `mobile/lib/widgets/seedling_illustration.dart` | Public `SeedlingIllustration` widget extracted verbatim from the approved Crops Dashboard seedling; reused by Screen 06 |
| `mobile/lib/features/crops/presentation/screens/crops_tab.dart` | Uses the shared `SeedlingIllustration` instead of its private copy (no visual change) |
| `mobile/test/recommended_crops_screen_test.dart` | Rewritten for Screen 04 (match chips, selection, refresh, stale-refresh, manual entry, small screens) |
| `mobile/test/crop_plan_screen_test.dart` | New (running/ready/failed states, regenerate recovery, outcomes) |
| `mobile/test/crop_season_details_screen_test.dart` | New (summary card, Rabi preservation, mismatch warning, harvest clearing, land validation, notes counter, duplicate submit, navigation) |
| `mobile/test/crop_create_screen_test.dart` | Plan-flow tests restructured around Screen 06; season-regression group kept intact |
| `mobile/test/add_crop_screen_test.dart` | Removed leftover debug print |
| `mobile/test/analyzing_farm_screen_test.dart` | Heading assertion updated to "Enter your crop details" |

No backend files were touched.

---

## Screen 04 — AI Recommended Crops (redesigned)

- Header: green back arrow, title "AI Recommended Crops", subtitle **"Best crop options for `farmName`"**, line **"Sowing: `date`"** using the real farm name and planned sowing date (never hardcoded).
- **Re-recommend**: compact outlined green button (38dp, refresh icon). Calls `loadRecommendations(farmId, plannedSowingDate: …, forceRefresh: true)` — bypasses the cache. Disabled while a request is in flight; shows a spinner icon while refreshing. On failure the previous recommendations stay visible and a banner appears: *"Refresh failed. Showing the last valid recommendations."* with Retry.
- Recommendation cards: real bundled crop photo (84dp), crop name, local/alternative name when known (Chickpea → Bengal gram, Blackgram/Urad → Urad dal, Rice → Paddy, Maize → Corn, Sugarcane → Sugar cane), suitability chip **"95% Match"**, suitability label (High/Moderate/Low) and recommended season chips, short reason (max 3 lines).
- Selection: tapping a card toggles a radio indicator (green border + mint background + green check when selected). If a refresh removes the previously selected crop, the selection clears automatically and the continue button re-disables.
- AI info card: *"These are AI-based suggestions from your farm details. Match scores are estimates of how well a crop fits your area and conditions — not a promise of harvest. Consider local advice before planting."*
- Bottom bar: "Enter Crop Manually" (outlined, pencil) + "Continue with `Selected Crop`" (solid green, arrow). Continue is disabled until a crop is selected. On narrow screens (<360dp) the two buttons stack vertically.

### Suitability percentage — data source
The `% Match` chip renders the validated AI confidence value from the backend recommendation response (`RecommendedCropModel.confidence`, clamped/validated to 0–100 at parse time). It is never fabricated, never derived from sort order, and never presented as a harvest probability. The suitability label (High/Moderate/Low) is the existing threshold mapping of the same confidence.

---

## Screen 05 — Crop Season Details (new)

- Subtitle "Review and edit your crop plan"; light-mint selected-crop card with photo, name, season line (`Rabi 2026`) and "Recommended for your farm" badge — all from the selected recommendation (never hardcoded Chickpea/Rabi).
- Form fields in order: Variety (optional, hint "e.g. BPT 5204"), Sowing date (required, calendar row with Change), Season (editable dropdown), mismatch warning, Expected harvest (optional, Not set/Set, clearable), Land area + Land unit side-by-side, Notes (multiline, limit 1000 with live counter).
- Land area prefills the actual farm area/unit; allows a smaller allocation; validates positive and not greater than the farm area in the same unit.
- Season accuracy: the AI-recommended season is preserved (never silently replaced by a date-derived season, never defaulted to Zaid). If the sowing date implies a different season, a non-blocking amber warning explains the conflict but keeps the user's/recommended choice.
- If the sowing date moves past the expected harvest, the harvest date is cleared (cannot be before sowing).
- "Create Crop Season" (52dp, deep green). Guards against duplicate taps (spinner + disabled while submitting, backend `_isCreatingCrop` guard). On success navigates to Screen 06; on failure shows an error banner and stays on the form.

---

## Screen 05A — Manual Crop Entry

- Reuses `CropCreateScreen` as a dedicated mode. Entry points: Analyzing screen, AI Recommended Crops screen (bottom "Enter Crop Manually"), and the recommendation error/empty states.
- Header "Add Crop Manually"; heading "Enter your crop details"; farm summary card is pre-filled with the actual farm (name + location). Sowing date is preserved from the calling flow; season defaults from the date but stays editable.
- No AI badge, no percentage, no "Top Pick", no fabricated reasons. The information card reads: *"FarmMate AI will prepare a crop plan based on the crop details you provide."* (via `_planContextText`: "FarmMate will plan for `farm` at `location` with `soil` soil.").
- "Create Crop Season" navigates to the same plan-generation screen as the AI path. It does not require a prior successful recommendation request.

---

## Screen 06 — Crop Plan Generation (new)

- Title "Crop Plan". Seedling illustration (from the approved Crops Dashboard asset) centered inside a circular progress ring on a soft mint background.
- **Progress honesty:** the backend generates a plan synchronously in one request (stages + activities created in one transaction; there is no progress endpoint). The screen therefore shows an **indeterminate ring + understandable loading text** — no percentages, no timers, no fake progress. The large percentage is never hardcoded. The ring turns into a static green ring with a check badge only after the plan has been persisted, reloaded, and found to contain stages (100% is never claimed without verification).
- Headings: running → "Creating your crop plan" / "`Crop` has been added. FarmMate AI is preparing a step-by-step plan and activities for your farm."; ready → "Your crop plan is ready"; failed → "Your crop has been saved" / "We couldn't prepare the crop plan right now. You can try again or continue to your crops."
- Generation status card: 5 planned steps (Analyzing farm and crop, Setting crop stages, Preparing key activities, Creating timely reminders, Organizing your crop calendar) with agriculture/calendar/reminder icons. Neutral circles while running or failed; green checkmarks only when the plan is verified ready (steps are planned work — they are shown as such, never as completed observations).
- Info card: "This usually takes a few moments. You can leave this screen anytime — your crop is already saved."
- Actions:
  - **Re-generate Plan** (outlined, refresh icon) — only in the failed state; disabled during an active run. Retries with the **same crop ID**; never creates another crop and never duplicates stages/activities. If the backend already created stages (generate refuses duplicates), loading the existing plan recovers from the partial success.
  - **Continue to Crops** (solid green, arrow) — enabled once a plan is available (or in the failed state, since the crop is saved); disabled while running, labeled "Preparing your plan...".
- Back/`PopScope` never re-triggers generation and reports `planReady`/`planFailed` to the caller.

---

## Navigation changes

- Screen 04 “Continue with X” → Screen 05 → (Create Crop Season) → Screen 06 → continue/back pops `planReady`/`planFailed` back through the chain; Screen 04 pops `true` when a crop was saved.
- Screen 04 / Analyzing / error-state “Enter Crop Manually” → Screen 05A → Screen 06 → pops `CropCreationOutcome`; 04 pops `true` when a crop was saved.
- Farm ID, farm info, planned sowing date, recommendation results, selected crop, suitability score, recommended season, variety, land area/unit, expected harvest, notes, created crop ID and plan status are carried across the flow via constructor parameters and the existing `CropProvider`/`CropRecommendationProvider`.
- Stale async responses cannot trigger navigation (requestId guards in both providers; manual flow is not interrupted by a late recommendation response — covered by tests).

---

## Assets used

| Asset | Path | Note |
| --- | --- | --- |
| Rice | `mobile/assets/crops/rice.png` | Bundled |
| Maize/maize, Corn | `mobile/assets/crops/maize.png` | Bundled (alias) |
| Groundnut/peanut | `mobile/assets/crops/groundnut.png` | Bundled (alias) |
| Tomato | `mobile/assets/crops/tomato.png` | Bundled |
| Cotton | `mobile/assets/crops/cotton.png` | Bundled |
| Banana | `mobile/assets/crops/banana.png` | Bundled |
| Chili/chilli | `mobile/assets/crops/chili.png` | Bundled (alias) |
| Sugarcane/sugar cane | `mobile/assets/crops/sugarcane.png` | Bundled (alias) |
| Generic fallback | `mobile/assets/crops/generic.png` | Used for chickpea/Bengal gram, blackgram/urad and wheat (no photos bundled) |
| Seedling illustration | runtime `SeedlingIllustration` widget | Reused from the approved Crops Dashboard drawable |

**Licensing / asset gap:** existing bundled crop photos are product assets already shipped in the app; no new asset files were added. Chickpea, blackgram/urad and wheat have no bundled photo, so they fall back to the generic illustration with a grass-icon error fallback. Adding real photos for these three crops is a known follow-up (report placeholder paths if desired: `assets/crops/{chickpea,blackgram,wheat}.png`).

---

## Verification

| Check | Command | Result |
| --- | --- | --- |
| Static analysis | `flutter analyze` | **Pass** (0 errors/warnings; only 12 pre-existing `withOpacity` deprecation infos in `crops_tab.dart`/`seedling_illustration.dart`, inherited from the original dashboard code) |
| Whitespace | `git diff --check` | **Pass** (only LF→CRLF normalization warnings) |
| Backend tests | `python -m pytest app/modules/ai_engine/tests app/modules/crop_recommendation/tests app/modules/locations/tests tests/test_seed_lgd_pincodes.py` | **249 passed** (1 unrelated warning) |
| Widget tests | `flutter test test/recommended_crops_screen_test.dart test/crop_plan_screen_test.dart test/crop_season_details_screen_test.dart test/crop_create_screen_test.dart test/analyzing_farm_screen_test.dart test/add_crop_screen_test.dart` | **62/62 passed** (all widget tests passed) |
| Device visual check | — | Not performed (no emulator/backend in this session) |

**What the tests cover:** 04 render/match chips/selection/continue→05/manual→05A/error-state manual/refresh same-context/failed refresh preserves cards/selection cleared when crop disappears/small-screen stacking; 05 summary card/Rabi on 6 Dec 2026 preserved/mismatch warning/harvest cleared when sowing passes it/land-area validation/notes counter/duplicate-submit guard/navigation to 06; 05A create-failure retry/plan-failure keeps crop + regenerate same crop ID/load-failure regenerate reuses plan/system-back outcomes (none/planReady/planFailed)/season regression group (Chickpea Rabi 6 Dec 2026, unknown-season fallback, Zaid override warning, year convention); 06 running (indeterminate ring, no percentage, disabled continue)/ready (green checks, continue)/failed (regenerate + continue)/regenerate recovery/startWithGeneration states/outcomes/small screens.

---

## Differences from the approved design

- Colors use the app's existing `AppColors` tokens (primary `#0B5737`, etc.) rather than the new spec hex values (`#075E35` family), consistent with the already-approved Screens 01–03 and the surviving design system.
- The “status card” on Screen 06 uses neutral circles + spinner for the five planned steps since the synchronous backend exposes no per-step progress; green checkmarks appear only after verified completion (this is the documented compromise for the no-progress-endpoint constraint).
- Crop photos: 84dp in cards (spec range 80–96dp); selected-crop summary on Screen 05 uses 72dp.
- `RecommendedCropModel.season` may be empty from the backend; the season chip is hidden in that case and Screen 05 derives a fallback from the date (with the mismatch warning, so the recommendation is never silently overwritten).

---

## Remaining blockers / follow-ups

1. **On-device visual approval** of the four screens (user).
3. Optional: bundled photos for chickpea/blackgram/wheat, and a real backend progress endpoint if a percentage is ever wanted on Screen 06 (architecture change, needs approval).
