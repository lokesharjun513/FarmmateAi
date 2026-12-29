# Security

Report suspected vulnerabilities privately to the repository owner. Include the affected revision, impact and sanitized reproduction steps. Do not attach raw logs, access tokens, OTPs, user records or database URLs.

- Keep environment files, Firebase service accounts, APNs and Android signing material outside Git. Restrict client API keys to approved platforms and APIs. Firebase client identifiers do not grant Admin access.
- Use independent JWT and admin secrets. Review trusted hosts, origins, email delivery, HTTPS, database TLS, least privilege, RLS and admin MFA before release.
- For suspected exposure, identify affected files and history privately, restrict access and coordinate revocation or rotation with the owner. Removing a file alone cannot revoke a credential.
- Never point development tests at a shared database. Require verified backups, target confirmation and explicit approval for persistent changes. Keep migration and disposable database guards enabled.

## Production security status (1.0.8+27)

- Admin Portal enabled with confirmed Super Admin TOTP, 10 unused recovery codes,
  15 RBAC permissions and fresh password+TOTP login verified after the 2026-12-29
  14:53 UTC restart. `ADMIN_MFA_REQUIRED=true` and the deployed commit remain
  owner-reported pending independent Render Dashboard confirmation.
- `refresh_tokens` and `alembic_version` privilege hardening (`f2a3b4c5d6e7`)
  applied; historical defect analysis is retained in
  [FARMATE_AI_REFRESH_TOKENS_PRIVILEGE_CONCERN.md](docs/reports/FARMATE_AI_REFRESH_TOKENS_PRIVILEGE_CONCERN.md).
- Secret scan evidence: [P8.2 secret scan](docs/reports/P8/P8.2_SECRET_SCAN_REPORT.md).
- Unresolved limitations: backup/restore readiness unverified under owner
  exception; external AI providers unapproved; debug-signed APK restricted to
  internal distribution. See [known issues](docs/roadmap/KNOWN_ISSUES.md) and
  the [final release verification](docs/reports/FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md).

See also [admin controls](docs/security/ADMIN_SECURITY.md) and
[admin setup](docs/development/ADMIN_SETUP_GUIDE.md).
