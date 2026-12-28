# FarmMate AI — Weather Release Readiness

**Audit date:** 2026-12-29
**Project:** `D:\Projects\Farmate_AI`
**Production branch reviewed:** `main` (local, tracking `origin/main`)
**Final status: CONDITIONAL GO** — source is ready for owner review with two
historical crop-golden exceptions. This is not production-deployment approval
or public-distribution approval.

## Executive summary

- The two crop-overview golden mismatches are unchanged historical failures.
  They reproduce at the same image dimensions on clean `e71bace` and in the
  current checkout. No golden was regenerated.
- The four `phase1_openui_test.dart` failures were introduced after the
  pre-weather baseline. Three came from test assumptions that no longer matched
  the redesigned details screen and its localized compass-code input. The audit
  also exposed a real wind-metric clipping issue at narrow widths / large text;
  that responsive defect is fixed.
- The complete Flutter suite has **1,155 passed, 2 failed, 0 skipped**. The only
  failures are the two historical crop goldens below.
- Backend weather tests: **201 passed**. Flutter analysis: **no issues**.
- Both saved farms previously passed local live Flutter-to-backend loading and
  manual-refresh verification. The new production change is presentation-only.
- Credential cleanup commit `0f7c1e2` is in the branch history. Production
  Render configuration, current public Firebase key restrictions, and Brevo
  rotation status still need owner-side confirmation.
- No push, production deploy, APK build/install, provider change, or golden
  regeneration was performed.

## Six failure audit

### Crop-overview golden tests — proposed controlled exceptions

| Test | Expected / actual | Historical comparison | Classification / release impact |
|---|---|---|---|
| `test/goldens/liquid_sections_golden_test.dart` — `crop overview empty state` | Golden **390×424**, current capture **390×400**. | Re-ran on clean `e71bace`; same mismatch. The earlier dashboard release report also records identical dimensions on clean `e71bace` and `5b8964f`. | **Pre-existing, unrelated visual baseline mismatch.** Not introduced by weather work. Do not regenerate. Proposed controlled exception requires owner approval. |
| `test/goldens/liquid_sections_golden_test.dart` — `crop overview populated` | Golden **390×353**, current capture **390×329**. | Re-ran on clean `e71bace`; same mismatch. The earlier dashboard release report records identical dimensions on clean `e71bace` and `5b8964f`. | **Pre-existing, unrelated visual baseline mismatch.** Not introduced by weather work. Do not regenerate. Proposed controlled exception requires owner approval. |

Both named golden tests fail at the image-size comparison, not at a weather
assertion. Crop-overview source and golden files were not changed by this audit.
The full suite ran with unrelated pre-existing working-tree edits still present;
the identical clean historical reproduction confirms these failures are not a
weather regression.

### `phase1_openui_test.dart` — all four failures

The complete file passed **13/13** on clean pre-weather commit `2279388`.
Therefore these failures were newly introduced after that baseline, in the
Weather Details redesign at `89f84ff` or its test contract, not historical
exceptions. The four corrected cases now pass.

| Test | Before-fix expectation / actual | Root cause and classification | Production defect? / correction |
|---|---|---|---|
| `wide weather detail puts all three range cards on one row` | The test searched for a `WeatherGlassCard` ancestor of the text `Rainfall`; none existed, so the card-position assertion could not run. | **Outdated test structure.** The redesign replaced the old range-card composition with section cards and metric tiles; the test was still asserting the former layout. | No direct production defect from the missing old widget. Updated the assertion to verify the current wind-analysis two-column grid at wide width. No redesign or test disablement. |
| `wind direction and metrics do not clip at 1.0 x` | Expected exact text `Northeast`; the current screen did not render that exact string. | **Outdated fixture input.** The test supplied a full direction word, while the provider contract supplies a compass code and the screen localizes known codes. | No clipping at this scale after using realistic `NE` fixture input. Test now verifies rendered localized text and actual paragraph overflow state. |
| `wind direction and metrics do not clip at 1.4 x` | Same missing `Northeast` match. | Same **outdated fixture input** as the 1.0× case. | No clipping at this scale after fixture correction. Test now checks `RenderParagraph.didExceedMaxLines`, rather than treating the widget’s configured ellipsis policy as proof of clipping. |
| `wind direction and metrics do not clip at 2.0 x` | Same missing `Northeast` match. After correcting the fixture, the direction label exceeded its max lines in the narrow wind row. | **Outdated fixture plus actual responsive regression.** The redesigned wind compass consumed horizontal room beside a two-column metric grid; at 2.0× the direction label was clipped. | **Yes, production defect; fixed.** The compass moves below the metrics when section content is narrow, and metric grids become one column when scaled tile width is insufficient. No API/data behavior changed. |

The revised `phase1_openui_test.dart` passes **13/13**. The responsive change
keeps the existing side-by-side composition where it fits and stacks only at
narrow content widths; large text can use a wider metric tile. The approved
Home dashboard and Weather Details visual systems were otherwise preserved.

## Corrections applied

- `mobile/lib/features/weather/presentation/screens/weather_detail_screen.dart`
  now protects wind labels from clipping by adapting compass placement and
  metric-column count to available width and text scale.
- `mobile/test/phase1_openui_test.dart` now uses the provider compass-code
  fixture (`NE`), checks the current metrics layout, and tests actual line
  overflow instead of a `TextOverflow.ellipsis` property.
- No weather data mapping, API, coordinate handling, cache, provider, dashboard
  rain behavior, golden, or backend code changed in this audit.

## Final verification

