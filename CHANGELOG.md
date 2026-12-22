# Change log

## Unreleased - 1.0.1 (versionCode 2, pilot)

- Crop journey/Tasks separation: Crops shows the read-only crop journey and Tasks owns activity execution, with exact farm/crop navigation and live synchronization.
- Database credential rotation and TLS (`sslmode=require`); client-to-pooler TLS verified.
- Release candidate repository cleanup, PII redaction, signing preparation and Phase 8 readiness documentation.
- Verified: backend 2,514 tests, Flutter 991 tests, analyzer clean.
- Limitations: debug signing (pilot only), free-tier Render sleeps so scheduled notifications are not reliable, Firebase/Maps credentials not configured.

## Unreleased — Phase 6

- Organized reports by phase, consolidated pincode documentation and added setup, testing and release navigation.
- Relocated development, build, identity and diagnostic entry points. Removed fixed-recipient email probes from automatic discovery.
- Separated pytest from backend runtime requirements, documented the LGD downloader dependency and retired unused scheduler, logging and Redis packages.
- Corrected the Render service list and backend working directory for future validation.

The [earlier changelog](docs/reports/legacy/CHANGELOG.md) is historical. Backend package and mobile build versions are independent; this entry does not designate a release.
