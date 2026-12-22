"""administrator TOTP MFA

Revision ID: c9d0e1f2a3b4
Revises: f4a8b2c6d9e1
Create Date: 2026-12-20 00:00:00.000000

Additive only:

1. ``admin_users`` gains encrypted TOTP secret storage, a confirmation
   timestamp and the last accepted time step (replay protection).
2. ``admin_recovery_codes`` stores single-use recovery-code hashes.

The new table is hardened exactly like the existing administration
tables: RLS enabled, Supabase API roles denied and privileges revoked.
The FastAPI backend connects as the table owner and keeps access.
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

# revision identifiers, used by Alembic.
revision: str = "c9d0e1f2a3b4"
down_revision: Union[str, Sequence[str], None] = "f4a8b2c6d9e1"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

_UUID = postgresql.UUID(as_uuid=True)

_RECOVERY_TABLE = "admin_recovery_codes"


def _protect_recovery_table() -> None:
    conn = op.get_bind()
    if conn.dialect.name != "postgresql":
        return

    table = _RECOVERY_TABLE

    op.execute(f"REVOKE ALL ON TABLE {table} FROM PUBLIC;")
    op.execute(
        f"""
        DO $$
        BEGIN
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                REVOKE ALL ON TABLE {table} FROM anon;
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                REVOKE ALL ON TABLE {table} FROM authenticated;
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
                REVOKE ALL ON TABLE {table} FROM service_role;
            END IF;
        END $$;
        """
    )

    op.execute(f"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY;")

    op.execute(
        f"""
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
    )


def upgrade() -> None:
    op.add_column(
        "admin_users",
        sa.Column("totp_secret_encrypted", sa.Text(), nullable=True),
    )
    op.add_column(
        "admin_users",
        sa.Column(
            "totp_confirmed_at",
            sa.DateTime(timezone=True),
            nullable=True,
        ),
    )
    op.add_column(
        "admin_users",
        sa.Column("totp_last_used_step", sa.BigInteger(), nullable=True),
    )

    op.create_table(
        _RECOVERY_TABLE,
        sa.Column("id", _UUID, primary_key=True),
        sa.Column(
            "admin_user_id",
            _UUID,
            sa.ForeignKey("admin_users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("code_hash", sa.String(length=64), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.Column("used_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("used_ip_hash", sa.String(length=64), nullable=True),
        sa.UniqueConstraint(
            "admin_user_id",
            "code_hash",
            name="uq_admin_recovery_codes_admin_hash",
        ),
    )
    op.create_index(
        "ix_admin_recovery_codes_admin_user_id",
        _RECOVERY_TABLE,
        ["admin_user_id"],
    )
    op.create_index(
        "ix_admin_recovery_codes_admin_used",
        _RECOVERY_TABLE,
        ["admin_user_id", "used_at"],
    )

    _protect_recovery_table()


def downgrade() -> None:
    op.drop_table(_RECOVERY_TABLE)
    op.drop_column("admin_users", "totp_last_used_step")
    op.drop_column("admin_users", "totp_confirmed_at")
    op.drop_column("admin_users", "totp_secret_encrypted")
