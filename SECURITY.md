# Security

Report suspected vulnerabilities privately to the repository owner. Include the affected revision, impact and sanitized reproduction steps. Do not attach raw logs, access tokens, OTPs, user records or database URLs.

- Keep environment files, Firebase service accounts, APNs and Android signing material outside Git. Restrict client API keys to approved platforms and APIs. Firebase client identifiers do not grant Admin access.
- Use independent JWT and admin secrets. Review trusted hosts, origins, email delivery, HTTPS, database TLS, least privilege, RLS and admin MFA before release.
- For suspected exposure, identify affected files and history privately, restrict access and coordinate revocation or rotation with the owner. Removing a file alone cannot revoke a credential.
- Never point development tests at a shared database. Require verified backups, target confirmation and explicit approval for persistent changes. Keep migration and disposable database guards enabled.

See [admin controls](docs/security/ADMIN_SECURITY.md) and [pending owner decisions](docs/reports/p5/P5_OWNER_APPROVAL_REQUEST.md).
