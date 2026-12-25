# FarmMate AI 1.0.3+4 — production installation and verification

**24 December 2026 · RMX3031 · Android 13 · Direct distribution**

**Installed in place. Verification is partial.** The signed-in session and visible data survived. Hindi selection produced a predominantly Telugu answer on one prompt, including after regeneration. A fresh Hindi-selected prompt succeeded. Hindi dictation also produced a substantial recognition error. No fix, rollback or additional deployment was performed.

## Deployment and API

- [Production commit `ccd2ca95d752d1ece236d891f0072fe863560595`](https://github.com/lokesharjun513/FarmmateAi/commit/ccd2ca95d752d1ece236d891f0072fe863560595) pushed to `origin/main`. The owner confirmed Render **Live**, startup complete and PostgreSQL connected for this commit. Dashboard logs and commit identity were not independently inspected. No schema changes were required.
- [Health](https://farmate-ai-api.onrender.com/health): `healthy`; [readiness](https://farmate-ai-api.onrender.com/health/ready): `ready`, database `connected`. Rechecked after deployment. The service reports `1.0.0` as API metadata, not the APK version or a commit identifier.
- Unauthenticated `GET /api/v1/auth/me` and `POST /api/v1/ask-fm` returned 401. Empty JSON to `POST /api/v1/auth/login` and `/api/v1/auth/refresh` returned 422. These confirm access controls and request validation only.
- Phone session only, as selected by the owner. Authenticated screens and chat worked before and after installation. No separate production login, refresh issuance, rotation, revocation or logout test. Silent renewal was not independently observed; session survival alone does not prove rotation. No credentials were extracted.
- **Backward compatibility:** installed 1.0.2+3 displayed profile, dashboard, farms, crops and tasks, and answered an explicit Telugu request with Telugu while English was selected. Old and new clients both supply a conversation language. Omitted-language compatibility was tested locally, not against production.
- Live production answers were obtained without mocks. The client does not expose the provider/model; attribution to Gemini is unconfirmed. The only intentional server writes were normal authorized chat interactions. No manual edits to farm records, user profile, tasks, crops, database schema or environment variables.

## APK and upgrade evidence

| Check | Result |
| --- | --- |
| Candidate | `D:\Projects\Farmate_AI\mobile\build\app\outputs\flutter-apk\app-release.apk` |
| Size | 25,533,492 bytes (24.4 MiB) |
| File and installed `base.apk` SHA-256 | `32e9b50fb61538c39c85d4ef29cec3ae1e44ca0245377a31a18ca56cf55316da` |
| Old and candidate signing certificate SHA-256 | `63c479d56a4ce9b177da30c36ccc222ec41d934277312815031727629f74afae` |
| Identity | Original Android Debug signer, APK signature v2, **direct distribution only**, not Play Store-ready |
| Package | `com.example.mobile` 1.0.2+3 → **1.0.3+4**; installed version verified via Android package manager |
| Architecture | RMX3031 `arm64-v8a`. Flutter engine and app ARM64 only. Old APK had three engine/app pairs; new APK retains all 51 app assets and three font families. |
| Runtime | Production HTTPS URL present in compiled app; localhost and emulator API URLs absent. Cleartext disabled, `debuggable` absent (defaults false), `RECORD_AUDIO` present, no camera permission. |
| Connectivity | No ADB reverse entries before or after. No local API listeners on 8000/8011. Only the production package was exercised. |
| Installation | `adb install -r` returned `Success`. Same Android UID and original first-install timestamp. No uninstall, data clear or login reset. |
| Preservation | Matching pre/post profile fields, farm row, active crop and task summary using local salted comparisons. Same signed-in dashboard after force-stop/relaunch and network recovery. Not a full database comparison. |

## Smoke checks

Screenshots below are device captures with opaque masks over account, farm, location and other identifying details. [All 22 captures](../screenshots/Production_1.0.3_4/). No raw audio or authentication material is included.

| Area | Observed result |
| --- | --- |
| Connectivity | Owner confirmed recovery with session intact after temporary network interruption. Wireless ADB disconnected and reconnected. Signed-in dashboard independently observed afterward. |
| Dashboard | [Home](../screenshots/Production_1.0.3_4/01_dashboard.png), weather cards 1→2→1, bottom scroll, crop overview, task summary, notification screen and profile opened. No editing or notification actions. |
| Navigation | Home, [Farms](../screenshots/Production_1.0.3_4/04_farms.png), Ask AI, [Crops](../screenshots/Production_1.0.3_4/03_crops.png) and [Tasks](../screenshots/Production_1.0.3_4/02_tasks.png) opened. Raised button, notch, rounded ends and bottom clearance visible. No obvious overflow on the tested 1080×2400 viewport. No frame-time measurements or other screen sizes. |
| Farm selection | Selector opened; reselected the only available farm. Switching between distinct farms not tested in production. |
| Welcome and suggestions | [Logo, orb, four cards](../screenshots/Production_1.0.3_4/05_welcome.png). Crop health filled an editable draft without sending. No attachment or camera controls observed. |
| Composer | [Keyboard and multiline composer](../screenshots/Production_1.0.3_4/06_keyboard.png) stayed accessible. No obvious clipping of the composer or excessive spacer below it. Lower suggestions were partly obscured with the keyboard open. |
| English | [English answer](../screenshots/Production_1.0.3_4/07_english.png) displayed Markdown heading and bullets with a farm-context follow-up. |
| Telugu | [English draft, Telugu selected](../screenshots/Production_1.0.3_4/14_telugu.png) returned Telugu. Older APK also honored an explicit Telugu override. |
| Hindi — inconsistent | [Hindi selected, mostly Telugu answer](../screenshots/Production_1.0.3_4/22_hindi.png) for `In one short sentence when should I water a mango tree`, after Telugu history. [Regenerate](../screenshots/Production_1.0.3_4/23_regen.png) showed thinking and [repeated the mismatch](../screenshots/Production_1.0.3_4/24_hindi_retry.png). An [explicit Hindi compost question](../screenshots/Production_1.0.3_4/26_hindi.png) and a [fresh English mulch question with Hindi selected](../screenshots/Production_1.0.3_4/27_hi_tts.png) received Hindi. Cause not established. Explicit requests are a useful workaround. |
| Profile and default fallbacks | Local provider-payload tests covered omitted selection and unsupported profile → English. Not independently exercised on production: mobile always sends a selection. No profile changes made. |
| Response actions | [Copy confirmation](../screenshots/Production_1.0.3_4/08_copy.png) appeared. Android share chooser opened and was dismissed without sending externally. Regeneration ran; identical output is possible. |
| Microphone | Android permission prompt observed. One-time access granted; later Android reported permission expired and no active microphone. Denial flow not tested. |
| English speech | Recognized the mango question into an unsent draft. [Edited text](../screenshots/Production_1.0.3_4/13_edit.png) was manually submitted with Telugu selected. |
| Telugu speech | Live Telugu characters observed. Owner confirmed manual submission. [Listening](../screenshots/Production_1.0.3_4/16_listen.png) and [waveform](../screenshots/Production_1.0.3_4/20_live.png) show changing orb, levels and timer. Exact final wording not independently captured. |
| Hindi speech | Known minor inaccuracies can be more significant: [live partial](../screenshots/Production_1.0.3_4/31_hindi_live.png) and [review](../screenshots/Production_1.0.3_4/32_review.png) showed “बट लिया” instead of the intended mango question. Retry was manually sent by the owner; exact recognition accuracy not established. Review before sending. |
| Stop, Done, Cancel | Stop moved to review; Done returned to editable composer without submitting. Cancelling a subsequent recording retained the draft. No automatic send observed; owner confirmed manual Telugu and Hindi submissions. |
| Read Aloud | [Playback](../screenshots/Production_1.0.3_4/09_playback.png), Pause, Resume and Stop exercised. Owner confirmed English, Telugu and the later correct Hindi answer sounded right. No independent verification of TTS engine teardown. |
| Appearance | [Light](../screenshots/Production_1.0.3_4/05_welcome.png), [Dark](../screenshots/Production_1.0.3_4/35_dark.png) and [System](../screenshots/Production_1.0.3_4/36_system.png) selected. System matched Android night mode. Original Light preference restored. Orb motion visible across captures; smoothness not benchmarked. |

## Regression evidence and repository

Previous approved run: Flutter analysis clean; 1,057 Flutter tests and 2,396 backend tests passed. Of 116 PostgreSQL skips, 46 identity/refresh cases passed separately on disposable local PostgreSQL. **70 skip entries remain** (69 cases and one scheduler module). Original warnings: FastAPI/Starlette test-client deprecation and a JWT negative test with a short SHA-512 key. No full rerun or destructive production tests.

`main` aligned with `origin/main`; no tracked edits or staged files. Local release evidence: this file and `docs/screenshots/Production_1.0.3_4/`. Existing untracked items preserved: `docs/reports/P9/`, `docs/reports/p5/P5_COMPLETE_PRODUCTION_READINESS_REPORT.md`, `docs/screenshots/FarmMate_Intelligence/`, `docs/screenshots/P9.12/`, `docs/screenshots/P9.14/`. No additional commit or push.
