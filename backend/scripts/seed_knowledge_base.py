#!/usr/bin/env python3
"""
seed_knowledge_base.py — Idempotent agricultural knowledge base seeder.

Imports verified agricultural knowledge articles into the knowledge base
tables. Safe for repeated execution — no duplicate records are created.

Safety gates:
  - Requires --production to write; otherwise runs as dry-run.
  - Dry-run performs content validation only; no database connection.
  - Refuses to run when APP_ENV=test or APP_ENV=testing.
  - All changes are wrapped in a single transaction; rollback on failure.
  - Supports --database-url for targeting a specific database.

Usage:
  # Dry-run (validate content, no DB writes):
  python scripts/seed_knowledge_base.py

  # Write to a target database:
  python scripts/seed_knowledge_base.py --production \
      --database-url postgresql+psycopg://user:pass@host:5432/db

  # Force re-run (same idempotent result):
  python scripts/seed_knowledge_base.py --production --force
"""

from __future__ import annotations

import argparse
import os
import sys
import uuid
from datetime import date
from pathlib import Path

# Ensure UTF-8 output on Windows cp1252 console.
sys.stdout.reconfigure(encoding="utf-8")
sys.stderr.reconfigure(encoding="utf-8")

PROJECT_ROOT = Path(__file__).parent.parent
sys.path.insert(0, str(PROJECT_ROOT / "backend"))

from app.modules.knowledge_base.seed_content import (  # noqa: E402
    ARTICLES,
    CATEGORIES,
    SOURCES,
)


def _assert_not_test_env() -> None:
    """Safety guard: block writes in test environment.

    Called only from main() / write_to_database(), not at import time,
    so the module can be imported by tests under APP_ENV=testing.
    """
    app_env = os.environ.get("APP_ENV", "development")
    if app_env in ("test", "testing"):
        raise RuntimeError(
            f"seed_knowledge_base.py refuses to write in APP_ENV={app_env}. "
            "Set APP_ENV=development or production to proceed."
        )


# ---------------------------------------------------------------------------
# Content validation (dry-run only, no DB required)
# ---------------------------------------------------------------------------

class ImportSummary:
    """Tracks import statistics for reporting."""

    def __init__(self) -> None:
        self.sources_created = 0
        self.sources_existing = 0
        self.categories_created = 0
        self.categories_existing = 0
        self.articles_created = 0
        self.articles_existing = 0
        self.articles_updated = 0
        self.translations_created = 0
        self.translations_existing = 0
        self.review_history_created = 0
        self.errors: list[str] = []

    def add_error(self, message: str) -> None:
        self.errors.append(message)

    def report(self) -> str:
        lines = [
            "=== Knowledge Base Import Summary ===",
            f"Sources:     {self.sources_created} created, {self.sources_existing} existing",
            f"Categories:  {self.categories_created} created, {self.categories_existing} existing",
            f"Articles:    {self.articles_created} created, {self.articles_existing} existing, {self.articles_updated} updated",
            f"Translations:{self.translations_created} created, {self.translations_existing} existing",
            f"Review history: {self.review_history_created} created",
        ]
        if self.errors:
            lines.append("")
            lines.append("Errors:")
            for err in self.errors:
                lines.append(f"  - {err}")
        return "\n".join(lines)


def _topic_to_slug(topic: str) -> str:
    """Convert a topic name to a category slug."""
    return topic.lower().replace(" and ", "-").replace(" ", "-")


