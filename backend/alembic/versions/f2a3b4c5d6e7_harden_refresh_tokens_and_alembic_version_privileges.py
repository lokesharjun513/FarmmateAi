"""harden refresh_tokens and alembic_version API-role privileges

Revision ID: f2a3b4c5d6e7
Revises: f1e2d3c4b5a6
Create Date: 2026-12-29 00:00:00.000000

Supabase grants ``ALL`` on new public tables to ``anon``, ``authenticated``
and ``service_role`` through default privileges.  ``refresh_tokens`` and
Alembic's ``alembic_version`` table were created after the earlier API-role
hardening sweep and therefore retained those grants.

This forward-only security migration:

* revokes all table privileges from ``PUBLIC`` and, when present, from
  ``anon``, ``authenticated`` and ``service_role`` on both tables;
* enables row-level security and adds explicit deny-all policies for the
  two non-owner API roles as defense in depth if a DML grant is re-added;
* leaves owner/backend access intact; the FastAPI backend authenticates as
  the table owner and does not use any Supabase API role.

Default privileges are intentionally not modified globally, so future
tables created under Supabase defaults still require explicit hardening.
``service_role`` has BYPASSRLS, so revoking its grants is the effective
control; deny policies cannot constrain it if a grant is ever restored.

Downgrade intentionally does nothing: privileges are never re-granted.
"""

from typing import Sequence, Union

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "f2a3b4c5d6e7"
down_revision: Union[str, Sequence[str], None] = "f1e2d3c4b5a6"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

_TABLES = ("refresh_tokens", "alembic_version")


def _revoke_and_enable_rls(table: str) -> str:
    return f"""
        DO $$
        BEGIN
            IF to_regclass('public.{table}') IS NULL THEN
                RAISE NOTICE 'Skipping missing table public.{table}';
            ELSE
                EXECUTE 'REVOKE ALL ON TABLE public.{table} FROM PUBLIC';
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                    EXECUTE 'REVOKE ALL ON TABLE public.{table} FROM anon';
                END IF;
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                    EXECUTE 'REVOKE ALL ON TABLE public.{table} FROM authenticated';
                END IF;
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
                    EXECUTE 'REVOKE ALL ON TABLE public.{table} FROM service_role';
                END IF;
                EXECUTE 'ALTER TABLE public.{table} ENABLE ROW LEVEL SECURITY';
            END IF;
        END $$;
    """


def _deny_policies(table: str) -> str:
    return f"""
        DO $$
        BEGIN
            IF to_regclass('public.{table}') IS NOT NULL THEN
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                    DROP POLICY IF EXISTS "Deny all access on {table} from anon"
                        ON public.{table};
                    CREATE POLICY "Deny all access on {table} from anon"
                        ON public.{table}
                        FOR ALL TO anon
                        USING (false)
                        WITH CHECK (false);
                END IF;
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                    DROP POLICY IF EXISTS "Deny all access on {table} from authenticated"
                        ON public.{table};
                    CREATE POLICY "Deny all access on {table} from authenticated"
                        ON public.{table}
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

    for table in _TABLES:
        op.execute(_revoke_and_enable_rls(table))
    for table in _TABLES:
        op.execute(_deny_policies(table))


def downgrade() -> None:
    # Privileges are never re-granted.
    pass