| Check | Result |
|---|---:|
| Full `flutter test` | **1,155 passed, 2 failed, 0 skipped** |
| Remaining failures | Only the two crop-overview golden exceptions above |
| `flutter test test/phase1_openui_test.dart` | **13 passed** |
| `flutter test test/weather_detail_regression_test.dart` | **35 passed** |
| `flutter test test/home_weather_fallback_test.dart` | **9 passed** |
| Backend `pytest app/modules/weather/tests -q` | **201 passed**, 1 dependency deprecation warning |
| `flutter analyze` | **No issues found** |
| Dart formatting check | **No unformatted in-scope files** |
| Local live Flutter weather check | Both farms loaded and manually refreshed successfully; details in the prior regression/live-local reports |

### Preserved weather checks

- **Saved-farm coordinates and precision:** repository/provider tests verify
  saved farm coordinates are sent without rounding; farm and device contexts
  remain separate.
- **Current-hour vs daily rain:** dashboard uses current-hour probability only;
  nullable values stay unavailable and zero remains valid. Daily probability
  remains separate in Weather Details.
- **Forecast depth and metrics:** model/repository tests cover complete hourly
  and daily mappings; prior live verification matched 72 hourly rows and 3
  daily rows for each farm.
- **Cache isolation:** nearby coordinates do not collapse to one request/cache
  key; backend tests cover per-coordinate cache and forecast-boundary behavior.
- **Farm switching, refresh, loading, errors:** provider and Details tests cover
  coordinate switching, stale-request protection, refresh freshness, retained
  old data on failure, retry state, and the loading/refresh race fixes.
- **Localization/themes:** English, Telugu, and Hindi widget/localization
  coverage passes. Light and dark weather-theme tests pass. System appearance
  is wired through platform brightness in `main.dart`; the prior RC2 device
  report records a System-mode exercise. This audit did not repeat a device
  session.
- **Approved UI:** no Home dashboard source was changed. Weather Details keeps
  its established theme and section design; only responsive wind metrics
  behavior changed to prevent clipping.

## Security and configuration status

- **Credential cleanup:** `0f7c1e2` (`security: replace unverified credential
  values with explicit placeholders`) is an ancestor of the candidate branch.
- **Tracked credential scan:** the tracked-file pattern scan found explicit
  placeholders, code/environment references, and test fixtures; no private
  backend/provider credential was identified. It also finds the generated
  Firebase client API-key field in `mobile/lib/firebase_options.dart`. That is
  public client configuration, not a server secret; Firebase project ownership
  and API restrictions still require owner verification. This was a pattern
  review, not a binary audit or cryptographic certification.
- **Local environment files:** no `.env` file is tracked. `backend/.env` and
  `backend/.env.test` remain ignored. The WeatherAPI value was not read or
  printed.
- **WeatherAPI rotation:** the 2026-12-29 live-local verification records the
  owner’s confirmation that previously exposed WeatherAPI candidates were
  revoked and rotated. Old values remain in Git history; history was not
  rewritten. Current production Render configuration was not accessed.
- **Database credential:** the 2026-12-22 P8.3.2 report records owner-approved
  rotation, local/Render environment update, and rejection of the old value.
  That report still marks confirmation of the deployed Render revision as
  blocked.
- **Brevo credential:** the latest explicit historical audit says external
  Brevo key rotation was not performed. No later rotation evidence was found
  in this audit. Owner must confirm whether any real Brevo key was exposed and
  rotate it if necessary before production use.
- **Secret-scan limits:** no `gitleaks`/`trufflehog` executable was available.
  The local scan did not expose values and cannot certify the complete Git
  history or ignored files. No credentials were printed during this audit.

## Commits and production-branch integration plan

### Weather/security ancestry

- `2857101` — `Fix farm-coordinate weather lookups` (already in `origin/main`).
- `0499930` — distinguish current-hour and daily rain probability.
- `5ecabeb` — complete coordinate-based forecast mapping.
- `89f84ff` — Weather Details redesign.
- `d13101e` — Weather Details regression coverage/documentation.
- `9fc846d` — clarify dashboard correction scope.
- `0f7c1e2` — replace unverified credential values with explicit placeholders.
- `a69a08d` — fix stale loading state and prior weather regressions.
- Audit correction commit: responsive wind metrics and test contract (to be
  committed separately).
- Audit report commit: this report and the superseding note in the prior
  verification report (to be committed separately).

At audit start, `main` was **7 commits ahead** of `origin/main` at `2279388`;
`origin/main` was an ancestor, with no local divergence. After the two audit
commits, the expected local stack is **9 commits ahead**. Do not cherry-pick
individual weather commits out of order: the mapping, UI, regression, security,
and final-audit commits are a dependent candidate stack.

**Proposed integration:** owner reviews the two crop-golden exceptions and
security prerequisites; then refresh `origin/main`, verify it has not diverged,
review the complete `main` stack as one candidate, and rerun the final gate on
the exact integration commit. This audit did not push or merge.

## Release gates

### Internal release readiness

**Conditional.** The weather source/regression gate is ready for owner review
with exactly two historical crop-golden exceptions. Before internal release
sign-off, obtain approval for those exceptions, confirm Brevo exposure/rotation,
verify the Firebase client project/restrictions, and check production Render
configuration and deployed revision. A production smoke test and device
acceptance are still separate steps.

### Public distribution readiness

**Not ready.** No release APK was built or installed in this task. Production
Render settings and live revision were not verified here. Release signing,
version/artifact verification, authenticated device smoke testing, and owner
approval remain prerequisites. Existing untracked APKs were left untouched.

## Final decision

**CONDITIONAL GO** — internal source integration only, after owner approval of
the two unchanged crop-golden exceptions and completion of the documented
security/configuration prerequisites. This does **not** authorize a production
deployment, Git push, APK build/install, or public distribution.
