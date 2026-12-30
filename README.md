# FarmMate AI

FarmMate combines a Flutter farm management client with a FastAPI service. Farmers manage farms and crop seasons, follow scheduled activities, check weather and ask for AI guidance. The client is online-first; reconnect handling and protected local state support interrupted sessions.

**Status:** Frozen internal release `1.0.8+27`. Latest [final release verification](docs/reports/FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md) and [known issues](docs/roadmap/KNOWN_ISSUES.md); full production sign-off remains gated on independent Render configuration and backup readiness checks.

## Start locally

Use Python 3.14 with uv, a dedicated local PostgreSQL database and Flutter with Dart 3.12.2 or compatible 3.x. Follow the [backend setup](backend/README.md) before starting the client. Use separate PowerShell terminals at the repository root:

```powershell
.\scripts\development\start-backend-test.ps1
.\scripts\development\start-flutter-web.ps1
```

Check `http://127.0.0.1:8000/health` and open the web client on port 3000. See [mobile setup](mobile/README.md) for platform configuration.

## Repository map

| Path | Responsibility |
|---|---|
| [backend/app](backend/app/) | FastAPI entry point, API v1, admin portal, shared infrastructure and domain modules |
| [backend/alembic](backend/alembic/) | Versioned PostgreSQL schema and safety checks |
| [mobile/lib](mobile/lib/) | App shell, routing, Provider state, feature screens, repositories and services |
| [scripts](scripts/README.md) | Development launchers, testing and build commands |
| [docs](docs/README.md) | Architecture, features, runbooks and dated evidence |

[Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changes](CHANGELOG.md) · [Verification](docs/testing/README.md)
