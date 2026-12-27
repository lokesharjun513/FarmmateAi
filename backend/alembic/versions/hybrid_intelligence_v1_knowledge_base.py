"""hybrid intelligence V1 agricultural knowledge base

Revision ID: f1e2d3c4b5a6
Revises: e9f0a1b2c3d4
Create Date: 2026-12-25 00:00:00.000000

Adds knowledge sources, categories, articles, translations and review
history tables for the Hybrid Intelligence V1 agricultural knowledge base.
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

# revision identifiers, used by Alembic.
revision: str = "f1e2d3c4b5a6"
down_revision: Union[str, Sequence[str], None] = "e9f0a1b2c3d4"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

_UUID = postgresql.UUID(as_uuid=True)
_TABLES = (
    "knowledge_sources",
    "knowledge_categories",
    "knowledge_articles",
    "knowledge_translations",
    "knowledge_review_history",
)


def _restrict_postgresql_access() -> None:
    if op.get_bind().dialect.name != "postgresql":
        return

    # Supabase can grant new tables to its API roles by default. Keep drafts,
    # translations, and review history behind the application's access checks.
    for table in _TABLES:
        op.execute(f"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY")
        op.execute(f"REVOKE ALL ON TABLE {table} FROM PUBLIC")
        for role in ("anon", "authenticated", "service_role"):
            op.execute(
                f"""
                DO $$
                BEGIN
                    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '{role}') THEN
                        REVOKE ALL ON TABLE {table} FROM {role};
                    END IF;
                END $$;
                """
            )


def upgrade() -> None:
    op.create_table(
        "knowledge_sources",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column("name", sa.String(length=255), nullable=False),
        sa.Column("organization", sa.String(length=255), nullable=False),
        sa.Column("url", sa.String(length=2048), nullable=False),
        sa.Column("verification_status", sa.String(length=40), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
    )

    op.create_table(
        "knowledge_categories",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column("name", sa.String(length=255), nullable=False),
        sa.Column("slug", sa.String(length=255), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
    )

    op.create_table(
        "knowledge_articles",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column(
            "category_id",
            _UUID,
            sa.ForeignKey("knowledge_categories.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "source_id",
            _UUID,
            sa.ForeignKey("knowledge_sources.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column("title", sa.String(length=500), nullable=False),
        sa.Column("content", sa.Text(), nullable=False),
        sa.Column("crop", sa.String(length=100), nullable=False),
        sa.Column("variety", sa.String(length=100), nullable=True),
        sa.Column("growth_stage", sa.String(length=100), nullable=True),
        sa.Column("topic", sa.String(length=255), nullable=False),
        sa.Column("region", sa.String(length=100), nullable=True),
        sa.Column("language", sa.String(length=10), nullable=False),
        sa.Column("source_url", sa.String(length=2048), nullable=True),
        sa.Column("publication_date", sa.Date(), nullable=True),
        sa.Column("last_review_date", sa.Date(), nullable=True),
        sa.Column("verification_status", sa.String(length=40), nullable=False),
        sa.Column("version", sa.String(length=32), nullable=False, server_default="1"),
        sa.Column("is_draft", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
    )
    op.create_index("ix_knowledge_articles_category_id", "knowledge_articles", ["category_id"])
    op.create_index("ix_knowledge_articles_source_id", "knowledge_articles", ["source_id"])
    op.create_index("ix_knowledge_articles_language", "knowledge_articles", ["language"])
    op.create_index("ix_knowledge_articles_crop", "knowledge_articles", ["crop"])
    op.create_index("ix_knowledge_articles_topic", "knowledge_articles", ["topic"])
    op.create_index(
        "ix_knowledge_articles_verification_status", "knowledge_articles", ["verification_status"]
    )
    op.create_index("ix_knowledge_articles_is_draft", "knowledge_articles", ["is_draft"])

    op.create_table(
        "knowledge_translations",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column(
            "article_id",
            _UUID,
            sa.ForeignKey("knowledge_articles.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("language", sa.String(length=10), nullable=False),
        sa.Column("title", sa.String(length=500), nullable=False),
        sa.Column("content", sa.Text(), nullable=False),
        sa.Column("is_verified", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
    )
    op.create_index("ix_knowledge_translations_article_id", "knowledge_translations", ["article_id"])
    op.create_index("ix_knowledge_translations_language", "knowledge_translations", ["language"])

    op.create_table(
        "knowledge_review_history",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column(
            "article_id",
            _UUID,
            sa.ForeignKey("knowledge_articles.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("reviewer_id", _UUID, nullable=True),
        sa.Column("review_date", sa.Date(), nullable=False),
        sa.Column("verification_status", sa.String(length=40), nullable=False),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
    )
    op.create_index(
        "ix_knowledge_review_history_article_id", "knowledge_review_history", ["article_id"]
    )
    _restrict_postgresql_access()


def downgrade() -> None:
    op.drop_index(
        "ix_knowledge_review_history_article_id", table_name="knowledge_review_history"
    )
    op.drop_table("knowledge_review_history")

    op.drop_index("ix_knowledge_translations_language", table_name="knowledge_translations")
    op.drop_index("ix_knowledge_translations_article_id", table_name="knowledge_translations")
    op.drop_table("knowledge_translations")

    op.drop_index("ix_knowledge_articles_is_draft", table_name="knowledge_articles")
    op.drop_index(
        "ix_knowledge_articles_verification_status", table_name="knowledge_articles"
    )
    op.drop_index("ix_knowledge_articles_topic", table_name="knowledge_articles")
    op.drop_index("ix_knowledge_articles_crop", table_name="knowledge_articles")
    op.drop_index("ix_knowledge_articles_language", table_name="knowledge_articles")
    op.drop_index("ix_knowledge_articles_source_id", table_name="knowledge_articles")
    op.drop_index("ix_knowledge_articles_category_id", table_name="knowledge_articles")
    op.drop_table("knowledge_articles")

    op.drop_table("knowledge_categories")

    op.drop_table("knowledge_sources")
