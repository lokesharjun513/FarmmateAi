"""revoke Supabase API role grants on all application tables

Revision ID: e5f6a7b8c9d0
Revises: c9d0e1f2a3b4
Create Date: 2026-12-20 00:00:00.000000

Supabase grants ``ALL`` on every table in the public schema to the
``anon``, ``authenticated`` and ``service_role`` roles by default.
Earlier hardening migrations covered only some tables (and
``service_role`` was left with access to most of them). This migration
finishes the sweep for every FarmMate table:

* ``REVOKE ALL`` from ``PUBLIC``, ``anon``, ``authenticated`` and
  ``service_role`` (``service_role`` has BYPASSRLS, so only revoked
  privileges can stop it).
* ``ENABLE ROW LEVEL SECURITY`` plus explicit deny-all policies for
  ``anon`` and ``authenticated`` (defense in depth if a grant is ever
  re-added).

The FastAPI backend connects as the table owner and is unaffected.
Downgrade intentionally does nothing: privileges are never re-granted.
"""

from typing import Sequence, Union

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "e5f6a7b8c9d0"
down_revision: Union[str, Sequence[str], None] = "c9d0e1f2a3b4"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

FARMMATE_TABLES = [
    "activities",
    "activity_events",
    "admin_audit_logs",
    "admin_login_attempts",
    "admin_permissions",
    "admin_recovery_codes",
    "admin_role_permissions",
    "admin_roles",
    "admin_sessions",
    "admin_user_roles",
    "admin_users",
    "ask_fm_messages",
    "ask_fm_sessions",
    "crop_seasons",
    "crop_stages",
    "device_tokens",
    "email_verification_challenges",
    "farmers",
    "farms",
    "lgd_import_lock",
    "notification_outbox",
    "notification_preferences",
    "notifications",
    "password_reset_challenges",
    "pincode_locations",
    "schedule_operations",
    "scheduled_job_executions",
    "scheduled_jobs",
    "users",
]


def _harden_table_sql(table: str) -> str:
    return f"""
        DO $$
        BEGIN
            IF to_regclass('{table}') IS NULL THEN
                RAISE NOTICE 'Skipping missing table {table}';
            ELSE
                EXECUTE 'REVOKE ALL ON TABLE {table} FROM PUBLIC';
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                    EXECUTE 'REVOKE ALL ON TABLE {table} FROM anon';
                END IF;
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                    EXECUTE 'REVOKE ALL ON TABLE {table} FROM authenticated';
                END IF;
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
                    EXECUTE 'REVOKE ALL ON TABLE {table} FROM service_role';
                END IF;
                EXECUTE 'ALTER TABLE {table} ENABLE ROW LEVEL SECURITY';
            END IF;
        END $$;
    """


def _deny_policies_sql(table: str) -> str:
    return f"""
        DO $$
        BEGIN
            IF to_regclass('{table}') IS NOT NULL THEN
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
            END IF;
        END $$;
    """


def upgrade() -> None:
    conn = op.get_bind()
    if conn.dialect.name != "postgresql":
        return

    for table in FARMMATE_TABLES:
        op.execute(_harden_table_sql(table))
    for table in FARMMATE_TABLES:
        op.execute(_deny_policies_sql(table))


def downgrade() -> None:
    # Privileges are never re-granted.
    pass
