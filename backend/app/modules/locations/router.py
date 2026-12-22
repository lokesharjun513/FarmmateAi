"""
Location resolution endpoints.

Provides three lookup modes:

  GET /api/v1/locations/pincode/{pin_code}
      Resolve a six-digit Indian PIN code → state / district /
      mandal / village / coordinates.

  GET /api/v1/locations/reverse
      Resolve GPS coordinates → address components + PIN code
      (if available from the geocoder).

  GET /api/v1/locations/search
      Free-text village or subdivision search across India,
      returning a ranked list of matches.
"""

import logging

import httpx

from fastapi import APIRouter, HTTPException, Query

from app.shared.responses import ApiResponse

logger = logging.getLogger(__name__)

from .schemas import (
    AdminMatchResponse,
    LocationSearchResponse,
    PincodeLookupResponse,
    PincodeVillagesResponse,
    ReverseGeocodeResponse,
)
from .service import LocationsService

router = APIRouter(prefix="/locations", tags=["locations"])

# Shared service instance — the service holds its own in-memory
# TTL cache and request deduplication state. The memoized value lives
# in _locations_service (NOT _service) so the factory function name
# cannot shadow it.
_locations_service: LocationsService | None = None


def _service() -> LocationsService:
    global _locations_service  # noqa: PLW0603
    if _locations_service is None:
        _locations_service = LocationsService()
    return _locations_service


# ============================================================
# PIN CODE LOOKUP
# ============================================================


@router.get(
    "/pincode/{pin_code}",
    response_model=ApiResponse[PincodeLookupResponse],
    summary="Resolve PIN code to address",
    description=(
        "Returns the administrative hierarchy (state, district, mandal, "
        "village) and centroid coordinates for a six-digit Indian PIN code. "
        "Powered by OpenStreetMap Nominatim; results are cached for 30 minutes."
    ),
)
async def get_pincode_details(
    pin_code: str,
) -> ApiResponse[PincodeLookupResponse]:
    """Look up address components for a six-digit Indian PIN code."""
    if not pin_code.isdigit():
        raise HTTPException(
            status_code=400,
            detail="PIN code must contain only digits",
        )
    if len(pin_code) != 6:
        raise HTTPException(
            status_code=400,
            detail="PIN code must be exactly six digits",
        )
    if pin_code.startswith("0"):
        raise HTTPException(
            status_code=400,
            detail="PIN code may not start with 0",
        )

    try:
        result = await _service().pincode_lookup(pin_code)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("pincode lookup failed for %s", pin_code)
        raise HTTPException(
            status_code=502,
            detail="Location service unavailable — please retry",
        ) from exc

    if result is None:
        raise HTTPException(
            status_code=404,
            detail=(
                f"No address found for PIN code {pin_code}. "
                "Check that the PIN code is correct."
            ),
        )

    return ApiResponse(
        success=True,
        message=f"Address details for PIN code {pin_code}.",
        data=result,
    )


# ============================================================
# PIN CODE VILLAGES
# ============================================================


@router.get(
    "/pincode/{pin_code}/villages",
    response_model=ApiResponse[PincodeVillagesResponse],
    summary="List all villages sharing a PIN code",
    description=(
        "Returns every village (with its mandal / district / state) that "
        "shares a six-digit Indian PIN code. Use this endpoint when a PIN "
        "code is ambiguous — never auto-select a single village from it. "
        "Backed by the LGD government index; falls back to Nominatim."
    ),
)
async def get_pincode_villages(
    pin_code: str,
) -> ApiResponse[PincodeVillagesResponse]:
    """List all villages sharing a six-digit Indian PIN code."""
    if not pin_code.isdigit():
        raise HTTPException(
            status_code=400,
            detail="PIN code must contain only digits",
        )
    if len(pin_code) != 6:
        raise HTTPException(
            status_code=400,
            detail="PIN code must be exactly six digits",
        )
    if pin_code.startswith("0"):
        raise HTTPException(
            status_code=400,
            detail="PIN code may not start with 0",
        )

    try:
        result = await _service().pincode_villages(pin_code)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("pincode villages lookup failed for %s", pin_code)
        raise HTTPException(
            status_code=502,
            detail="Location service unavailable — please retry",
        ) from exc

    return ApiResponse(
        success=True,
        message=f"Villages for PIN code {pin_code}.",
        data=result,
    )


