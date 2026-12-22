"""add foreign key from email_verification_challenges.user_id to users.id

Revision ID: e7f6a5b4c3d2
Revises: d9e8f7a6b5c4
Create Date: 2026-12-10 00:00:00.000000

Adds referential integrity between email_verification_challenges.user_id
and users.id.

Type alignment:
- users.id is PostgreSQL UUID type
- email_verification_challenges.user_id is VARCHAR(36) storing UUID strings
- This migration casts user_id to UUID using USING user_id::uuid, then
  adds a FOREIGN KEY constraint with ON DELETE CASCADE

Behavior:
- User deletion cascades to delete their verification challenges
- Prevents orphaned challenges for deleted accounts
- Safe for environments where email verification migration already applied:
  existing VARCHAR UUID strings are cast in place; no data loss

Offline-compatible: standard ALTER TABLE operations supported in offline mode.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql


revision: str = "e7f6a5b4c3d2"
down_revision: Union[str, Sequence[str], None] = "d9e8f7a6b5c4"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # Alter user_id column from VARCHAR(36) to UUID, casting existing values
    op.alter_column(
        "email_verification_challenges",
        "user_id",
        existing_type=sa.String(length=36),
        type_=postgresql.UUID(as_uuid=True),
        existing_nullable=False,
        postgresql_using="user_id::uuid",
    )

    # Add foreign key with cascade delete to prevent orphaned challenges
    op.create_foreign_key(
        "fk_email_verification_challenges_user_id_users",
        "email_verification_challenges",
        "users",
        ["user_id"],
        ["id"],
        ondelete="CASCADE",
    )


def downgrade() -> None:
    # Drop the foreign key first
    op.drop_constraint(
        "fk_email_verification_challenges_user_id_users",
        "email_verification_challenges",
        type_="foreignkey",
    )

    # Revert user_id back to VARCHAR(36)
    op.alter_column(
        "email_verification_challenges",
        "user_id",
        existing_type=postgresql.UUID(as_uuid=True),
        type_=sa.String(length=36),
        existing_nullable=False,
        postgresql_using="user_id::varchar",
    )
