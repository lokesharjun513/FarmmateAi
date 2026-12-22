"""Pydantic schemas for location endpoints."""

from pydantic import BaseModel, Field


class _GeoPoint(BaseModel):
    latitude: float
    longitude: float


class PincodeLookupResponse(BaseModel):
    """Address components resolved from a PIN code."""

    pin_code: str = Field(
        description="Six-digit Indian postal code that was looked up",
        examples=["524308"],
    )
    state: str | None = Field(
        default=None,
        description="Indian state or union territory",
        examples=["Andhra Pradesh"],
    )
    district: str | None = Field(
        default=None,
        description="District within the state",
        examples=["Sri Potti Sriramulu Nellore"],
    )
    mandal: str | None = Field(
        default=None,
        description="Mandal / taluk / subdistrict",
        examples=["Atmakur"],
    )
    village: str | None = Field(
        default=None,
        description="Village or town name",
        examples=["Vasili"],
    )
    location: _GeoPoint | None = Field(
        default=None,
        description="Centroid coordinates of the PIN code area",
    )
    source: str = Field(
        description="Source of the data (e.g. OpenStreetMap Nominatim)",
        examples=["OpenStreetMap Nominatim"],
    )
    attribution: str = Field(
        description="Attribution required by the data provider",
        examples=["© OpenStreetMap contributors"],
    )


class ReverseGeocodeResponse(BaseModel):
    """Address resolved from GPS coordinates."""

    latitude: float
    longitude: float
    state: str | None = Field(default=None, examples=["Andhra Pradesh"])
    district: str | None = Field(default=None, examples=["Sri Potti Sriramulu Nellore"])
    mandal: str | None = Field(default=None, examples=["Atmakur"])
    village: str | None = Field(default=None, examples=["Vasili"])
    pin_code: str | None = Field(
        default=None,
        description="PIN code, if returned by the geocoder",
        examples=["524308"],
    )
    location_name: str = Field(
        description="Human-readable location string",
        examples=["Vasili, Sri Potti Sriramulu Nellore, Andhra Pradesh"],
    )
    source: str = Field(
        description="Source of the geocoding data",
        examples=["OpenStreetMap Nominatim"],
    )
    attribution: str = Field(
        description="Attribution required by the data provider",
        examples=["© OpenStreetMap contributors"],
    )


class LocationSearchResponse(BaseModel):
    """Village/subdivision search results."""

    query: str = Field(
        description="Search query used",
        examples=["Atmakur"],
    )
    results: list[PincodeLookupResponse] = Field(
        default_factory=list,
        description="Matched locations, ordered by relevance",
    )
    total: int = Field(
        description="Number of matches returned",
        default=0,
        examples=[1],
    )


class PincodeVillagesResponse(BaseModel):
    """List of villages sharing a PIN code."""

    pin_code: str = Field(
        description="Six-digit Indian postal code",
        examples=["524308"],
    )
    villages: list[PincodeLookupResponse] = Field(
        default_factory=list,
        description="Villages matched to this PIN code",
    )


class AdminMatchResponse(BaseModel):
    """LGD rows matching an administrative address."""

    matches: list[PincodeLookupResponse] = Field(
        default_factory=list,
        description="Every LGD row matching the supplied address parts",
    )
    total: int = Field(
        default=0,
        description="Number of matching rows",
    )
