# FarmMate documentation

## Authoritative starting points

- **Latest release verification:** [FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md](reports/FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md)
- **Repository cleanup:** [PROJECT_CLEANUP_REPORT.md](PROJECT_CLEANUP_REPORT.md)
- **Known issues and unresolved limitations:** [KNOWN_ISSUES.md](roadmap/KNOWN_ISSUES.md)
- **Security:** [SECURITY.md](../SECURITY.md) · [admin controls](security/ADMIN_SECURITY.md)
- **Changelog:** [CHANGELOG.md](../CHANGELOG.md)

| Goal | Start here |
|---|---|
| Set up a workstation | [Backend](../backend/README.md) · [Mobile](../mobile/README.md) · [Scripts](../scripts/README.md) · [Development guide](development/DEVELOPMENT_GUIDE.md) |
| Understand the system | [Overview](architecture/PROJECT_OVERVIEW.md) · [Architecture](architecture/ARCHITECTURE.md) · [Feature inventory](features/COMPLETE_FEATURES.md) · [Tech stack](architecture/TECH_STACK.md) |
| Change a contract | [API reference](api/API_DOCUMENTATION.md) · [Authentication](api/AUTHENTICATION_API_CONTRACT.md) · [Schema reference](database/DATABASE.md) |
| Work on the client | [Frontend](architecture/FRONTEND.md) · [Design guidelines](ui-ux/design_guidelines.md) · [User flows](features/USER_FLOWS.md) |
| Admin Portal | [Architecture](architecture/ADMIN_ARCHITECTURE.md) · [Setup](development/ADMIN_SETUP_GUIDE.md) · [Security](security/ADMIN_SECURITY.md) · [Render deployment](deployment/ADMIN_RENDER_DEPLOYMENT.md) |
| Prepare operations | [Deployment](deployment/README.md) · [Pincode runbook](deployment/PRODUCTION_PINCODE_DEPLOYMENT_RUNBOOK.md) · [AI Gateway deployment](AI_GATEWAY_RENDER_DEPLOYMENT.md) |
| Verify a change | [Testing](testing/README.md) · [Contribution guide](../CONTRIBUTING.md) · [Agent instructions](AGENTS.md) |

Feature, API and schema references are snapshots. Resolve differences against
current routers, generated OpenAPI, models, migrations and provider
registrations.

## Retained historical evidence

A small curated set of unique security, migration, backup and device evidence
remains under `reports/`; see the authoritative release verification report for
current decisions and unresolved gates.
