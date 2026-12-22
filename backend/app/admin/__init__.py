"""Isolated administration portal package.

The portal is mounted from :func:`app.admin.setup.mount_admin` only when
``ADMIN_ENABLED`` is true. It has its own administrator identities,
database-backed sessions, RBAC and audit log; it never reuses farmer
JWTs.
"""

__all__: tuple[str, ...] = ()
