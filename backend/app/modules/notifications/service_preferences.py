"""Farmer notification preference read/update service."""

from __future__ import annotations

from uuid import UUID

from sqlalchemy.orm import Session

from app.modules.notifications.models_preferences import (
    NotificationPreference,
)
from app.modules.notifications.reminders import get_or_create_preferences
from app.modules.notifications.schemas import (
    NotificationPreferenceUpdate,
)


def read_preferences(
    db: Session,
    farmer_id: UUID,
) -> NotificationPreference:
    preference = get_or_create_preferences(db, farmer_id)

    db.commit()
    db.refresh(preference)

    return preference


def update_preferences(
    db: Session,
    farmer_id: UUID,
    payload: NotificationPreferenceUpdate,
) -> NotificationPreference:
    preference = get_or_create_preferences(db, farmer_id)

    updates = payload.model_dump(exclude_unset=True, exclude_none=True)

    for field, value in updates.items():
        setattr(preference, field, value)

    db.commit()
    db.refresh(preference)

    return preference
