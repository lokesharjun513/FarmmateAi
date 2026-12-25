from datetime import datetime

from pydantic import BaseModel, ConfigDict


# ============================================================
# FARMER
# ============================================================


class FarmerCard(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    full_name: str
    preferred_language: str | None = None


# ============================================================
# FARM
# ============================================================


class FarmCard(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str

    farm_name: str

    village: str
    mandal: str
    district: str
    state: str

    latitude: float | None = None
    longitude: float | None = None

    # IANA timezone identifier resolved server-side (e.g. 'Asia/Kolkata').
    # This is the farm's own timezone — never used for the user's greeting.
    timezone: str | None = None

    soil_type: str | None = None

    water_source: str | None = None
    water_availability: str | None = None
    irrigation_method: str | None = None

    land_area: float
    land_unit: str


# ============================================================
# CROP STAGE
# ============================================================


class CropStageCard(BaseModel):
    """
    Represents the actual crop-stage lifecycle state.

    This comes from CropStage and is NOT calculated
    by the mobile application.
    """

    id: str

    name: str

    description: str | None = None

    stage_order: int

    start_day: int

    end_day: int

    status: str

    started_at: str | None = None

    completed_at: str | None = None


# ============================================================
# ACTIVE CROP
# ============================================================


class CropCard(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str

    crop_name: str

    crop_variety: str | None = None

    season: str

    year: int

    status: str

    is_active: bool

    sowing_date: str

    expected_harvest_date: str | None = None

    harvested_date: str | None = None

    land_area: float

    land_unit: str

    crop_age_days: int

    estimated_duration_days: int

    progress_percentage: int

    current_stage: CropStageCard | None = None

    next_stage: CropStageCard | None = None


# ============================================================
# WEATHER
# ============================================================


class WeatherCard(BaseModel):
    temperature: float

    humidity: int

    condition: str

    rain_probability: int | None = None

    # Wind speed in km/h, when the provider reports it.
    wind_speed: float | None = None

    is_available: bool = True

    # Human-readable label of the location the weather is for.
    location_label: str | None = None

    # Place name reported by the weather provider itself.
    provider_location: str | None = None

    # When the provider last observed the conditions (ISO 8601).
    last_updated: datetime | None = None

    # True when the farm had saved coordinates to fetch weather for.
    has_coordinates: bool = False


# ============================================================
# ADVISOR
# ============================================================


class AdvisorCard(BaseModel):
    summary: str

    priority: str

    available: bool = True

    # Freshness of cached advice (ISO timestamp + stale flag). Older
    # clients ignore these additive fields.
    generated_at: str | None = None

    stale: bool = False

    # Machine-readable context reason when advice is unavailable:
    # no_farm | no_active_crop | farm_location_required |
    # farm_timezone_required | unavailable. None when advice is available.
    reason: str | None = None


# ============================================================
# ACTIVITY
# ============================================================


class ActivityItem(BaseModel):
    id: str

    title: str

    description: str | None = None

    activity_type: str

    priority: str

    status: str

    scheduled_date: str

    completed_date: str | None = None

    source: str | None = None

    # Farm that owns the activity (multi-farm dashboards).
    farm_id: str | None = None
    farm_name: str | None = None


# ============================================================
# ASK FARMATE
# ============================================================


class AskFMCard(BaseModel):
    active_session: bool


# ============================================================
# DASHBOARD STATISTICS
# ============================================================


class DashboardStats(BaseModel):

    total_tasks: int

    pending_tasks: int

    in_progress_tasks: int

    completed_tasks: int

    skipped_tasks: int

    today_tasks: int

    today_completed_tasks: int

    today_pending_tasks: int

    today_in_progress_tasks: int


# ============================================================
# FARM PORTFOLIO SUMMARY
# ============================================================


class LandTotal(BaseModel):
    """Area total for one unit. Units are never summed together."""

    unit: str
    total_area: float


# ============================================================
# DASHBOARD RESPONSE
# ============================================================


class DashboardResponse(BaseModel):

    greeting: str

    # IANA timezone used for the greeting and the user's local date
    # (resolved from GPS coordinates only). None means unknown → the
    # client renders a neutral greeting and no date.
    timezone: str | None = None

    farmer: FarmerCard

    farm: FarmCard | None = None

    # Portfolio summary across every farm owned by the farmer.
    farm_count: int = 0
    land_totals: list[LandTotal] = []
    active_crop_count: int = 0

    active_crop: CropCard | None = None

    weather: WeatherCard

    advisor: AdvisorCard

    stats: DashboardStats

    activities: list[ActivityItem]

    ask_fm: AskFMCard