# ============================================================
# ADMIN MATCH (LGD INDEX)
# ============================================================


@router.get(
    "/admin-match",
    response_model=ApiResponse[AdminMatchResponse],
    summary="Match an administrative address against the LGD index",
    description=(
        "Returns every LGD row whose state / district / mandal / village "
        "match the supplied components (case-insensitive). A village can "
        "legitimately map to several PIN codes — all rows are returned. "
        "Use this to align reverse-geocoded addresses with the "
        "authoritative government index."
    ),
)
async def admin_match(
    state: str | None = Query(
        None,
        max_length=100,
        description="State or union territory name",
    ),
    district: str | None = Query(
        None,
        max_length=100,
        description="District name",
    ),
    mandal: str | None = Query(
        None,
        max_length=100,
        description="Mandal / taluk / subdistrict name",
    ),
    village: str | None = Query(
        None,
        max_length=200,
        description="Village or town name",
    ),
) -> ApiResponse[AdminMatchResponse]:
    """Match an administrative address against the authoritative LGD index."""
    if not any([state, district, mandal, village]):
        raise HTTPException(
            status_code=400,
            detail="At least one of state, district, mandal or village is required",
        )

    try:
        matches = await _service().admin_match(
            state=state,
            district=district,
            mandal=mandal,
            village=village,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("admin match failed")
        raise HTTPException(
            status_code=502,
            detail="Location service unavailable — please retry",
        ) from exc

    return ApiResponse(
        success=True,
        message=f"Found {len(matches)} LGD match(es).",
        data=AdminMatchResponse(matches=matches, total=len(matches)),
    )


# ============================================================
# REVERSE GEOCODING
# ============================================================


@router.get(
    "/reverse",
    response_model=ApiResponse[ReverseGeocodeResponse],
    summary="Reverse geocode coordinates to address",
    description=(
        "Resolve a latitude/longitude pair to its administrative address "
        "components including PIN code (where available from Nominatim). "
        "Results are cached for 30 minutes."
    ),
)
async def reverse_geocode(
    latitude: float = Query(
        ...,
        ge=-90.0,
        le=90.0,
        description="Latitude in decimal degrees",
    ),
    longitude: float = Query(
        ...,
        ge=-180.0,
        le=180.0,
        description="Longitude in decimal degrees",
    ),
) -> ApiResponse[ReverseGeocodeResponse]:
    """Resolve GPS coordinates to an address."""
    try:
        result = await _service().reverse_geocode(latitude, longitude)
    except httpx.HTTPError as exc:  # type: ignore[name-defined] # noqa: F821
        raise HTTPException(
            status_code=502,
            detail="Geocoding service unavailable — please retry",
        ) from exc

    return ApiResponse(
        success=True,
        message=f"Address for coordinates ({latitude}, {longitude}).",
        data=result,
    )


# ============================================================
# SEARCH
# ============================================================


@router.get(
    "/search",
    response_model=ApiResponse[LocationSearchResponse],
    summary="Search for a village or subdivision",
    description=(
        "Free-text search across Indian villages, towns and subdistricts. "
        "Returns up to 10 ranked results. Minimum query length: 3 characters. "
        "Results are cached for 30 minutes."
    ),
)
async def search_locations(
    q: str = Query(
        ...,
        min_length=3,
        max_length=200,
        description="Search query (village or subdivision name)",
    ),
    limit: int = Query(
        default=10,
        ge=1,
        le=50,
        description="Maximum number of results to return",
    ),
) -> ApiResponse[LocationSearchResponse]:
    """Search for villages or subdivisions by name."""
    try:
        result = await _service().search(q, limit=limit)
    except httpx.HTTPError as exc:  # type: ignore[name-defined] # noqa: F821
        raise HTTPException(
            status_code=502,
            detail="Search service unavailable — please retry",
        ) from exc

    return ApiResponse(
        success=True,
        message=f"Found {result.total} result(s) for query '{q}'.",
        data=result,
    )
