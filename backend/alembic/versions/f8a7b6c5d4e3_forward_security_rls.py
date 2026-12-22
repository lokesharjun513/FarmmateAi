"""forward security migration: enforce RLS and revoke privileges on all protected tables

Revision ID: f8a7b6c5d4e3
Revises: e7f6a5b4c3d2
Create Date: 2026-12-10 00:00:00.000000

Applies corrected security protections to all six protected tables for
environments where earlier migration revisions may have already been applied
with incomplete or incorrect security settings.

Actions (idempotent):
- Enable RLS unconditionally on pincode_locations, lgd_import_lock,
  scheduled_jobs, scheduled_job_executions, notification_outbox,
  email_verification_challenges
- Remove any existing public-read policies on pincode_locations
- Revoke ALL table privileges from PUBLIC, anon, authenticated (IF EXISTS)
- Revoke ALL sequence privileges from PUBLIC, anon, authenticated (IF EXISTS)
- Add deny-all RLS policies for anon and authenticated (IF EXISTS roles)
- Preserve postgres backend access (no BYPASSRLS granted)

Offline-compatible: uses PostgreSQL DO blocks so role detection occurs at
execution time, not at migration generation time.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "f8a7b6c5d4e3"
down_revision: Union[str, Sequence[str], None] = "e7f6a5b4c3d2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

# All six protected tables
PROTECTED_TABLES = [
    "pincode_locations",
    "lgd_import_lock",
    "scheduled_jobs",
    "scheduled_job_executions",
    "notification_outbox",
    "email_verification_challenges",
]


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


def _revoke_sequence_privileges_sql(table: str) -> str:
    """Generate SQL to revoke all sequence privileges for sequences owned
    by the given table, from PUBLIC and Supabase roles."""
    return f"""
        DO $$
        DECLARE
            seq_name text;
        BEGIN
            FOR seq_name IN
                SELECT c.relname
                FROM pg_class c
                JOIN pg_depend d ON d.objid = c.oid
                JOIN pg_class t ON t.oid = d.refobjid
                WHERE c.relkind = 'S'
                  AND t.relname = '{table}'
                  AND d.deptype = 'a'
            LOOP
                EXECUTE format('REVOKE ALL ON SEQUENCE %I FROM PUBLIC', seq_name);
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                    EXECUTE format('REVOKE ALL ON SEQUENCE %I FROM anon', seq_name);
                END IF;
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                    EXECUTE format('REVOKE ALL ON SEQUENCE %I FROM authenticated', seq_name);
                END IF;
            END LOOP;
        END $$;
    """


def _remove_public_read_policies_sql(table: str) -> str:
    """Generate DO block SQL that removes any existing public-read policies."""
    return f"""
        DO $$
        BEGIN
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                DROP POLICY IF EXISTS "Allow public read access on {table}" ON {table};
                DROP POLICY IF EXISTS "Allow public read access on {table} (anon)" ON {table};
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                DROP POLICY IF EXISTS "Allow public read access on {table} (authenticated)" ON {table};
            END IF;
        END $$;
    """


def _enable_rls_and_deny_policies_sql(table: str) -> str:
    """Generate SQL that enables RLS unconditionally and adds deny-all
    policies for anon and authenticated roles (if they exist)."""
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


def upgrade() -> None:
    conn = op.get_bind()
    if conn.dialect.name != "postgresql":
        return

    for table in PROTECTED_TABLES:
        # Step 1: Remove any existing public-read policies (idempotent)
        op.execute(_remove_public_read_policies_sql(table))
        # Step 2: Revoke all table and sequence privileges
        op.execute(_revoke_privileges_sql(table))
        op.execute(_revoke_sequence_privileges_sql(table))
        # Step 3: Enable RLS unconditionally and add deny-all policies
        op.execute(_enable_rls_and_deny_policies_sql(table))


def downgrade() -> None:
    conn = op.get_bind()
    if conn.dialect.name != "postgresql":
        return

    for table in PROTECTED_TABLES:
        op.execute(
            f"""
            DO $$
            BEGIN
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                    DROP POLICY IF EXISTS "Deny all access on {table} from anon" ON {table};
                END IF;
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                    DROP POLICY IF EXISTS "Deny all access on {table} from authenticated" ON {table};
                END IF;
                IF NOT EXISTS (
                    SELECT 1 FROM pg_policies WHERE tablename = '{table}'
                ) THEN
                    ALTER TABLE {table} DISABLE ROW LEVEL SECURITY;
                END IF;
            END $$;
            """
        )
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
            END $$;
            """
        )