def validate_content() -> ImportSummary:
    """Validate seed content without touching the database.

    Checks for:
      - Duplicate article titles within the same crop
      - Missing source references
      - Missing category slug matches
      - Invalid language codes
      - Empty content
    """
    summary = ImportSummary()
    seen: set[tuple[str, str]] = set()
    valid_languages = {"en", "te", "hi"}
    valid_statuses = {"verified", "pending", "unverified"}

    # Index sources and categories by name/slug
    source_names = {s["name"] for s in SOURCES}
    category_slugs = {c["slug"] for c in CATEGORIES}
    summary.sources_created = len(SOURCES)
    summary.categories_created = len(CATEGORIES)

    # Build expected category slugs from topics
    topic_slugs = {
        a.topic.lower().replace(" and ", "-").replace(" ", "-")
        for a in ARTICLES
    }

    for article in ARTICLES:
        # Duplicate check
        key = (article.title, article.crop)
        if key in seen:
            summary.add_error(
                f"Duplicate article: '{article.title}' for crop '{article.crop}'"
            )
        seen.add(key)

        # Source validation
        if article.source_name not in source_names:
            summary.add_error(
                f"Unknown source '{article.source_name}' for article "
                f"'{article.title}'"
            )

        # Category validation (topic slug should match a category slug)
        topic_slug = _topic_to_slug(article.topic)
        if topic_slug not in category_slugs:
            # Fuzzy check
            if not any(
                topic_slug in slug or slug in topic_slug
                for slug in category_slugs
            ):
                summary.add_error(
                    f"No category slug matches topic '{article.topic}' "
                    f"(expected '{topic_slug}') for article '{article.title}'"
                )

        # Language validation
        if article.language not in valid_languages:
            summary.add_error(
                f"Invalid language '{article.language}' for article "
                f"'{article.title}'"
            )

        # Verification status validation
        if article.verification_status not in valid_statuses:
            summary.add_error(
                f"Invalid verification_status '{article.verification_status}' "
                f"for article '{article.title}'"
            )

        # Content non-empty
        if not article.content or not article.content.strip():
            summary.add_error(
                f"Empty content for article '{article.title}'"
            )
        if not article.title or not article.title.strip():
            summary.add_error("Empty article title found")

        # Translation validation
        if article.translations:
            for lang, (t_title, t_content, t_verified) in article.translations.items():
                if lang not in valid_languages:
                    summary.add_error(
                        f"Invalid translation language '{lang}' for article "
                        f"'{article.title}'"
                    )
                if not t_title or not t_content:
                    summary.add_error(
                        f"Empty translation ({lang}) for article "
                        f"'{article.title}'"
                    )

        # Count expected creations for dry-run reporting
        summary.articles_created += 1
        if article.translations:
            summary.translations_created += len(article.translations)
        if not article.is_draft and article.verification_status == "verified":
            summary.review_history_created += 1

    summary.sources_existing = 0
    summary.categories_existing = 0
    summary.articles_existing = 0
    summary.translations_existing = 0

    return summary


# ---------------------------------------------------------------------------
# Database write (production only)
# ---------------------------------------------------------------------------

