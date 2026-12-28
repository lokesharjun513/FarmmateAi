# FarmMate AI 1.0.6+25 — production release and device smoke test

**Date:** 2026-12-28
**Device:** RMX3031, Android 13 / API 33
**Status:** **LOCAL APK VERIFIED — SERVER-SIDE RELEASE NOT AUTHORIZED.** The invalid first build was preserved as evidence. A corrected v1.0.6+25 APK was built with the production environment, statically verified, installed with `adb install -r`, and smoke-tested on RMX3031 through authenticated dashboard, farms, crops, and tasks navigation. No GitHub push, Render deployment, production backend change, database change, uninstall, or data clear was performed.

No signing key was generated. The production environment safeguards were added to Dart configuration and Android release build validation.

## Initial build failure and correction

- The original artifact was built without `APP_ENV=production`; its AOT binary targeted `http://10.0.2.2:8000`, producing a startup timeout. It was **not installed as the corrected build** and is now preserved at `mobile/.local-testing/FarmMate-AI-1.0.6-25-INVALID-DEV-ENDPOINT.apk`.
- A Gradle release guard now requires `APP_ENV=production` unless the explicit non-production override is used. Dart release config also throws instead of falling back to localhost/emulator URLs. Production endpoint validation requires HTTPS and rejects local hosts.
- `scripts/deployment/build-production-apk.ps1` now cleans stale output by default, passes both production defines, requests ARM64-only packaging, checks the AOT endpoint and native libraries, then copies the validated artifact to the required local path.

## Verification summary

| Check | Result |
| --- | --- |
| Config safeguards | Release requires `APP_ENV=production`; production URL is pinned to HTTPS and local hosts are rejected; debug still supports local backend overrides |
| Build guard negative test | `flutter build apk --release --target-platform android-arm64 --no-pub` without `APP_ENV` failed with the expected Gradle validation message |
| Config tests | Passed |
| Dashboard tests | 82 passed |
| Startup/connectivity/onboarding tests | 100 passed |
| Full Flutter suite | 1,125 passed, 2 failed; only the documented pre-existing crop-overview golden failures (`crop overview empty state`, `crop overview populated`) |
| `flutter analyze` | No issues found |
| Dart formatting | Changed config/test files clean; repository-wide format check reports unrelated existing unformatted files, which were left untouched |
| APK package/version | `com.example.mobile`, `1.0.6`, version code `25` |
| ABI | ARM64 only |
| Signing | v2 signature verified; certificate SHA-256 matches existing direct-distribution certificate `63c479d56a4ce9b177da30c36ccc222ec41d934277312815031727629f74afae` |
| API | Production URL present in AOT; development endpoint literals absent; runtime app UID opened HTTPS connections to remote port 443 |
| Animation assets | Both startup WebP assets are bundled byte-identical to source |
| Install | `adb install -r` succeeded; installed APK SHA-256 matches local artifact |

## Step results

### 1. Android SDK tools

`C:\Users\ramso\AppData\Local\Android\Sdk\build-tools\37.0.0\apksigner.bat`
and `aapt2.exe` were used for artifact verification.

### 2. APK location and signature certificate

The failed first artifact was preserved as:

```text
mobile/.local-testing/FarmMate-AI-1.0.6-25-INVALID-DEV-ENDPOINT.apk
SHA-256: B11D6711C62D6685A95C55964FA66088231121D51A00EEAC4E977361CEBFEDA9
```

The corrected APK is `mobile/.local-testing/FarmMate-AI-1.0.6-25-PRODUCTION.apk`:

```text
True
Verifies
Verified using v1 scheme (JAR signing): false
Verified using v2 scheme (APK Signature Scheme v2): true
Verified using v3 scheme (APK Signature Scheme v3): false
Verified using v3.1 scheme (APK Signature Scheme v3.1): false
Verified using v3.2 scheme (APK Signature Scheme v3.2): false
Verified using v4 scheme (APK Signature Scheme v4): false
Verified for SourceStamp: false
Number of signers: 1
V2 Signer: certificate DN: C=US, O=Android, CN=Android Debug
V2 Signer: certificate SHA-256 digest: 63c479d56a4ce9b177da30c36ccc222ec41d934277312815031727629f74afae
```

The certificate SHA-256 matches the expected production direct-distribution digest. No signing key was generated.

### 3. APK checksum

```text
Algorithm : SHA256
Hash      : 81F49F897C2275D83F7D8AAC171BCB211D698790C1B58604E323717E9FBDCACB
Size      : 25,896,560 bytes
```

The identical hash was computed from `mobile\build\app\outputs\flutter-apk\app-release.apk`.

### 4. ADB connectivity

```text
Android Debug Bridge version 1.0.41
Version 37.0.1-15733141
Installed as C:\Users\ramso\AppData\Local\Android\Sdk\platform-tools\adb.exe
Running on Windows 10.0.26300
List of devices attached
adb-99E64HFEFUCUOBFU-4bo0gd._adb-tls-connect._tcp device product:RMX3031 model:RMX3031 device:RMX3031L1 transport_id:8
```

### 5. Pre-install application state and APK metadata

Before installation, `com.example.mobile` was absent (`pm list packages` and `pm path` returned no output). Android reports the device model as `RMX3031`.

APK badging:

```text
package: name='com.example.mobile' versionCode='25' versionName='1.0.6' platformBuildVersionName='17'
targetSdkVersion:'36'
```

### 6. Installation

```text
Performing Streamed Install
Success
```

The first install was fresh with UID `10310`. The corrected artifact was later installed with `adb install -r`; no uninstall or data clear was performed. The device owner manually signed in after the fresh installation, which had no saved session.

