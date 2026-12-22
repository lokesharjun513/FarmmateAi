"""administration portal schema

Revision ID: d1a2b3c4d5e6
Revises: b2c3d4e5f6a7
Create Date: 2026-12-19 00:00:00.000000

Adds:

1. Explicit administrative-suspension columns to ``users``
   (``is_suspended``, ``suspended_at``, ``suspension_reason``) plus
   ``auth_revoked_at`` for JWT revocation independent of
   ``password_changed_at``.

2. Separate administrator identity, RBAC, session, audit and
   login-attempt tables. Administrators are never farmer accounts.

3. PostgreSQL hardening for all new tables: RLS enabled, deny-all
   policies for Supabase ``anon``/``authenticated`` roles, and table /
   sequence privileges revoked. The FastAPI backend connects as the
   table owner and keeps access.

Downgrade is destructive for administrator accounts, sessions and audit
history; existing farmer data is preserved except for the added
columns.
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

# revision identifiers, used by Alembic.
revision: str = "d1a2b3c4d5e6"
down_revision: Union[str, Sequence[str], None] = "b2c3d4e5f6a7"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

ADMIN_TABLES = [
    "admin_users",
    "admin_roles",
    "admin_permissions",
    "admin_user_roles",
    "admin_role_permissions",
    "admin_sessions",
    "admin_audit_logs",
    "admin_login_attempts",
]

_UUID = postgresql.UUID(as_uuid=True)


# ============================================================
# PostgreSQL privilege / RLS helpers (same pattern as the
# existing forward-security migrations)
# ============================================================


def _revoke_privileges_sql(table: str) -> str:
    return f"""
        REVOKE ALL ON TABLE {table} FROM PUBLIC;
        DO $$
        BEGIN
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                REVOKE ALL ON TABLE {table} FROM anon;
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                REVOKE ALL ON TABLE {table} FROM authenticated;
            END IF;
        END $$;
    """


def _deny_rls_policies_sql(table: str) -> str:
    return f"""
        ALTER TABLE {table} ENABLE ROW LEVEL SECURITY;
        DO $$
        BEGIN
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                DROP POLICY IF EXISTS "Deny all access on {table} from anon" ON {table};
                CREATE POLICY "Deny all access on {table} from anon"
                    ON {table}
                    FOR ALL TO anon
                    USING (false)
                    WITH CHECK (false);
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                DROP POLICY IF EXISTS "Deny all access on {table} from authenticated" ON {table};
                CREATE POLICY "Deny all access on {table} from authenticated"
                    ON {table}
                    FOR ALL TO authenticated
                    USING (false)
                    WITH CHECK (false);
            END IF;
        END $$;
    """


def _protect_admin_tables() -> None:
    conn = op.get_bind()
    if conn.dialect.name != "postgresql":
        return
    for table in ADMIN_TABLES:
        op.execute(_revoke_privileges_sql(table))
        op.execute(_deny_rls_policies_sql(table))


# ============================================================
# UPGRADE
# ============================================================


def upgrade() -> None:
    # --------------------------------------------------------
    # 1. Farmer account lifecycle columns
    # --------------------------------------------------------
    op.add_column(
        "users",
        sa.Column(
            "is_suspended",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
            comment="Administrative suspension, separate from is_active.",
        ),
    )
    op.add_column(
        "users",
        sa.Column("suspended_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.add_column(
        "users",
        sa.Column("suspension_reason", sa.String(length=255), nullable=True),
    )
    op.add_column(
        "users",
        sa.Column(
            "auth_revoked_at",
            sa.DateTime(timezone=True),
            nullable=True,
            comment="Tokens issued before this UTC instant are rejected.",
        ),
    )
    op.create_index("ix_users_is_suspended", "users", ["is_suspended"])

    # --------------------------------------------------------
    # 2. Administrator identity / RBAC
    # --------------------------------------------------------
    op.create_table(
        "admin_users",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column("full_name", sa.String(length=100), nullable=False),
        sa.Column("email", sa.String(length=255), nullable=False),
        sa.Column("password_hash", sa.String(length=255), nullable=False),
        sa.Column(
            "is_active",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column("last_login_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "password_changed_at", sa.DateTime(timezone=True), nullable=True
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
    )
    op.create_index(
        "ix_admin_users_email", "admin_users", ["email"], unique=True
    )
    op.create_index("ix_admin_users_is_active", "admin_users", ["is_active"])

    op.create_table(
        "admin_roles",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column("name", sa.String(length=64), nullable=False),
        sa.Column("description", sa.String(length=255), nullable=True),
        sa.Column(
            "is_system",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.UniqueConstraint("name", name="uq_admin_roles_name"),
    )

    op.create_table(
        "admin_permissions",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column("code", sa.String(length=64), nullable=False),
        sa.Column("description", sa.String(length=255), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
    )
    op.create_index(
        "ix_admin_permissions_code",
        "admin_permissions",
        ["code"],
        unique=True,
    )

    op.create_table(
        "admin_user_roles",
        sa.Column(
            "admin_user_id",
            _UUID,
            sa.ForeignKey("admin_users.id", ondelete="CASCADE"),
            primary_key=True,
            nullable=False,
        ),
        sa.Column(
            "role_id",
            _UUID,
            sa.ForeignKey("admin_roles.id", ondelete="CASCADE"),
            primary_key=True,
            nullable=False,
        ),
    )

    op.create_table(
        "admin_role_permissions",
        sa.Column(
            "role_id",
            _UUID,
            sa.ForeignKey("admin_roles.id", ondelete="CASCADE"),
            primary_key=True,
            nullable=False,
        ),
        sa.Column(
            "permission_id",
            _UUID,
            sa.ForeignKey("admin_permissions.id", ondelete="CASCADE"),
            primary_key=True,
            nullable=False,
        ),
    )

    # --------------------------------------------------------
    # 3. Sessions
    # --------------------------------------------------------
    op.create_table(
        "admin_sessions",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column(
            "admin_user_id",
            _UUID,
            sa.ForeignKey("admin_users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("token_hash", sa.String(length=64), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column(
            "last_seen_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column(
            "expires_at", sa.DateTime(timezone=True), nullable=False
        ),
        sa.Column("revoked_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "reauthenticated_at", sa.DateTime(timezone=True), nullable=True
        ),
        sa.Column("ip_hash", sa.String(length=64), nullable=True),
        sa.Column("user_agent", sa.String(length=255), nullable=True),
    )
    op.create_index(
        "ix_admin_sessions_token_hash",
        "admin_sessions",
        ["token_hash"],
        unique=True,
    )
    op.create_index(
        "ix_admin_sessions_admin_user_id",
        "admin_sessions",
        ["admin_user_id"],
    )
    op.create_index(
        "ix_admin_sessions_user_revoked",
        "admin_sessions",
        ["admin_user_id", "revoked_at"],
    )
    op.create_index(
        "ix_admin_sessions_expires", "admin_sessions", ["expires_at"]
    )

    # --------------------------------------------------------
    # 4. Audit log (append-only, no FKs to targets)
    # --------------------------------------------------------
    op.create_table(
        "admin_audit_logs",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column("admin_user_id", _UUID, nullable=True),
        sa.Column("admin_email", sa.String(length=255), nullable=True),
        sa.Column("action", sa.String(length=64), nullable=False),
        sa.Column(
            "target_entity_type", sa.String(length=32), nullable=True
        ),
        sa.Column("target_entity_id", sa.String(length=64), nullable=True),
        sa.Column(
            "outcome",
            sa.String(length=16),
            nullable=False,
            server_default="SUCCESS",
        ),
        sa.Column("reason", sa.Text(), nullable=True),
        sa.Column("request_id", sa.String(length=64), nullable=True),
        sa.Column("changed_fields", sa.JSON(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
    )
    op.create_index("ix_admin_audit_logs_action", "admin_audit_logs", ["action"])
    op.create_index(
        "ix_admin_audit_logs_created_at", "admin_audit_logs", ["created_at"]
    )
    op.create_index(
        "ix_admin_audit_action_created",
        "admin_audit_logs",
        ["action", "created_at"],
    )
    op.create_index(
        "ix_admin_audit_target",
        "admin_audit_logs",
        ["target_entity_type", "target_entity_id"],
    )

    # --------------------------------------------------------
    # 5. Login attempts (brute-force protection)
    # --------------------------------------------------------
    op.create_table(
        "admin_login_attempts",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column("email_hash", sa.String(length=64), nullable=False),
        sa.Column("ip_hash", sa.String(length=64), nullable=True),
        sa.Column(
            "attempted_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.func.now(),
        ),
        sa.Column(
            "succeeded",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
    )
    op.create_index(
        "ix_admin_login_attempts_email_time",
        "admin_login_attempts",
        ["email_hash", "attempted_at"],
    )
    op.create_index(
        "ix_admin_login_attempts_ip_time",
        "admin_login_attempts",
        ["ip_hash", "attempted_at"],
    )

    # --------------------------------------------------------
    # 6. PostgreSQL: deny Supabase API roles
    # --------------------------------------------------------
    _protect_admin_tables()


# ============================================================
# DOWNGRADE
# ============================================================


def downgrade() -> None:
    op.drop_table("admin_login_attempts")
    op.drop_table("admin_audit_logs")
    op.drop_table("admin_sessions")
    op.drop_table("admin_role_permissions")
    op.drop_table("admin_user_roles")
    op.drop_table("admin_permissions")
    op.drop_table("admin_roles")
    op.drop_table("admin_users")

    op.drop_index("ix_users_is_suspended", table_name="users")
    op.drop_column("users", "auth_revoked_at")
    op.drop_column("users", "suspension_reason")
    op.drop_column("users", "suspended_at")
    op.drop_column("users", "is_suspended")
