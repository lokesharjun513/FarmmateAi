# Security, privacy and connectivity

## Changes and evidence boundaries

- Access and reset JWT decoding now requires expiration. Access authorization also checks token type and subject; identity and recovery regressions cover expiry and revocation. Keep bcrypt compatibility. Verify OTP attempt limits, challenge consumption, enumeration-safe recovery responses, throttling and session invalidation in the identity suites.
- Production and test configuration now distinguishes actual loopback IPs from lookalike hostnames. Reject URL target overrides in settings and migration paths. Administrative fixtures validate the dedicated local maintenance target before creating databases or resetting scheduler schemas. Do not use an existing developer cluster for QA.
- Retain parameterized SQLAlchemy queries, hidden SQL parameters, GPS and credential filtering, admin CSRF, session and MFA checks. Review raw operator statements separately. No independent penetration test or assurance of complete injection resistance is claimed.
- Flutter diagnostics now omit raw location values, typed addresses, plugin payloads and exception text from the reviewed GPS, startup and push paths. Secure debug output checks build mode. Test storage mocks do not prove device keystore persistence.
- Tracked working-file scan found no private key, service-account or selected provider-token markers. Client Firebase options are tracked. Check their project association and application restrictions with the owner. No history or binary secret certification. The P6 recovery root ACL was inspected read-only: owner-only inheritable full access. Do not publish backup contents; inherited protection is not proof of encryption or every child's effective permissions.
- Python `uv audit --locked` originally found 76 development advisories across Black, filelock and virtualenv. Targeted lock refresh updated these and resolver dependencies packaging and python-discovery. Recheck: no known findings across 94 packages. Production sync and startup now explicitly omit dev dependencies. OSV-Scanner reported no findings for 131 packages in `mobile/pubspec.lock`. OSV batch lookup found no matches for 110 extracted Maven coordinate/version pairs in the Gradle release runtime dependency report. This is a dependency snapshot, not source, native binary or supply-chain certification.

## Online-first controls

The existing connectivity controller, gate and localized connection screens remain the entry point. The app preserves the mounted route and forms while blocking interaction. The gate now excludes keyboard focus as well as pointer and semantic access when unavailable; the public health check bounds total wait and requires the expected healthy response rather than any HTML success page. A captive portal is a service reachability problem, not proof that the device radio is off.

Reconnect refreshes eligible task work, badges, weather and previously loaded repositories. Task retries honor server delays. Ask AI is not a mutation-queue job. Provider retries are limited to explicit rate-limit rejection and pre-submission connection/pool failures. Ambiguous timeouts, lost responses, 5xx errors and empty completed generations require explicit resubmission. Server Retry-After must fit the remaining deadline.

## Firebase and delivery

Android `google-services.json` and the iOS Runner service plist were absent. No Firebase Admin path was configured in the inspected dotenv files or process environment. The client initializes with Dart options; absence of a native file alone does not prove initialization failed. Confirm project, package, SHA certificates, Cloud Messaging API, Android permission/channel setup and APNs entitlements with the owner. Supply private Admin credentials only through a restricted mount. The local suite uses fake messaging; verify quiet hours, exact reminder times, reconciliation, stale leases, partial delivery, badge and tap handling separately from real delivery. No live token or device push was requested.

**Still open:** scoped security assessment, owner MFA policy, managed monitoring, CI and Gradle locking, production secrets, real-provider approvals and [physical acceptance](DEVICE_ACCEPTANCE.md).

## Decisions required before sign-off

| Gate and owner | Required decision and evidence |
|---|---|
| Security owner — SEC-09 / LIVE-07 | Approve assessment scope, staging target, window, data-handling rules and assessor. Record remediation and retest for critical/high issues. |
| Identity owner — CFG-03/12, POL-01/02/06 | Decide whether to enable administration, require MFA, define recovery custody, set access lifetime and keep manual jobs closed. Verify separate high-entropy signing/session secrets in managed storage. |
| Mobile release owner — CFG-07–09, POL-03–05 | Approve final package and listing, version, signing custody, upgrade path, shrinking and obfuscation. Validate Firebase project/package/certificate association and restrictions on any map credentials. Debug signing is not an upload key. |
| Engineering and QA — quality gate | Approve a reviewed formatting/lint baseline or cleanup, fail new violations in CI, review the three pytest warnings, lock resolved Gradle versions after reviewing diffs, and add frozen dependency scans and clean-checkout regression/build jobs. Keep private device files and provider credentials out of CI. No waiver is implied by passing tests. |
| QA and product — acceptance | Agree frame, startup, memory and service latency budgets, rerun affected journeys including accessibility and interruption, and sign off remaining device and live-integration evidence. |
| Operations — CFG-01/02/10/11, DB-01–04 | Confirm TLS target, capacity and origin/host allowlists. Fund always-on dispatch if required. Assign monitoring/on-call ownership, alert thresholds, retention, RPO/RTO and backup provenance. Obtain separate restore, migration and deployment approvals. |

The earlier development dependency advisories and analyzer findings were cleared in the controlled runs. Archived deployment, environment and changelog notes now distinguish historical instructions from current configuration. Recheck provider settings on the approved revision. DB-05 (developer default configuration) is a separate owner action. The Phase 7 test cluster on 55433 was stopped; this grants no permission to stop unrelated services.
