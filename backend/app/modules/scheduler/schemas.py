from datetime import datetime

from pydantic import BaseModel


class SchedulerRunResponse(BaseModel):
    processed_farms: int

    processed_crop_seasons: int

    weather_updated: int

    advisor_generated: int

    notifications_created: int

    expired_sessions: int

    completed: bool


class SchedulerDiagnosticsResponse(BaseModel):
    """Operational view of the persistent scheduler.

    Aggregates only; no per-farm data is exposed.
    """

    dispatcher_running: bool
    last_tick_at: datetime | None
    worker_id: str
    now: datetime
    executions: dict[str, int]
    schedules: dict[str, int]
    stale_running: int
    retry_delays_minutes: list[int]
    max_attempts: int