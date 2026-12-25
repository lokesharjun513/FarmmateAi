# FarmMate AI — Open UI Interaction Research and Audit

**Baseline:** FarmMate AI `1.0.4+7`, installed on RMX3031 (Android 13, 1080 × 2400, wireless ADB).  
**Reference:** [21ar/open-ui](https://github.com/21ar/open-ui), [gallery](https://openui.lol/), [AI lookup guide](https://github.com/21ar/open-ui/blob/main/AI.md).  
**Phase:** Research and planning only. No FarmMate source, backend, database, icon, logo, Render setting or APK was changed.

---

## 1. Research method and limitations

1. Read `README.md`, `AI.md`, `guides/index.json`, `library/index/inventory.csv` (3,242 records), `APPS.md` and `browse/tags.md`.
2. Selected 22 open-ui recordings across 12 priority areas using `AI.md`'s rule: one close functional match plus one example with a different constraint.
3. Read each `guides/references/<code>/DESIGN.md` for behavior, gestures, effects and implementation checks, and inspected each reference's poster image (`image-0.png`).
4. Audited the current Flutter source under `mobile/lib/` and the [build 7 device captures](../reports/FarmMate_AI_1.0.4_7_REFINEMENT.md).

**Honest limits:** The DESIGN.md guides do not publish exact millisecond timings or cubic-bezier curves. Video metadata gives clip duration and frame rate only, and the sampled brightness tables are coarse (≈0.35 s intervals). Video frame scrubbing was not available because `ffmpeg` is not installed on this workstation and PyPI was unreachable during the research window. Timings below are therefore **estimated from the written motion descriptions and clip metadata**, not measured frame by frame. Any exact FarmMate values proposed are implementation targets derived from the existing `FarmMotion` tokens, not claims about the references.

**Licensing:** The open-ui repository is used only as a design/interaction reference. No React, CSS, JavaScript, video, poster or image asset from it is copied into FarmMate. Proposed work uses Flutter primitives and the existing FarmMate tokens, icons and artwork. Before including any third-party asset in a later implementation, verify its source license.

---

## 2. Current screen inventory

The router in `mobile/lib/app/router/app_router.dart` defines 22 paths; `mobile/lib/features/` contains 48 `*screen.dart` / `*_tab.dart` files, including legacy and placeholder views. Current build 7 destinations are the five-tab curved floating shell (Home, Farms, Ask AI, Crops, Tasks) plus Profile, Notifications and detail flows.

| Area | Screens and routes | Current interaction state |
|---|---|---|
| Authentication | Splash, Login, Register, Confirm email, Forgot password, Verify email OTP, Verify OTP, Set new password, Password changed | 240–280 ms staggered cubics, reduced-motion bypass, OTP `AnimatedSwitcher`, shared brand tile. |
| Onboarding | Post-login onboarding (4 steps incl. Add farm), Analyzing farm, AI loading, Recommendation refresh | One `FarmEntrance` per step (replaces a former per-frame allocation), 240 ms containers, selectable cards, location explanation. |
| Dashboard | Liquid dashboard, Main shell, Home, older Dashboard and Dashboard tab | Approved layout, weather carousel, quick actions, My Farms, Ask AI card, curved notched navigation. Soft elevation, 12-sigma glass, `PressScale`, `ListEntrance`. |
| Weather | Weather carousel card, Weather detail | `PageView` + dot indicators, refresh button at 0.96 press scale, scroll-animated weather theme (600 ms), translucent `SliverAppBar`, hourly/daily rows, Sun and daylight, technical details. **Observed issues:** transparent header shows content through it while scrolling; wind-direction card truncates to `Wind dire…`. |
| Farms | Farms tab, Farm detail, Add farm, Edit farm, Location picker | `SliverList.builder`, `AnimatedSize` expand (240 ms), overflow `PopupMenuButton` with anchored 240 ms animation, staggered rows, drag-cancellable press. |
| Crops | Crops tab, Crop detail, Crop plan, Crop create, Add/Edit crop, Crop season details, Recommended crops | Grouped `SliverList`, `PageView` crop carousel with dot indicators, `AnimatedContainer` filter (220 ms), expandable recommendation reasons, `FarmNumbers` area formatting. |
| Tasks | Tasks dashboard, Farm tasks, Activity deep link, Activity details, Farm history | Progress cards and bands (`FarmProgressCard`), `ActivityTile`, filter `PopupMenuButton`, scroll-to-date via `Scrollable.ensureVisible` (240 ms), `ListEntrance`. |
| FarmMate Intelligence | Ask FM screen, Conversation (suggestions, composer, answer), AI chat bubble, greeting card, Intelligence orb | 220 ms `AnimatedSize` composer, keyboard-aware repositioning, 160 ms answer fade/slide, live `Dictation` level/seconds, `IntelligenceOrb` halo stopped when `TickerMode` disabled. |
| Voice | Voice screen, `_Wave` painter | 1,800 ms phase-driven waveform driven by live audio level; `TickerMode` and reduced-motion handling; microphone requested only on activation. |
| Notifications | Notification centre, Notification preferences | Grouped rows, `ListEntrance`, `PressScale` on time/value selectors, read state managed by provider. |
| Profile and settings | Profile tab, Profile screen, Edit profile, About dialog | Grouped sections, 18 dp concentric group radius, appearance/language pickers, About version dialog with original brand tile. |
| Legacy / placeholders | AI, Crops, Farms, Profile placeholder screens, `AIDashboardScreen`, `DashboardScreen`, `DashboardTab`, `HomeTab`, `ProfileScreen` | Present in source; no new routes. Included in token/theme audit. |

---

## 3. Existing interaction audit (build 7)

| Standard | Verified implementation | Source |
|---|---|---|
| 240 ms standard transitions | `FarmMotion.standard = 240 ms`; `FarmPageTransition`, popup menus, containers, OTP switchers | `mobile/lib/app/theme/farm_motion.dart`, `farmmate_theme.dart` |
| 0.96 press scale + spring release | 90 ms `easeOutCubic` press, spring (stiffness 350, damping 26), drag cancellation, nested pointer ownership, reduced-motion bypass | `mobile/lib/shared/widgets/press_scale.dart` |
| 32 ms stagger, capped at 160 ms | First six positions tracked per `Scrollable`; no replay on scroll/rebuild | `FarmMotion`, `ListEntrance` |
| Soft shadows, concentric radii, tinted neutrals | `FarmMateMetrics.shadow`, 12-sigma glass, 22/18/14 and 24/16 dp radii, green-tinted surfaces | `farmmate_theme.dart`, `dashboard_tokens.dart`, `dashboard_section.dart`, `glass_container.dart` |
| Vector iconography | `DashboardGlyph`, `Icons.grass_rounded` brand tile, rounded Material icons; decorative emoji replaced | `dashboard_icons.dart`, `farm_mate_brand_tile.dart`, `ai_greeting_card.dart` |
| Locale-aware numbers | Indian grouping, area up to 2 decimals, tenths rainfall, whole degrees/percent, secondary currency decimals | `mobile/lib/shared/farm_numbers.dart` |
| Reduced motion | `MediaQuery.disableAnimationsOf` across motion, press, carousel, orb, waveform, timers; `TickerMode` on live animations | `farm_motion.dart`, `press_scale.dart`, `intelligence_orb.dart`, `voice_screen.dart` |
| Official branding | `FarmMateBrandTile` (original gradient `#2BB078 → #13653F`, `Icons.grass_rounded`); native splash and launcher use existing `@mipmap/ic_launcher` | `farm_mate_brand_tile.dart`, Android resources |
| Performance baseline | Median **16.911 ms**, p95 **17.034 ms**, **0.24%** intervals > 25 ms (6 swipes, 412 intervals, SurfaceFlinger `--latency`) | [build 7 report](../reports/FarmMate_AI_1.0.4_7_REFINEMENT.md) |

**Already well covered:** page/popup transitions, press feedback, list stagger, glass blur reduction, brand continuity, reduced motion, keyboard-aware composer visibility, live waveform timing, locale formatting.

---

## 4. Selected Open UI references

All links point to the repository's `DESIGN.md` guides. `https://openui.lol/` is the public gallery (it presented a sign-in challenge to unauthenticated fetching). Timing and easing are **qualitative estimates** from the guide prose; FarmMate targets are our proposed translation into the existing 240 ms / cubic / spring system.

| Code | Source app & reference | Trigger | Timing & easing (estimated) | Anchoring | Gesture | Accessibility notes | Flutter approach | Expected cost |
|---|---|---|---|---|---|---|---|---|
| [1109437125](https://github.com/21ar/open-ui/blob/main/guides/references/1109437125/DESIGN.md) | Apple Weather — *Weather Watch Scroll* | Tap a metric or scroll a forecast | Smooth crossfade + subtle scale + vertical slide; spring-like settle | Header and selected metric remain the spatial anchor | Tap, scroll/scrub | Preserve the anchor across states; recheck after text resizing; disable depth effects for reduced motion | `SliverAppBar` with opaque/scaled scrim, `AnimatedAlign`/`FadeTransition` on hero metric, `NotificationListener` scroll progress | Very low: 1–2 transform/opacity layers |
| [1294438621](https://github.com/21ar/open-ui/blob/main/guides/references/1294438621/DESIGN.md) | Airbnb — *Review Button Morph to Razorpay on Scroll* | Scroll to reveal price breakdown | Scroll-scrubbed width/color/text transition | Floating bottom action stays pinned | Vertical scroll | Keep hit testing aligned with the visible button; avoid animated text clipping | Scroll-linked `Animatable` / `Tween` on a pinned action; no shader | Very low |
| [1487118317](https://github.com/21ar/open-ui/blob/main/guides/references/1487118317/DESIGN.md) | Circle — *Menu Dropdown Morph* | Tap category pill | Spring scale-open, staggered action items, reverse morph on dismiss | Pill → menu is a single visual anchor | Tap | Single anchor, transfer focus only when destination is interactive, reversible mid-flight, no overshoot for reduced motion | `MenuAnchor` / `CompositedTransformFollower` with `FarmMotion.menu`, or shared-geometry `OpenContainer`-style transition | Low; avoid blur and large morphing shaders |
| [1313653372](https://github.com/21ar/open-ui/blob/main/guides/references/1313653372/DESIGN.md) | Apple Books — *Menu Pop* | Tap compact menu icon | Fast spring-like grow/shrink + fade, collapse toward bottom-right icon | Bottom-right circular icon | Tap | Preserve anchor, expose pressed/released states, cancellation distinct from activation, no transparent hit blocker | `MenuAnchor` with 240 ms `FarmMotion.menu`, scale from trigger alignment | Very low |
| [1442439473](https://github.com/21ar/open-ui/blob/main/guides/references/1442439473/DESIGN.md) | Bevel — *Fab Icon Rotate Menu Pop* | Tap FAB | Fast spring collapse, icon rotation, staggered fade/shrink | FAB remains anchor | Tap | Focus containment, restore opener on dismissal, test partial dismissal with keyboard, reduced motion | Icon rotation via `AnimatedRotation` + `MenuAnchor`; **skip** the background blur | Low without blur; high if `BackdropFilter` added |
| [1641945550](https://github.com/21ar/open-ui/blob/main/guides/references/1641945550/DESIGN.md) | Bevel — *Personality Picker Dark Mode* | Horizontal swipe / tap CTA | Smooth spring-resistance paging, staggered quote/copy entrance | Selected persona centered | Swipe, tap | Short drag cancels, fast flick commits, next/previous controls, final state reachable if entrance interrupted | `PageView` with committed index separate from drag progress; `ListEntrance` for text | Low–medium; avoid character morph/glow |
| [1946922286](https://github.com/21ar/open-ui/blob/main/guides/references/1946922286/DESIGN.md) | District — *Weekend Pick Card Scroll Snap* | Vertical scroll | Interpolated height/opacity/visibility from focal distance | Centered card is focal anchor | Scroll/scrub | Keep inactive rows readable, offer explicit selection controls | `PageView` or scroll-offset-driven `AnimatedContainer` scale/opacity for adjacent crop cards | Low if transform/opacity only |
| [1365871322](https://github.com/21ar/open-ui/blob/main/guides/references/1365871322/DESIGN.md) | Revolut — *Select Plan Tab Scroll* | Tab tap or horizontal swipe | Synchronized crossfade + horizontal translation; sticky CTA | Tabs and bottom CTA anchored | Tap, swipe | Crossfade text in lockstep with selection; reduced motion swaps without travel | `PageView` + crossfading labels; keep existing no-gradient background | Low (skip 3D card morph and ambient gradient) |
| [1975833472](https://github.com/21ar/open-ui/blob/main/guides/references/1975833472/DESIGN.md) | Family — *Bottom Navigation Interaction* | Tap a tab | Sliding pill indicator with spring physics; center action shows/hides with buoyant spring | Floating bottom dock | Tap | Preserve selected semantics and touch targets; reduced motion removes overshoot | `AnimatedAlign`/slide indicator inside `NotchedNavBar`, 240 ms cubic or light spring | Very low |
| [1406216614](https://github.com/21ar/open-ui/blob/main/guides/references/1406216614/DESIGN.md) | Swiggy Instamart — *Curve Swipe Bottom Navigation* | Horizontal drag on cards/dock | Scrubbed scale + opacity along a curve | Curved dock | Drag, swipe | Keyboard/stepper alternative to dragging | **Not adopted:** would replace the approved FarmMate floating curved navigation with a product-thumbnail dial | N/A |
| [1191553532](https://github.com/21ar/open-ui/blob/main/guides/references/1191553532/DESIGN.md) | Joi — *Pricing Plan Accordion Scale* | Tap tier | Responsive height expansion + fade of subtitle/badge, spring-like | Selected tier card | Tap | Avoid clipping long localized strings; animate height within reduced-motion limits | `AnimatedSize` / `AnimatedContainer` with 240 ms `FarmMotion` on farm card expansion; no scale distortion of text | Low |
| [1234517672](https://github.com/21ar/open-ui/blob/main/guides/references/1234517672/DESIGN.md) | Todo CLI — *Task Complete Interaction* | Tap task | Staggered segmented progress fill, counter ticks 0→50→100% | Top progress bar | Tap | Announce committed value; no flashing neon; reduced motion final state only | 'Ripple' progress band update via `AnimatedContainer`, 32 ms stagger capped at 160 ms | Very low (skip glow/neon ticker) |
| [1341175694](https://github.com/21ar/open-ui/blob/main/guides/references/1341175694/DESIGN.md) | Numo — *Task Complete Animation* | Tap checkbox | Spring toast, confetti burst, tooltip | Toast anchored top | Tap | Non-blocking, reduced motion, no punitive delay | **Not adopted as shown:** confetti + XP gamification does not fit a farming utility | N/A |
| [1537470026](https://github.com/21ar/open-ui/blob/main/guides/references/1537470026/DESIGN.md) | Monogram — *Keyboard Icon Morph to Chat Input* | Keyboard show/hide, tap keyboard icon | Input container expands/collapses in sync with keyboard, spring-like | Bottom composer dock | Tap, keyboard | Preserve focus and draft text, accessible toggle labels, reduced motion | `AnimatedSize` + `ViewInsets` padding; keep composer anchored above keyboard, independent of decorative morph | Low |
| [1248673741](https://github.com/21ar/open-ui/blob/main/guides/references/1248673741/DESIGN.md) | Monogram — *Pulse Sweep Chat Response Reveal* | Tap suggestion | Loading in pill, full-screen pulse sweep, dock morph, staggered response reveal | Composer dock | Tap | Primary action reachable during entrance, reduced motion | Adopt only restrained 32 ms staggered answer blocks and loading state; **skip** full-screen pulse sweep | Low (sweep would be high) |
| [1300852530](https://github.com/21ar/open-ui/blob/main/guides/references/1300852530/DESIGN.md) | Lume — *Load Weather Interaction* | Weather load complete | Grid slides/fades out, dashboard fades/slides up with subtle stagger, shimmer then typing | Weather card area | Automatic | Keep cached values visible, retry reachable, reduced motion | Skeleton → content crossfade, `ListEntrance`, subtle non-looping shimmer on the active skeleton only | Low–medium |
| [1490070453](https://github.com/21ar/open-ui/blob/main/guides/references/1490070453/DESIGN.md) | Good Air — *Time Slider Dynamic Weather* | Scrub/play hourly timeline | Background color crossfade in lockstep with hourly temperature/condition | Bottom time slider + hero temperature | Scrub | Direct pointer tracking, preserve starting value on cancel, keyboard/stepper alternative, long localized labels | Hourly selection crossfades of temperature/condition only; **keep** existing weather theme tied to solar phase, no sky-theme takeover | Low (color crossfade only) |
| [1334528278](https://github.com/21ar/open-ui/blob/main/guides/references/1334528278/DESIGN.md) | ChatGPT — *Voice Blob Gradient Interaction* | Close voice mode | Center orb rapidly shrinks + fades, chat controls fade in | Center orb | Tap | Preserve focus return, reduced motion | 240 ms reverse scale/fade of `IntelligenceOrb` on voice close; **skip** fluid gradient morph | Very low |
| [1337818283](https://github.com/21ar/open-ui/blob/main/guides/references/1337818283/DESIGN.md) | Claude — *Voice Selection Border Pulse* | Swipe voice options; audio preview | Centered card snap; border pulse synchronized to speech cadence | Centered voice card | Swipe | Dot indicator, keyboard alternative | Farmers do not choose voices; use existing level-driven `_Wave` and orb. **Not suitable** as a voice-picker effect | N/A |
| [1962185361](https://github.com/21ar/open-ui/blob/main/guides/references/1962185361/DESIGN.md) | District — *No Internet Empty State* | Offline / empty | Continuous 3D flashlight pendulum with sweeping beam | Bottom retry CTA | Idle | Static end state for reduced motion, long localized strings, no clipping | Adopt only the principle of a clear static retry CTA. **Skip** continuous 3D idle animation | Low static; high 3D idle |
| [1732845544](https://github.com/21ar/open-ui/blob/main/guides/references/1732845544/DESIGN.md) | Strava — *Save Activity Morph Path* | Tap Save Activity | Rapid path scale/morph sweep into celebration, fade to detail with bottom slide | GPS path → celebration | Tap, slide | Focus containment, reduced motion | **Not suitable:** full-screen celebration transition interrupts farm task workflows | N/A |
| [1099903945](https://github.com/21ar/open-ui/blob/main/guides/references/1099903945/DESIGN.md) | Threads — *End Scroll to Swipe Back* | Overscroll at end of thread | Circular back arrow scrubbed by pull distance, spring commit | Bottom edge arrow | Pull, scroll | Must not hijack normal scrolling; reduced motion | Use as a conceptual reference for predictable back cues, not the pull gesture itself | Low if only system back handling |
| [1912445398](https://github.com/21ar/open-ui/blob/main/guides/references/1912445398/DESIGN.md) | Bevel — *Onboarding Continue Page Transition* | Tap Continue | Cards slide left/right with slight spring overshoot, copy fades down/up, dots update | Center card + bottom CTA | Tap | Final state reachable even if entrance interrupted | Adopt only direction-aware exit/entry within `FarmEntrance`; **skip** card carousel spring | Low |

---

## 5. Prioritized refinements (12 requested areas)

Classification: **Already implemented**, **Recommended improvement**, **Optional enhancement**, **Not suitable for FarmMate**.

| # | Area | Classification | Priority | Complexity |
|---|---|---|---|---|
| 1 | Weather detail header and scrolling | **Recommended improvement** | **P0** | Low |
| 2 | Truncated wind-direction label | **Recommended improvement** | **P0** | Low |
| 3 | Contextual dropdown and menu animations | **Already implemented** + **Recommended improvement** (anchor/width polish) | P2 | Low |
| 4 | Weather and crop carousel interactions | **Already implemented** + **Recommended improvement** (short-drag/flick + controls) | P2 | Low–Medium |
| 5 | Floating navigation transitions | **Already implemented** + **Optional enhancement** (indicator glide) | P3 | Low |
| 6 | Farm card interactions | **Already implemented** + **Recommended improvement** (accordion + menu anchoring) | P2 | Low |
| 7 | Task completion feedback | **Recommended improvement** (restrained) / **Not suitable** (confetti/XP) | **P1** | Low |
| 8 | FarmMate Intelligence composer | **Already implemented** + **Recommended improvement** (focus/keyboard dock) | **P1** | Low |
| 9 | AI loading and response transitions | **Already implemented** + **Recommended improvement** (staggered answer reveal) | P2 | Low |
| 10 | Voice listening interface | **Already implemented** + **Optional enhancement** (exit shrink) | P3 | Low |
| 11 | Loading, empty and error states | **Already implemented** + **Recommended improvement** (recovery clarity) | P2 | Low |
| 12 | Screen transitions and back navigation | **Already implemented** + **Recommended improvement** (directional reverse) | **P1** | Low |

### 1. Weather detail header and scrolling — P0, Recommended improvement

- **Before:** `SliverAppBar` is transparent and pinned at `expandedHeight: 0`. In the build 7 capture, scrolled hourly/daily content passed visibly behind the back button and title, reducing contrast.
- **After:** A tinted, diffused scrim fades in over the first ~120 px of scroll (240 ms equivalent, scroll-linked), keeping the back/refresh controls legible without adding a heavy opaque bar or blur. The hero temperature and metric crossfade remain anchored to the card, following [Apple Weather Watch Scroll (1109437125)](https://github.com/21ar/open-ui/blob/main/guides/references/1109437125/DESIGN.md); the pinned control follows [Airbnb (1294438621)](https://github.com/21ar/open-ui/blob/main/guides/references/1294438621/DESIGN.md)'s anchor principle without morphing its label.
- **Accessibility:** Keep ≥ 4.5:1 contrast for title/icons on the scrim, preserve tooltips and `Semantics` for back/refresh, and provide a static opaque bar for reduced motion.
- **Performance:** One `Opacity`/`DecoratedBox` layer driven by scroll offset; no `BackdropFilter`, no shader.

### 2. Truncated wind-direction label — P0, Recommended improvement

- **Before:** Build 7 screenshot `after/forecast.png` shows `Wind dire…` in the three-column `_ConditionCard` row.
- **After:** Use a compact localized compass value (e.g. `E`, `NE`) or shorten the label key for narrow columns, and fall back to a two-column layout when `constraints.maxWidth < 340` as `_buildRangeMetrics` already does for the outer row. Preserve the full wind direction in `Semantics` and on the detail/technical row. This applies the [Joi (1191553532)](https://github.com/21ar/open-ui/blob/main/guides/references/1191553532/DESIGN.md) responsive-height check and [Good Air (1490070453)](https://github.com/21ar/open-ui/blob/main/guides/references/1490070453/DESIGN.md)'s long-localized-string check.
- **Accessibility:** No truncation of essential data at 200% text scale, Telugu or Hindi; localized labels remain readable.
- **Performance:** Zero animation cost; layout-only.

### 3. Contextual dropdown and menu animations — Already implemented + Recommended improvement (P2)

- **Already implemented:** `FarmMotion.menu(context)` sets 240 ms, `easeOutCubic` forward / `easeIn` reverse and `PopupMenuPosition.under` on all three `PopupMenuButton` sites (`liquid_farms_section.dart`, `dashboard_farm_card.dart`, `crop_detail_screen.dart`). `showFarmMateSearchableSheet` keeps a modal bottom sheet.
- **After:** Anchor popups explicitly to their trigger bounds and constrain width to the viewport so long farm/crop action labels never clip. Add pressed feedback to the overflow trigger via `PressScale` and restore focus to the opener on dismissal.
- **References:** [Circle (1487118317)](https://github.com/21ar/open-ui/blob/main/guides/references/1487118317/DESIGN.md), [Apple Books (1313653372)](https://github.com/21ar/open-ui/blob/main/guides/references/1313653372/DESIGN.md), [Bevel FAB (1442439473)](https://github.com/21ar/open-ui/blob/main/guides/references/1442439473/DESIGN.md).
- **Not suitable:** Background blur on menu open (Bevel) and morphing the card into the menu (Circle); they would add a full-screen `BackdropFilter` and conflict with the approved dashboard.
- **Performance:** Low; reuse existing `PopupMenuButton` route, no blur.

### 4. Weather and crop carousel interactions — Already implemented + Recommended improvement (P2)

- **Already implemented:** Both `LiquidWeatherCarousel` and `_CropCardList` use `PageView.builder` with dot indicators, 240/280 ms cubic selection transitions and `PressScale` on controls.
- **After:** Store committed selection separately from drag progress; make short drags cancel and fast flicks commit; expose previous/next controls or semantic page actions on the weather carousel so it is not swipe-only. Adopt subtle adjacent-card opacity/scale in the crop carousel from [District (1946922286)](https://github.com/21ar/open-ui/blob/main/guides/references/1946922286/DESIGN.md) and paging discipline from [Bevel (1641945550)](https://github.com/21ar/open-ui/blob/main/guides/references/1641945550/DESIGN.md) and [Revolut (1365871322)](https://github.com/21ar/open-ui/blob/main/guides/references/1365871322/DESIGN.md).
- **Not suitable:** Bevel's character morph/glow and Revolut's 3D card/ambient gradient.
- **Performance:** Low if limited to transform/opacity on visible cards; preserve `RepaintBoundary` and avoid rebuilding provider data during drag.

### 5. Floating navigation transitions — Already implemented + Optional enhancement (P3)

- **Already implemented:** `NotchedNavBar` (220 ms icon/text switch, 0.96 `PressScale`, animated dot, `TickerMode` on hidden tabs), curved `Path` and `canvas.drawShadow`, `Offstage` + `TickerMode` in `MainShellScreen`.
- **Optional:** Glide a spring indicator between destinations on tap, inspired by [Family (1975833472)](https://github.com/21ar/open-ui/blob/main/guides/references/1975833472/DESIGN.md), while keeping the approved raised Ask AI notch and 240 ms token.
- **Not suitable:** [Swiggy (1406216614)](https://github.com/21ar/open-ui/blob/main/guides/references/1406216614/DESIGN.md)'s thumbnail-dial navigation would replace the approved layout.
- **Performance:** Very low; one `AnimatedAlign`, no blur.

### 6. Farm card interactions — Already implemented + Recommended improvement (P2)

- **Already implemented:** `ListEntrance`, `PressScale`, `AnimatedSize` expand (240 ms), anchored overflow menu, concentric radii.
- **After:** Make the expanded farm detail reveal use a concentric `AnimatedSize` + opacity fade on secondary rows, following [Joi (1191553532)](https://github.com/21ar/open-ui/blob/main/guides/references/1191553532/DESIGN.md), without scaling text; keep primary and destructive actions in the same anchored menu with explicit labels.
- **Performance:** Low; `AnimatedSize` is already in use.

### 7. Task completion feedback — Recommended improvement (P1); gamification Not suitable

- **Before:** Completion is provider/state-driven and reflected in `FarmProgressCard`, `FarmProgressBand` and `ActivityTile`, with no transient confirmation when the underlying state changes.
- **After:** On a confirmed status change, briefly pulse the relevant progress band and percentage using the existing 32 ms stagger (capped at 160 ms) and a short, non-blocking, high-contrast status cue with semantic announcement. Follow the committed-state discipline of [Todo CLI (1234517672)](https://github.com/21ar/open-ui/blob/main/guides/references/1234517672/DESIGN.md).
- **Not suitable:** [Numo (1341175694)](https://github.com/21ar/open-ui/blob/main/guides/references/1341175694/DESIGN.md) confetti/XP/tooltips and [Strava (1732845544)](https://github.com/21ar/open-ui/blob/main/guides/references/1732845544/DESIGN.md) celebration sweep; neither fits a farm task list and both risk duplicate submissions and reduced-motion issues.
- **Accessibility:** Announce only committed changes via `Semantics`/accessibility announcement; no blocking overlay; reduced motion shows the final state immediately.
- **Performance:** Very low; transform/opacity only.

### 8. FarmMate Intelligence composer — Already implemented + Recommended improvement (P1)

- **Already implemented:** `Composer` uses `AnimatedSize` (160 ms `easeOutCubic`) with reduced-motion bypass; build 7 verified the input stays visible above the keyboard and dismisses normally.
- **After:** Make the composer's bottom padding explicitly follow `ViewInsets` and preserve focus, draft text and send/voice button order across keyboard open/close, orientation and large text, following [Monogram (1537470026)](https://github.com/21ar/open-ui/blob/main/guides/references/1537470026/DESIGN.md). Normalize the 160 ms size animation under `FarmMotion.standard` (240 ms).
- **Not suitable:** Monogram's decorative pill-to-dock morph and keyboard-icon rotation are unnecessary for the approved composer.
- **Performance:** Very low; no additional layers.

### 9. AI loading and response transitions — Already implemented + Recommended improvement (P2)

- **Already implemented:** `ai_loading_screen.dart` rotates messages every 2.6 s with `AnimatedSwitcher` (240 ms), reduced-motion handling, retry; `conversation.dart` fades/slides answers in 160 ms.
- **After:** Stagger answer text blocks by 32 ms (capped at 160 ms) with `easeOutCubic`, keep loading height stable when the response arrives, and reuse `FarmNumbers` for any numeric values. Follow [Lume (1300852530)](https://github.com/21ar/open-ui/blob/main/guides/references/1300852530/DESIGN.md)'s staggered reveal and [Monogram (1248673741)](https://github.com/21ar/open-ui/blob/main/guides/references/1248673741/DESIGN.md)'s block stagger.
- **Not suitable:** Monogram's full-screen pulse sweep and Lume's typing simulation could imply fabricated or unverified streamed data.
- **Performance:** Low; opacity/transform on a few blocks.

### 10. Voice listening interface — Already implemented + Optional enhancement (P3)

- **Already implemented:** `_Wave` is driven by live `Dictation.level` and `phase`, 1,800 ms loop, `TickerMode` and reduced-motion aware; `IntelligenceOrb` stops its halo when hidden; microphone requested only on activation.
- **Optional:** Add a 240 ms reverse scale/fade of the orb and controls on close, following [ChatGPT (1334528278)](https://github.com/21ar/open-ui/blob/main/guides/references/1334528278/DESIGN.md). Keep the waveform's live timing untouched.
- **Not suitable:** [Claude (1337818283)](https://github.com/21ar/open-ui/blob/main/guides/references/1337818283/DESIGN.md) voice-selection carousel/pulsing border and animated gradient blobs; FarmMate has no voice picker and gradients would add shader cost.
- **Performance:** Very low.

### 11. Loading, empty and error states — Already implemented + Recommended improvement (P2)

- **Already implemented:** Weather and detail skeletons, stale banner, per-card retry, notification/error retry and `ConnectionRequiredScreen`.
- **After:** Make retry actions consistently prominent and reachable; use a subtle one-shot shimmer on the active skeleton only, and crossfade into loaded content with the 32 ms list stagger. Follow [Lume (1300852530)](https://github.com/21ar/open-ui/blob/main/guides/references/1300852530/DESIGN.md).
- **Not suitable:** [District (1962185361)](https://github.com/21ar/open-ui/blob/main/guides/references/1962185361/DESIGN.md)'s continuous 3D flashlight pendulum and other decorative idle loops: they burn frames on an agricultural utility app and require static reduced-motion equivalents anyway.
- **Performance:** Low; no continuous idle animation.

### 12. Screen transitions and back navigation — Already implemented + Recommended improvement (P1)

- **Already implemented:** `FarmPageTransition` uses 240 ms `FadeTransition` + 18‰ vertical `SlideTransition`, `easeOutCubic` forward / `easeIn` reverse, reduced-motion bypass, and `MaterialApp.router` theme animation duration.
- **After:** Make push/pop directional (forward enters from bottom, pop exits downward with `easeIn`), interruptible mid-flight without replay, and verify `PopScope` flows (onboarding back, crop discard confirmation, profile root). Adopt only the spatial-consistency checks of [Bevel (1912445398)](https://github.com/21ar/open-ui/blob/main/guides/references/1912445398/DESIGN.md) and [Threads (1099903945)](https://github.com/21ar/open-ui/blob/main/guides/references/1099903945/DESIGN.md).
- **Not suitable:** Threads' end-scroll pull-to-back gesture can conflict with farm list scrolling; rely on standard Android/predictive back instead.
- **Performance:** Very low; reuses existing `FarmEntrance`.

---

## 6. Performance plan and measurement protocol

**Build 7 baseline (RMX3031):**

| Build | Intervals | Median | p95 | > 25 ms | Long-frame % |
|---|---:|---:|---:|---:|---:|
| 6 | 398 | 16.924 ms | 17.063 ms | 7 | 1.76% |
| 7 | 412 | 16.911 ms | 17.034 ms | 1 | 0.24% |

Source: Android `dumpsys SurfaceFlinger --latency` on the Flutter BLAST surface, six alternating 510 ms dashboard swipes (y=1760 ↔ 650), presentation timestamps only. This is not Android's official jank metric and does not measure touch-to-photon latency or CPU/GPU breakdown.

**Proposed protocol for the next build:** repeat the exact six-swipe test at comparable battery/temperature, plus targeted comparisons for weather detail scrolling, popup open/close and Intelligence composer focus. Capture `dumpsys gfxinfo` and, where available, DevTools timeline/Raster stats for the new layers. Do not claim improvement unless median, p95 and long-frame percentage are equal to or better than the baseline under comparable conditions.

**Hard constraints:** no new `BackdropFilter`, no full-screen pulse/shader effects, no continuous idle animations, no new web-specific dependencies, no additional blur on popup menus, and `RepaintBoundary` around carousels and list rows.

---

## 7. Accessibility checklist for implementation

- Reduced motion: every new animation honors `MediaQuery.disableAnimationsOf` and `TickerMode`; reduced motion shows the final state without travel or overshoot.
- Semantics: announce committed task status, active carousel page, selected navigation destination and expanded farm/crop state.
- Touch targets: ≥ 48 × 48 dp for interactive controls; `PressScale` cancels on drag so scroll gestures are never stolen.
- Contrast: especially the new weather-detail scrim, progress bands and secondary number digits.
- Long labels and locales: English, Telugu and Hindi at 200% text scale; no ellipsis on essential weather metrics (item 2) or menu items (item 3).
- Keyboard/focus: popup focus return, composer focus/draft preservation, and explicit next/previous alternatives to swipes.

---

## 8. Proposed modified files (pending approval)

| Priority | Files |
|---|---|
| P0 | `mobile/lib/features/weather/presentation/screens/weather_detail_screen.dart`; `mobile/lib/app/localization/strings/` (env keys for compact compass/labels); `mobile/test/weather_detail_regression_test.dart` |
| P1 | `mobile/lib/app/theme/farm_motion.dart`; `mobile/lib/features/ask_fm/conversation.dart`; `mobile/lib/features/ask_fm/ask_fm_screen.dart`; `mobile/lib/features/tasks/presentation/widgets/farm_progress_card.dart`; `mobile/lib/features/tasks/presentation/screens/farm_tasks_screen.dart`; `mobile/test/refinement_test.dart`; `mobile/test/farm_progress_card_test.dart` |
| P2 | `mobile/lib/features/dashboard/presentation/liquid/liquid_farms_section.dart`; `mobile/lib/features/dashboard/presentation/widgets/dashboard_farm_card.dart`; `mobile/lib/features/dashboard/presentation/liquid/liquid_weather_card.dart`; `mobile/lib/features/dashboard/presentation/liquid/liquid_crop_overview.dart`; `mobile/lib/features/crops/presentation/screens/crop_detail_screen.dart`; `mobile/lib/features/crops/presentation/screens/recommended_crops_screen.dart`; `mobile/lib/features/crops/presentation/screens/ai_loading_screen.dart`; `mobile/lib/features/notifications/presentation/screens/notification_centre_screen.dart`; `mobile/lib/features/dashboard/presentation/liquid/liquid_dashboard_screen.dart` |
| P3 | `mobile/lib/features/dashboard/presentation/liquid/notched_nav_bar.dart`; `mobile/lib/features/ask_fm/voice_screen.dart`; `mobile/lib/features/ask_fm/intelligence_orb.dart` |

Documentation to update after implementation: `docs/features/COMPLETE_FEATURES.md`, `docs/features/FEATURE_MATRIX.md`, `docs/operations/PERFORMANCE.md`, `docs/development/AI_AGENT_CONTEXT.md` and a new verification report under `docs/reports/`.

---

## 9. Recommended approval scope

**Phase 3 proposal:** implement **P0 + P1** first (weather header scrim, wind-direction label, composer focus/keyboard stability, committed task feedback, directional page transitions). These are small, usability-driven changes with low frame cost.

**Optional second batch:** **P2** carousel/anchoring/loading polish, then **P3** navigation indicator glide and voice close.

**Explicitly excluded:** open-ui confetti/XP gamification, 3D idle illustrations, full-screen morph sweeps, background blur on menus, gradient voice blobs, carousel-driven bottom navigation replacement, web dependencies, and any backend/database/launcher/logo/Render changes.

Implementation, rebuild and installation are **paused pending your approval**.
