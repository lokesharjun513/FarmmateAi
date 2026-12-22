from uuid import UUID

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    field_validator,
)

from app.shared.constants import (
    LAND_UNIT_ACRES,
    SUPPORTED_LAND_UNITS,
)


def _normalize_land_unit(value: str) -> str:
    text = value.strip()

    for unit in SUPPORTED_LAND_UNITS:
        if text.lower() == unit.lower():
            return unit

    raise ValueError(
        "Land unit must be one of: " + ", ".join(SUPPORTED_LAND_UNITS) + ".",
    )


# ============================================================
# FARM CREATE
# ============================================================


class FarmCreateRequest(BaseModel):

    farm_name: str = Field(
        ...,
        min_length=2,
        max_length=100,
    )

    state: str = Field(
        ...,
        min_length=2,
        max_length=100,
    )

    district: str = Field(
        ...,
        min_length=2,
        max_length=100,
    )

    mandal: str = Field(
        ...,
        min_length=2,
        max_length=100,
    )

    village: str = Field(
        ...,
        min_length=2,
        max_length=100,
    )

    pin_code: str | None = Field(
        default=None,
        min_length=6,
        max_length=6,
    )

    latitude: float | None = Field(
        default=None,
        ge=-90,
        le=90,
    )

    longitude: float | None = Field(
        default=None,
        ge=-180,
        le=180,
    )

    land_area: float = Field(
        ...,
        gt=0,
        allow_inf_nan=False,
    )

    land_unit: str = Field(
        default=LAND_UNIT_ACRES,
        min_length=1,
        max_length=20,
    )

    # Client-generated idempotency key for farm creation. A retry after
    # a lost response returns the already-created farm instead of
    # creating a duplicate. Farm name is never used as identity.
    client_request_id: str | None = Field(
        default=None,
        max_length=64,
    )

    soil_type: str | None = Field(
        default=None,
        min_length=1,
        max_length=50,
    )

    water_source: str | None = Field(
        default=None,
        min_length=1,
        max_length=50,
    )

    water_availability: str | None = Field(
        default=None,
        min_length=1,
        max_length=20,
    )

    irrigation_method: str | None = Field(
        default=None,
        min_length=1,
        max_length=30,
    )

    is_primary: bool = False

    @field_validator(
        "farm_name",
        "state",
        "district",
        "mandal",
        "village",
        "land_unit",
        "soil_type",
        "water_source",
        "water_availability",
        "irrigation_method",
    )
    @classmethod
    def strip_string_fields(
        cls,
        value: str | None,
    ) -> str | None:

        if value is None:
            return None

        value = value.strip()

        if not value:
            raise ValueError(
                "String value cannot be empty.",
            )

        return value

    @field_validator("pin_code")
    @classmethod
    def validate_pin_code(
        cls,
        value: str | None,
    ) -> str | None:

        if value is None:
            return None

        value = value.strip()

        if not value:
            return None

        if len(value) != 6 or not value.isdigit() or value.startswith("0"):
            raise ValueError(
                "PIN code must be exactly six digits and not start with 0.",
            )

        return value

    @field_validator("land_unit")
    @classmethod
    def validate_land_unit(
        cls,
        value: str,
    ) -> str:
        return _normalize_land_unit(value)

    @field_validator("client_request_id")
    @classmethod
    def validate_client_request_id(
        cls,
        value: str | None,
    ) -> str | None:
        if value is None:
            return None

        value = value.strip()

        return value or None


# ============================================================
# FARM UPDATE
# ============================================================


class FarmUpdateRequest(BaseModel):

    farm_name: str | None = Field(
        default=None,
        min_length=2,
        max_length=100,
    )

    state: str | None = Field(
        default=None,
        min_length=2,
        max_length=100,
    )

    district: str | None = Field(
        default=None,
        min_length=2,
        max_length=100,
    )

    mandal: str | None = Field(
        default=None,
        min_length=2,
        max_length=100,
    )

    village: str | None = Field(
        default=None,
        min_length=2,
        max_length=100,
    )

    pin_code: str | None = Field(
        default=None,
        min_length=6,
        max_length=6,
    )

    latitude: float | None = Field(
        default=None,
        ge=-90,
        le=90,
    )

    longitude: float | None = Field(
        default=None,
        ge=-180,
        le=180,
    )

    land_area: float | None = Field(
        default=None,
        gt=0,
        allow_inf_nan=False,
    )

    land_unit: str | None = Field(
        default=None,
        min_length=1,
        max_length=20,
    )

    soil_type: str | None = Field(
        default=None,
        min_length=1,
        max_length=50,
    )

    water_source: str | None = Field(
        default=None,
        min_length=1,
        max_length=50,
    )

    water_availability: str | None = Field(
        default=None,
        min_length=1,
        max_length=20,
    )

    irrigation_method: str | None = Field(
        default=None,
        min_length=1,
        max_length=30,
    )

    is_primary: bool | None = None

    @field_validator(
        "farm_name",
        "state",
        "district",
        "mandal",
        "village",
        "land_unit",
        "soil_type",
        "water_source",
        "water_availability",
        "irrigation_method",
    )
    @classmethod
    def strip_string_fields(
        cls,
        value: str | None,
    ) -> str | None:

        if value is None:
            return None

        value = value.strip()

        if not value:
            raise ValueError(
                "String value cannot be empty.",
            )

        return value

    @field_validator("pin_code")
    @classmethod
    def validate_pin_code(
        cls,
        value: str | None,
    ) -> str | None:

        if value is None:
            return None

        value = value.strip()

        if not value:
            return None

        if len(value) != 6 or not value.isdigit() or value.startswith("0"):
            raise ValueError(
                "PIN code must be exactly six digits and not start with 0.",
            )

        return value

    @field_validator("land_unit")
    @classmethod
    def validate_land_unit(
        cls,
        value: str | None,
    ) -> str | None:
        if value is None:
            return None

        return _normalize_land_unit(value)


# ============================================================
# FARM DELETION PREVIEW
# ============================================================
#
# Shown to the farmer BEFORE confirming a farm deletion so
# they can see exactly what will be removed.
# ============================================================


class FarmDeletionPreviewResponse(BaseModel):

    model_config = ConfigDict(
        from_attributes=True,
    )

    farm_id: UUID

    farm_name: str

    crop_seasons: int

    activities: int

    crop_stages: int = 0

    scheduled_jobs: int = 0

    scheduled_job_executions: int = 0

    notification_outbox: int = 0


# ============================================================
# FARM RESPONSE
# ============================================================


class FarmResponse(BaseModel):

    model_config = ConfigDict(
        from_attributes=True,
    )

    id: UUID

    farmer_id: UUID

    farm_name: str

    state: str
    district: str
    mandal: str
    village: str

    pin_code: str | None

    latitude: float | None
    longitude: float | None

    # IANA timezone identifier resolved server-side from the
    # farm coordinates (e.g., 'Asia/Kolkata'). Optional for
    # backward compatibility with existing farms and clients.
    timezone: str | None = None

    land_area: float

    land_unit: str

    soil_type: str | None

    water_source: str | None

    water_availability: str | None

    irrigation_method: str | None

    is_primary: bool