from datetime import date
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


# ============================================================
# CROP RECOMMENDATION REQUEST
# ============================================================


class CropRecommendationRequest(BaseModel):
    """
    Request an AI-based crop recommendation for a farm.

    The backend uses farm_id to load the farm's conditions.

    sowing_date is the farmer's planned sowing date (optional).
    When provided, the AI must recommend crops for that exact
    sowing window instead of guessing its own date.
    """

    farm_id: UUID

    sowing_date: date | None = None


# ============================================================
# RECOMMENDED CROP
# ============================================================


class RecommendedCrop(BaseModel):

    crop_name: str = Field(
        ...,
        min_length=1,
        max_length=100,
    )

    confidence: int = Field(
        ...,
        ge=0,
        le=100,
    )

    reason: str = Field(
        ...,
        min_length=1,
        max_length=1000,
    )

    season: str | None = Field(
        default=None,
        max_length=20,
    )


# ============================================================
# CROP RECOMMENDATION RESPONSE
# ============================================================


class CropRecommendationResponse(BaseModel):

    model_config = ConfigDict(
        from_attributes=True,
    )

    farm_id: UUID

    recommended_sowing_date: date | None = None

    recommended_crops: list[RecommendedCrop] = Field(
        ...,
        min_length=1,
    )