"""protect internal application tables with RLS

Revision ID: d9e8f7a6b5c4
Revises: c4d5e6f6a7b8
Create Date: 2026-12-10 00:00:00.000000

Enables Row Level Security unconditionally on internal application tables,
revokes all table and sequence privileges from PUBLIC, anon, and authenticated,
and adds deny-all RLS policies for Supabase API roles. The FastAPI backend
connects as the table owner and retains full access.

Protected tables:
- lgd_import_lock: internal LGD seeding lock, no external access
- scheduled_jobs: persistent scheduler schedules, no external access
- scheduled_job_executions: scheduler execution history, no external access
- notification_outbox: transactional notification queue, no external access
- email_verification_challenges: email OTP challenges, no external access

Offline-compatible: uses PostgreSQL DO blocks so role detection occurs
at execution time, not at migration generation time. Privilege revocation
uses IF EXISTS guards so missing roles are handled safely.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "d9e8f7a6b5c4"
down_revision: Union[str, Sequence[str], None] = "c4d5e6f6a7b8"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

# Tables that must be fully protected from Supabase API roles
PROTECTED_TABLES = [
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


def _deny_rls_policies_sql(table: str) -> str:
    """Generate DO block SQL that enables RLS unconditionally and denies all
    access for anon and authenticated roles (if they exist)."""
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
        # Revoke all table and sequence privileges first
        op.execute(_revoke_privileges_sql(table))
        op.execute(_revoke_sequence_privileges_sql(table))
        # Then enable RLS and add deny-all policies
        op.execute(_deny_rls_policies_sql(table))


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
