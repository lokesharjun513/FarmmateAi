"""revoke service_role privileges on pincode_locations

Revision ID: b2c3d4e5f6a7
Revises: f8a7b6c5d4e3
Create Date: 2026-12-11 00:00:00.000000

Supabase grants ALL on newly created tables to the `service_role` role via
default privileges. `service_role` carries BYPASSRLS, so the deny-all RLS
policies applied by f8a7b6c5d4e3 cannot constrain it — privilege revocation
is the only effective control.

Audit confirmed no application code reads or writes `pincode_locations` as
`service_role`; the table is a backend-only reference table accessed over the
application's own database role (postgres). This migration therefore removes
the leftover `service_role` grants.

Actions (idempotent):
- REVOKE ALL ON TABLE pincode_locations FROM service_role (IF the role and
  the table exist)
- Leave PUBLIC / anon / authenticated revocations, RLS enablement, policies,
  indexes, constraints, ownership and existing records untouched.

Offline-compatible: role and table detection happen at execution time inside
a PostgreSQL DO block, not at migration generation time.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "b2c3d4e5f6a7"
down_revision: Union[str, Sequence[str], None] = "f8a7b6c5d4e3"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


TABLE = "pincode_locations"


def upgrade() -> None:
    conn = op.get_bind()
    if conn.dialect.name != "postgresql":
        return

    op.execute(
        f"""
        DO $$
        BEGIN
            IF EXISTS (
                SELECT 1 FROM pg_roles WHERE rolname = 'service_role'
            ) AND EXISTS (
                SELECT 1 FROM pg_class
                WHERE relname = '{TABLE}'
                  AND relnamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
            ) THEN
                REVOKE ALL ON TABLE public.{TABLE} FROM service_role;
            END IF;
        END $$;
        """
    )


def downgrade() -> None:
    # Deliberately a no-op: re-granting ALL to service_role would restore a
    # BYPASSRLS backdoor on a backend-only table. Operators who need the
    # grant back can apply it explicitly.
    conn = op.get_bind()
    if conn.dialect.name != "postgresql":
        return
