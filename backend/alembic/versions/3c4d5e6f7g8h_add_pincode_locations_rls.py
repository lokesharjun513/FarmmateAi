"""add row level security to pincode_locations

Revision ID: 3c4d5e6f7g8h
Revises: 2b3e6e9199f2
Create Date: 2026-12-05 00:00:00.000000

Enables RLS on pincode_locations unconditionally and denies all access
to Supabase anon and authenticated roles. pincode_locations is a backend-only
reference table; no public read access is granted.

Offline-compatible: uses PostgreSQL DO blocks so role detection occurs at
execution time, not at migration generation time. Privilege revocation uses
IF EXISTS guards so missing roles are handled safely.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "3c4d5e6f7g8h"
down_revision: Union[str, Sequence[str], None] = "2b3e6e9199f2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def _revoke_privileges_sql(table: str) -> str:
    """Generate SQL to revoke all table privileges from PUBLIC and Supabase roles."""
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
    """Generate DO block SQL that enables RLS unconditionally and denies all
    access for anon and authenticated roles (if they exist)."""
    return f"""
        ALTER TABLE {table} ENABLE ROW LEVEL SECURITY;
        DO $$
        BEGIN
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                DROP POLICY IF EXISTS "Allow public read access on {table}" ON {table};
                DROP POLICY IF EXISTS "Deny all access on {table} from anon" ON {table};
                CREATE POLICY "Deny all access on {table} from anon"
                    ON {table}
                    FOR ALL TO anon
                    USING (false)
                    WITH CHECK (false);
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                DROP POLICY IF EXISTS "Allow public read access on {table} (authenticated)" ON {table};
                DROP POLICY IF EXISTS "Deny all access on {table} from authenticated" ON {table};
                CREATE POLICY "Deny all access on {table} from authenticated"
                    ON {table}
                    FOR ALL TO authenticated
                    USING (false)
                    WITH CHECK (false);
            END IF;
        END $$;
    """


def upgrade() -> None:
    # RLS is PostgreSQL-specific; skip safely for SQLite tests.
    conn = op.get_bind()
    if conn.dialect.name != "postgresql":
        return

    # Enable RLS unconditionally, revoke all privileges, and deny all access
    # for Supabase API roles. pincode_locations is backend-only; no public
    # read access is granted.
    op.execute(_revoke_privileges_sql("pincode_locations"))
    op.execute(_deny_rls_policies_sql("pincode_locations"))


def downgrade() -> None:
    # RLS is PostgreSQL-specific; skip safely for SQLite tests.
    conn = op.get_bind()
    if conn.dialect.name != "postgresql":
        return

    op.execute(
        """
        DO $$
        BEGIN
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                DROP POLICY IF EXISTS "Deny all access on pincode_locations from anon" ON pincode_locations;
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                DROP POLICY IF EXISTS "Deny all access on pincode_locations from authenticated" ON pincode_locations;
            END IF;
            IF NOT EXISTS (
                SELECT 1 FROM pg_policies WHERE tablename = 'pincode_locations'
            ) THEN
                ALTER TABLE pincode_locations DISABLE ROW LEVEL SECURITY;
            END IF;
        END $$;
        """
    )
    op.execute("REVOKE ALL ON TABLE pincode_locations FROM PUBLIC;")
    op.execute(
        """
        DO $$
        BEGIN
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                REVOKE ALL ON TABLE pincode_locations FROM anon;
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                REVOKE ALL ON TABLE pincode_locations FROM authenticated;
            END IF;
        END $$;
        """
    )