def write_to_database(
    database_url: str | None,
    summary: ImportSummary,
    force: bool = False,
) -> None:
    """Write validated content to the target database.

    Idempotent: uses title+crop as the dedup key for articles.
    All changes are committed in a single transaction.
    """
    from sqlalchemy import create_engine, inspect, select, text
    from sqlalchemy.orm import Session

    from app.modules.knowledge_base.models import (
        KnowledgeArticle,
        KnowledgeCategory,
        KnowledgeReviewHistory,
        KnowledgeSource,
        KnowledgeTranslation,
    )
    from app.database.session import build_engine_kwargs

    url = database_url or os.environ.get("DATABASE_URL")
    if not url:
        summary.add_error("No DATABASE_URL set and --database-url not provided")
        return

    _assert_not_test_env()

    kwargs = build_engine_kwargs(url)
    engine = create_engine(url, **kwargs)

    try:
        with Session(engine) as db:
            if os.getenv("APP_ENV") == "production":
                required_tables = {
                    model.__tablename__
                    for model in (
                        KnowledgeArticle, KnowledgeCategory, KnowledgeReviewHistory,
                        KnowledgeSource, KnowledgeTranslation,
                    )
                }
                if not required_tables.issubset(inspect(db.connection()).get_table_names()):
                    summary.add_error("Apply the knowledge-base Alembic migration before seeding.")
                    return
            else:
                from app.database.base import Base

                Base.metadata.create_all(bind=engine)

            source_ids: dict[str, uuid.UUID] = {}
            for src in SOURCES:
                existing = db.scalar(
                    select(KnowledgeSource).where(
                        KnowledgeSource.name == src["name"]
                    )
                )
                if existing:
                    source_ids[src["name"]] = existing.id
                    summary.sources_existing += 1
                    continue
                source = KnowledgeSource(
                    name=src["name"],
                    organization=src["organization"],
                    url=src["url"],
                    verification_status=src["verification_status"],
                )
                db.add(source)
                db.flush()
                source_ids[src["name"]] = source.id
                summary.sources_created += 1

            category_ids: dict[str, uuid.UUID] = {}
            for cat in CATEGORIES:
                existing = db.scalar(
                    select(KnowledgeCategory).where(
                        KnowledgeCategory.slug == cat["slug"]
                    )
                )
                if existing:
                    category_ids[cat["slug"]] = existing.id
                    summary.categories_existing += 1
                    continue
                category = KnowledgeCategory(
                    name=cat["name"],
                    slug=cat["slug"],
                    description=cat["description"],
                )
                db.add(category)
                db.flush()
                category_ids[cat["slug"]] = category.id
                summary.categories_created += 1

            # Map topic names to category slugs
            topic_to_slug = {}
            for cat in CATEGORIES:
                topic_to_slug[cat["name"]] = cat["slug"]

            name_to_source = {src["name"]: src for src in SOURCES}

            for article in ARTICLES:
                topic_slug = _topic_to_slug(article.topic)
                category_id = category_ids.get(topic_slug)
                if category_id is None:
                    # Fuzzy match
                    for slug, cid in category_ids.items():
                        if topic_slug in slug or slug in topic_slug:
                            category_id = cid
                            break
                if category_id is None:
                    summary.add_error(
                        f"No category found for topic '{article.topic}' "
                        f"(article: {article.title})"
                    )
                    continue

                source_id = source_ids.get(article.source_name)

                existing = db.scalar(
                    select(KnowledgeArticle).where(
                        KnowledgeArticle.title == article.title,
                        KnowledgeArticle.crop == article.crop,
                    )
                )

                if existing:
                    summary.articles_existing += 1
                    if (
                        existing.content != article.content
                        or existing.verification_status
                        != article.verification_status
                        or existing.is_draft != article.is_draft
                    ):
                        existing.content = article.content
                        existing.verification_status = (
                            article.verification_status
                        )
                        existing.is_draft = article.is_draft
                        existing.version = article.version
                        existing.last_review_date = date.today()
                        db.flush()
                        summary.articles_updated += 1
                    article_id = existing.id
                else:
                    new_article = KnowledgeArticle(
                        category_id=category_id,
                        source_id=source_id,
                        title=article.title,
                        content=article.content,
                        crop=article.crop,
                        topic=article.topic,
                        region=article.region,
                        language=article.language,
                        source_url=article.source_url,
                        publication_date=article.publication_date,
                        last_review_date=article.last_review_date,
                        verification_status=article.verification_status,
                        version=article.version,
                        is_draft=article.is_draft,
                    )
                    db.add(new_article)
                    db.flush()
                    article_id = new_article.id
                    summary.articles_created += 1

                # Translations
                if article.translations:
                    for lang, (
                        t_title,
                        t_content,
                        t_verified,
                    ) in article.translations.items():
                        existing_trans = db.scalar(
                            select(KnowledgeTranslation).where(
                                KnowledgeTranslation.article_id
                                == article_id,
                                KnowledgeTranslation.language == lang,
                            )
                        )
                        if existing_trans:
                            summary.translations_existing += 1
                            continue
                        translation = KnowledgeTranslation(
                            article_id=article_id,
                            language=lang,
                            title=t_title,
                            content=t_content,
                            is_verified=t_verified,
                        )
                        db.add(translation)
                        db.flush()
                        summary.translations_created += 1

                # Review history for verified, non-draft articles
                if (
                    not article.is_draft
                    and article.verification_status == "verified"
                ):
                    existing_review = db.scalar(
                        select(KnowledgeReviewHistory).where(
                            KnowledgeReviewHistory.article_id == article_id,
                        )
                    )
                    if not existing_review:
                        review = KnowledgeReviewHistory(
                            article_id=article_id,
                            reviewer_id=None,
                            review_date=article.last_review_date or date.today(),
                            verification_status=article.verification_status,
                            notes=(
                                "Initial import from verified agricultural "
                                "extension source."
                            ),
                        )
                        db.add(review)
                        db.flush()
                        summary.review_history_created += 1

            db.commit()

    except Exception as exc:  # noqa: BLE001
        summary.add_error(f"Database write failed ({type(exc).__name__}).")
        raise
    finally:
        engine.dispose()


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main() -> None:
    parser = argparse.ArgumentParser(
        description="Seed the agricultural knowledge base (idempotent)."
    )
    parser.add_argument(
        "--production",
        action="store_true",
        help="Actually write to the database. Without this flag, dry-run only.",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Force re-run (same idempotent result).",
    )
    parser.add_argument(
        "--database-url",
        help="Target database URL (overrides DATABASE_URL env var).",
    )
    args = parser.parse_args()

    dry_run = not args.production

    if dry_run:
        print("=== DRY RUN: Content validation only, no database writes ===")
    else:
        print("=== PRODUCTION WRITE: Changes will be committed ===")
        _assert_not_test_env()

    # Phase 1: Validate content (always, no DB needed)
    print("\n[1/2] Validating seed content...")
    summary = validate_content()

    if summary.errors:
        print("\nContent validation failed:")
        for err in summary.errors:
            print(f"  - {err}")
        sys.exit(1)

    print("Content validation passed.")

    print("\n" + summary.report())
    if dry_run:
        print("\nDry-run complete — no changes committed.")
        return

    summary = ImportSummary()
    print("\n[2/2] Writing to the configured database")
    try:
        write_to_database(args.database_url, summary, force=args.force)
    except Exception as exc:  # noqa: BLE001
        print(f"\nERROR: Database write failed ({type(exc).__name__}).", file=sys.stderr)
        sys.exit(1)
    if summary.errors:
        for error in summary.errors:
            print(f"\nERROR: {error}", file=sys.stderr)
        sys.exit(1)
    print("\nAll changes committed successfully.")
    print("\n" + summary.report())


if __name__ == "__main__":
    main()
