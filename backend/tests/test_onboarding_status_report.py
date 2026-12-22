import pytest
from sqlalchemy import create_engine
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

import app.database.models  # noqa: F401 - register every table
from app.database.base import Base
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User
from scripts.onboarding_status_report import (
    OnboardingClass,
    build_report,
)


@pytest.fixture
def db():
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)

    with Session(engine) as session:
        yield session
        session.rollback()

    Base.metadata.drop_all(engine)
    engine.dispose()


def _user(db, index: int) -> User:
    user = User(
        full_name=f"Report Farmer {index}",
        mobile=f"98767{index:05d}",
        email=f"report{index}@example.com",
        password_hash="x",
        is_active=True,
        is_email_verified=True,
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    return user


def _farmer(db, user, **values) -> Farmer:
    farmer = Farmer(
        user_id=user.id,
        preferred_language=values.pop("preferred_language", "English"),
        experience_years=values.pop("experience_years", None),
        profile_completion=values.pop("profile_completion", 20),
        onboarding_completed=values.pop("onboarding_completed", False),
        **values,
    )
    db.add(farmer)
    db.commit()
    db.refresh(farmer)
    return farmer


def _farm(db, farmer) -> Farm:
    farm = Farm(
        farmer_id=farmer.id,
        farm_name="Report Field",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Ramapuram",
        land_area=1.5,
    )
    db.add(farm)
    db.commit()
    return farm


def test_report_classifies_every_state_without_writing(db):
    completed = _user(db, 1)
    _farmer(
        db,
        completed,
        onboarding_completed=True,
        profile_completion=100,
        experience_years=5,
    )

    likely = _user(db, 2)
    _farmer(
        db,
        likely,
        onboarding_completed=False,
        profile_completion=20,
        experience_years=2,
    )

    incomplete = _user(db, 3)
    _farmer(
        db,
        incomplete,
        onboarding_completed=False,
        profile_completion=20,
        experience_years=None,
    )

    inconsistent = _user(db, 4)
    _farmer(
        db,
        inconsistent,
        onboarding_completed=True,
        profile_completion=20,
    )

    inconsistent_pending = _user(db, 5)
    _farmer(
        db,
        inconsistent_pending,
        onboarding_completed=False,
        profile_completion=100,
    )

    _user(db, 6)  # no farmer profile

    report = build_report(db)

    by_email = {row.email: row for row in report.rows}

    assert by_email[completed.email].classification == (
        OnboardingClass.COMPLETED
    )
    assert by_email[completed.email].backfill_candidate is False

    assert by_email[likely.email].classification == OnboardingClass.PENDING
    assert by_email[likely.email].backfill_candidate is True

    assert by_email[incomplete.email].classification == OnboardingClass.PENDING
    assert by_email[incomplete.email].backfill_candidate is False

    assert by_email[inconsistent.email].classification == (
        OnboardingClass.INCONSISTENT
    )
    assert by_email[inconsistent_pending.email].classification == (
        OnboardingClass.INCONSISTENT
    )

    assert by_email[f"report6@example.com"].classification == (
        OnboardingClass.NO_PROFILE
    )

    assert report.summary == {
        "total_users": 6,
        "completed": 1,
        "pending": 2,
        "inconsistent": 2,
        "unknown": 0,
        "no_profile": 1,
        "backfill_candidates": 1,
    }


def test_farm_existence_never_implies_completion(db):
    user = _user(db, 1)
    farmer = _farmer(
        db,
        user,
        onboarding_completed=False,
        profile_completion=20,
        experience_years=None,
    )
    _farm(db, farmer)

    report = build_report(db)
    row = report.rows[0]

    assert row.farm_count == 1
    assert row.classification == OnboardingClass.PENDING
    assert row.backfill_candidate is False
    assert row.onboarding_completed is False


def test_report_does_not_mutate_the_database(db):
    user = _user(db, 1)
    farmer = _farmer(
        db,
        user,
        onboarding_completed=False,
        profile_completion=100,
        experience_years=4,
    )

    before = (
        farmer.onboarding_completed,
        farmer.profile_completion,
        farmer.preferred_language,
        farmer.experience_years,
    )

    build_report(db)
    db.expire_all()

    refreshed = db.get(Farmer, farmer.id)

    after = (
        refreshed.onboarding_completed,
        refreshed.profile_completion,
        refreshed.preferred_language,
        refreshed.experience_years,
    )

    assert after == before


def test_report_serializes_to_json_safe_dict(db):
    user = _user(db, 1)
    _farmer(
        db,
        user,
        onboarding_completed=True,
        profile_completion=100,
    )

    payload = build_report(db).to_dict()

    assert payload["summary"]["completed"] == 1
    assert payload["rows"][0]["email"] == user.email
    assert payload["rows"][0]["classification"] == "completed"
