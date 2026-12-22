"""
Single backend definition of activity completion progress.

Used by the dashboard, the Tasks workspace summary and any other surface
that reports how much of a crop's / farm's planned work is done.

Rules (P3.18 section 4.7):
- Completed applicable activities / total applicable activities.
- Skipped activities are resolved but NOT completed.
- Overdue activities are NOT completed.
- Rescheduled activities are NOT completed.
- An empty plan has no percentage (``None``), never a misleading 0/100.
- This is activity completion, not biological crop growth.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
from datetime import date
from typing import Protocol

RESOLVED_STATUSES = ("COMPLETED", "SKIPPED")
PENDING_STATUSES = ("PENDING", "IN_PROGRESS")


class _ActivityLike(Protocol):
    status: object
    scheduled_date: date


def _status_value(status: object) -> str:
    """Normalize an ActivityStatus enum or a plain string."""

    value = getattr(status, "value", status)

    return str(value)


@dataclass(frozen=True)
class ActivityProgress:
    total: int
    completed: int
    skipped: int
    pending: int
    overdue: int
    today: int
    resolved: int
    percentage: int | None

    @property
    def has_activities(self) -> bool:
        return self.total > 0

    @property
    def label(self) -> str:
        if self.percentage is None:
            return "No activities planned"
        return f"{self.percentage}%"


def calculate_activity_progress(
    activities: Iterable[_ActivityLike],
    today: date | None,
) -> ActivityProgress:
    """
    Compute progress for the given activities.

    ``today`` is the farm-local date. When it is unknown, overdue/today
    counts stay 0 but completion counts are still exact.
    """

    total = 0
    completed = 0
    skipped = 0
    pending = 0
    overdue = 0
    same_day = 0

    for activity in activities:
        total += 1

        status = _status_value(activity.status)

        if status == "COMPLETED":
            completed += 1
            continue

        if status == "SKIPPED":
            skipped += 1
            continue

        pending += 1

        if today is not None and activity.scheduled_date is not None:
            if activity.scheduled_date < today:
                overdue += 1
            elif activity.scheduled_date == today:
                same_day += 1

    percentage: int | None

    if total == 0:
        percentage = None
    else:
        # Never round a nearly-finished plan up to a false 100%.
        percentage = int(completed * 100 / total)

        if percentage == 100 and completed < total:
            percentage = 99

    return ActivityProgress(
        total=total,
        completed=completed,
        skipped=skipped,
        pending=pending,
        overdue=overdue,
        today=same_day,
        resolved=completed + skipped,
        percentage=percentage,
    )