### 7. Post-install verification

```text
versionCode=25 minSdk=24 targetSdk=36
versionName=1.0.6
```

```text
Starting: Intent { cmp=com.example.mobile/.MainActivity }
Status: ok
LaunchState: COLD
Activity: com.example.mobile/.MainActivity
TotalTime: 879
WaitTime: 888
Complete
```

Installed package checks:

```text
userId=10310
primaryCpuAbi=arm64-v8a
secondaryCpuAbi=null
versionCode=25 minSdk=24 targetSdk=36
versionName=1.0.6
base.apk SHA-256: 81f49f897c2275d83f7d8aac171bcb211d698790c1b58604e323717e9fbdcacb
```

The installed `base.apk` hash matches the local APK exactly.

| Item | Verified result |
| --- | --- |
| APK path | `mobile/.local-testing/FarmMate-AI-1.0.6-25-PRODUCTION.apk` |
| Size | 25,896,560 bytes |
| SHA-256 | `81F49F897C2275D83F7D8AAC171BCB211D698790C1B58604E323717E9FBDCACB` |
| Package / version | `com.example.mobile`, `1.0.6`, version code `25`, minSdk `24`, targetSdk `36` |
| ABI | `arm64-v8a` only |
| Signing | v2 verified; certificate SHA-256 matches expected direct-distribution certificate |
| Cleartext | `usesCleartextTraffic=false` |
| API endpoint | Production HTTPS URL present in AOT; known development URL literals absent |
| Installation | `adb install -r` succeeded; UID `10310`; installed base APK matches corrected local checksum |

The invalid build remains separately preserved at
`mobile/.local-testing/FarmMate-AI-1.0.6-25-INVALID-DEV-ENDPOINT.apk`
(SHA-256 `B11D6711C62D6685A95C55964FA66088231121D51A00EEAC4E977361CEBFEDA9`);
it was not reinstalled after the corrected artifact was built.

## Smoke test result

| Check | Observed result |
| --- | --- |
| Cold launch | Passed; activity launched directly in 879 ms |
| Startup screen | Rendered with “FarmMate AI”, “A Farmer Is Never Alone.”, loading indicator and changing status text |
| Loading states observed | “Loading FarmMate”, “Still connecting. We're here with you.”, “Preparing your farm assistant...”, “Getting everything ready for you...”, “Thank you for your patience...” |
| Corrected startup | Reached production sign-in screen after API-backed startup |
| Authentication | Device owner manually signed in; dashboard displayed the existing farmer and farm data |
| Dashboard | Greeting, farm card, weather card, quick actions and bottom navigation rendered |
| Navigation | Farms, Crops and Tasks tabs opened and displayed production data |
| Weather | Live weather details and refresh control rendered; the refresh gesture was exercised |
| App crash | None observed during the captured smoke test |
| Production data | Read-only navigation and weather requests only; no farmer/farm/crop/task write was performed |

### Network and backend cross-check

```text
https://farmate-ai-api.onrender.com/health -> HTTP 200 | {"status":"healthy","application":"FarmMate AI","version":"1.0.0"}
https://farmate-ai-api.onrender.com/health/ready -> HTTP 200 | {"status":"ready","database":"connected"}
```

```text
ping 8.8.8.8: 1 transmitted, 1 received, 0% loss, time 47.1 ms
ping farmate-ai-api.onrender.com: 1 transmitted, 1 received, 0% loss, time 33.4 ms
```

Corrected app socket observation (UID `10310`, the app):

```text
App UID 10310 opened an established TCP connection to a remote address on port 443, consistent with HTTPS to the production service. No connection to the old 10.0.2.2:8000 endpoint was observed after the corrected install.
```

AOT binary URL scan:

```text
https://farmate-ai-api.onrender.com -> present
http://10.0.2.2:8000 -> 0 occurrences
http://127.0.0.1:8000 -> 0 occurrences
http://localhost:8000 -> 0 occurrences
http://192.168. -> 0 occurrences
http://172. -> 0 occurrences
```

Both `farmmate_journey_story.webp` and `farmmate_sunrise_waiting.webp` are present in the APK and byte-identical to their source assets.

## Evidence

Screenshots and UI hierarchy dumps: `docs/screenshots/Production_1.0.6_25/`.

- `01_after_launch.png`, `ui_after_launch.xml` — initial waiting state (“Still connecting. We're here with you.”)
- `02_after_wait.png`, `ui_after_wait.xml` — timeout state and Try Again control
- `03_after_retry.png`, `ui_after_retry.xml` — loading state after retry
- `04_after_retry_wait.png`, `ui_after_retry_wait.xml` — continued waiting state
- `05_extended_wait.png` — extended-wait status
- `10_corrected_after_launch.png`, `11_corrected_after_wait.png`, `12_corrected_status.png` — corrected startup transition through sign-in
- `20_dashboard.png` — authenticated dashboard
- `30_farms.png`, `31_crops.png`, `32_tasks.png` — production navigation smoke checks
- `33_home_after_navigation.png` — returned to Home after tab checks

## Disposition

- **Corrected local APK:** technically verified and smoke-tested on RMX3031. The old invalid build remains separately preserved; do not distribute it.
- **Device state:** corrected `1.0.6+25` remains installed on RMX3031; no data was cleared and no uninstall was performed.
- **Server-side release:** not authorized or performed. No GitHub push, Render deployment, production database change, or migration was made.
- **Commit:** not yet created; local commit is the next requested release step after documentation and artifact checks.
