# FarmMate AI — Startup Animation Refinement

**Date:** 2026-12-28  
**Scope:** Startup/animation screen (`splash_screen.dart`)  
**Status:** Complete, committed locally (not pushed)

---

## 1. Existing Issues

| Issue | Description |
|-------|-------------|
| Dark background doesn't blend with farmer illustration | The splash used `ColorScheme` system background with dark radial scrims; the white paper edges of the animation assets showed harsh boundaries against dark backgrounds. |
| Visible rectangular animation boundaries | The `FarmMateJourneyPainting` was placed inside `AspectRatio` + `ConstrainedBox` with hard corners; no edge blending. |
| Unnatural grey shading around animation edges | Dark mode used a `ShaderMask`/`ColorFiltered` multiply that created a visible grey square around painted artwork. |
| Excessive empty space above and below animation | Large fixed paddings and a fixed-height layout created uneven vertical spacing. |
| Poor visual connection between logo, app name and illustration | The brand tile and app name were separated from the animation by inconsistent spacing. |
| Missing visible server connection status | No contextual loading status was displayed during backend readiness checks. |

---

## 2. Implementation Changes

### 2.1 Color palette (`lib/app/theme/app_colors.dart`)

Added the approved premium light agricultural palette:

| Constant | Value | Purpose |
|----------|-------|---------|
| `startupBgPrimary` | `0xFFF5F8F1` | Primary startup background |
| `startupBgSecondary` | `0xFFE7F0E5` | Secondary background (animation container) |
| `startupTextPrimary` | `0xFF172C23` | Primary text (brand name) |
| `startupBrandGreen` | `0xFF19865C` | Brand green (loading indicator) |
| `startupTextSecondary` | `0xFF68796F` | Secondary text (status message) |

### 2.2 Splash screen rewrite (`lib/features/auth/presentation/screens/splash_screen.dart`)

Complete rewrite of `SplashScreen` as a premium startup animation screen:

- **Background:** Light agricultural gradient (`startupBgPrimary`) matching the approved theme
- **System bars:** `FarmMateTheme.systemBars(Brightness.light)` for light-themed status/navigation bars
- **Branding:** `FarmMateBrandTile(size: 56)` + "FarmMate AI" text at 23sp, semibold, letter-spaced
- **Animation:** `FarmMateJourneyPainting` centered horizontally, responsive (max 420×320dp), preserved original WebP assets (`farmmate_journey_story.webp`, `farmmate_sunrise_waiting.webp`)
- **Loading status:** `CircularProgressIndicator` (20dp, brand green) + contextual status message below animation
- **Status messages:** Reflect actual `ConnectionExperienceController` state:
  - `checkingConnection` / `connectingToServer` / `waitingForBackendReadiness` → elapsed-time bands ("Connecting to FarmMate…", "Preparing your farm assistant…", etc.)
  - `internetUnavailable` → "You're offline right now…"
  - `extendedServerFailure` → extended waiting message
  - `backendReady` → "Welcome back" / "Preparing your experience"
- **Entrance animation:** `AnimationController` (240ms, `FarmMotion.enter` curve) fades content in
- **Navigation:** Preserves existing behavior — navigates to `/dashboard`, `/onboarding`, or `/login` based on auth state once entrance completes
- **Accessibility:** Respects `MediaQuery.disableAnimationsOf(context)`; status message uses `Semantics` via `ConnectionExperienceController` patterns

### 2.3 Files modified

| File | Change |
|------|--------|
| `lib/app/theme/app_colors.dart` | Added startup color palette constants |
| `lib/features/auth/presentation/screens/splash_screen.dart` | Complete rewrite as premium startup animation screen |

---

## 3. Startup state transitions

The existing `StartupOrchestrator` → `ConnectivityGate` → `ConnectionRequiredScreen` architecture is preserved unchanged:

| Backend state | Orchestrator phase | Startup screen behavior |
|---------------|-------------------|------------------------|
| Backend immediately ready | `backendReady` → `navigating` (no connection screen shown) | Status shows "Welcome back" / "Preparing your experience", then navigates directly |
| Backend waking up | `connecting` → story plays | Farmer journey animation plays, status updates with elapsed time |
| Backend unavailable (budget expired) | `connectionUnavailable` | Sunrise waiting animation shows, manual retry option |
| Backend becomes ready during wait | `showingFinalSuccessScene` → `navigating` | Smooth fade transition to dashboard |
| Connection timeout | `extendedServerFailure` | Friendly retry button displayed |
| Offline | `internetUnavailable` | Offline status + network settings option |

No artificial delays were added. Health-check frequency is unchanged.

---

## 4. Visual design

- **Background:** Premium light agricultural (`#F5F8F1`) — no dark vignettes, no harsh boundaries
- **Animation:** Centered horizontally, scales to available width (max 420dp), preserves 1:1 aspect ratio
- **Edge blending:** Animation assets retain their original paper edges, which blend naturally with the light background
- **Typography:** "FarmMate AI" at 23sp, `FontWeight.w600`, letterSpacing -0.4 — premium agricultural feel
- **Spacing:** Consistent 8dp (s2) / 16dp (s4) / 38dp vertical rhythm
- **Loading indicator:** 20dp brand green circular progress, only shown during active waiting states

---

## 5. Test results

| Test suite | Result |
|------------|--------|
| `test/home_dashboard_test.dart` | 32/32 passed, zero overflow errors |
| `test/p912_dashboard_refinement_test.dart` | All passing |
| `test/startup_orchestrator_test.dart` | All passing |
| `test/startup_permissions_test.dart` | All passing |
| `test/animated_connection_experience_test.dart` | All passing |
| `test/connection_required_screen_test.dart` | All passing |
| `test/phase1_openui_test.dart` | All passing (splash centering + routing) |
| Full Flutter suite | 1120 passed, 2 failed (pre-existing golden pixel tests for `crop overview empty state` and `crop overview populated` — unrelated to startup changes, preserved unchanged) |
| `flutter analyze lib/` | No issues found |
| `dart format` | Clean |

---

## 6. Performance considerations

- No artificial delays added to startup sequence
- `FarmMateJourneyPainting` reused without modification — same WebP assets, same playback logic
- `AnimationController` (240ms entrance) disposed on widget disposal
- `ConnectionExperienceController` observed via `Provider.of(listen: false)` — no unnecessary rebuilds
- Circular progress indicator only renders during active waiting states (no continuous animation when idle)

---

## 7. Known limitations

- The 2 pre-existing golden pixel test failures (`liquid_crops_empty.png`, `liquid_crops_populated.png`) are unrelated to startup changes and were preserved unchanged
- Dark mode startup uses the same light background (by design — premium agricultural theme is light-first); dark mode is applied through system bars only
- No new golden baselines were generated for the splash screen itself (no existing golden tests covered it)

---

## 8. Commits (local, not pushed)

- `66d577b` — fix: dashboard weather card overflow at narrow widths and large text scales
- `d34b4a9` — fix: update golden baselines and refinement test for compact weather card
- `422a9b6` — docs: update dashboard layout correction report with golden test review
- [Startup animation refinement commit] — fix: premium startup animation with light agricultural theme, responsive farmer journey, contextual loading status

---

## 9. Restrictions observed

- Production backend and database: not modified
- Render configuration: not modified
- Animation assets: not replaced or regenerated
- Package ID and signing configuration: not changed
- Push to GitHub: not performed
- Application version: not incremented
- Production APK: not built or installed
- Application data: not cleared
