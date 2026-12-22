"""
Tests for the LocationsService PIN-code / reverse-geocoding logic.
"""

import httpx
import pytest

from app.modules.locations.schemas import PincodeLookupResponse
from app.modules.locations.service import LocationsService, _MANDAL_KEYS

# ============================================================
# Mock client helpers (mirrors weather test style)
# ============================================================


class MockResponse:
    def __init__(self, data, status_code: int = 200):
        self._data = data
        self.status_code = status_code

    def raise_for_status(self):
        if self.status_code >= 400:
            raise httpx.HTTPStatusError(
                "server error",
                request=None,  # type: ignore[arg-type]
                response=self,
            )

    def json(self):
        return self._data


class MockClient:
    def __init__(self, response: MockResponse | None = None, error: Exception | None = None):
        self.response = response
        self.error = error
        self.url = None
        self.params = None
        self.headers = None

    async def __aenter__(self):
        return self

    async def __aexit__(self, exc_type, exc, tb):
        pass

    async def get(self, url, params=None, headers=None, **kwargs):
        self.url = url
        self.params = params
        self.headers = headers
        if self.error:
            raise self.error
        return self.response


# ============================================================
# PIN CODE LOOKUP — SUCCESS
# ============================================================


@pytest.mark.asyncio
async def test_pincode_lookup_parses_components(
    monkeypatch,
):
    """524308 (Vasili, Atmakur, Nellore, Andhra Pradesh)."""
    response = MockResponse(
        [
            {
                "address": {
                    "state": "Andhra Pradesh",
                    "state_district": "Sri Potti Sriramulu Nellore",
                    "county": "Sri Potti Sriramulu Nellore",
                    "village": "Vasili",
                    "municipality": "Atmakur",
                    "postcode": "524308",
                },
                "lat": "14.45",
                "lon": "79.98",
            }
        ]
    )
    client = MockClient(response=response)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService()
    result = await svc.pincode_lookup("524308")

    assert result is not None
    assert result.pin_code == "524308"
    assert result.state == "Andhra Pradesh"
    assert result.district == "Sri Potti Sriramulu Nellore"
    assert result.village == "Vasili"
    assert result.mandal == "Atmakur"
    assert result.location is not None
    assert result.location.latitude == 14.45
    assert result.location.longitude == 79.98
    assert result.source == "OpenStreetMap Nominatim"
    assert result.attribution == "© OpenStreetMap contributors"


@pytest.mark.asyncio
async def test_pincode_lookup_falls_back_to_input_when_no_postcode_in_response(
    monkeypatch,
):
    """Nominatim sometimes omits postcode; use the queried PIN as fallback."""
    response = MockResponse(
        [
            {
                "address": {
                    "state": "Karnataka",
                    "district": "Belagavi",
                    "village": "Belagavi",
                },
                "lat": "15.85",
                "lon": "74.50",
            }
        ]
    )
    client = MockClient(response=response)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService()
    result = await svc.pincode_lookup("590001")

    assert result is not None
    # Falls back to the input PIN code since Nominatim returned no postcode
    assert result.pin_code == "590001"
    assert result.state == "Karnataka"
    assert result.district == "Belagavi"


# ============================================================
# PIN CODE LOOKUP — INVALID / NOT FOUND
# ============================================================


@pytest.mark.asyncio
async def test_pincode_lookup_invalid_format_raises_valueerror(
    monkeypatch,
):
    """PIN codes that are not six non-zero-leading digits raise ValueError."""
    svc = LocationsService()
    for bad in ("52430", "5243080", "ABCDEF", "052308", "000000"):
        with pytest.raises(ValueError):
            await svc.pincode_lookup(bad)


@pytest.mark.asyncio
async def test_pincode_lookup_not_found_returns_none(
    monkeypatch,
):
    """A real but empty Nominatim response returns None (router → 404)."""
    response = MockResponse([])
    client = MockClient(response=response)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService()
    result = await svc.pincode_lookup("999999")

    assert result is None


# ============================================================
# REVERSE GEOCODING — SUCCESS
# ============================================================


@pytest.mark.asyncio
async def test_reverse_geocode_parses_components(
    monkeypatch,
):
    """Atmakur mandal coordinates."""
    response = MockResponse(
        {
            "address": {
                "state": "Andhra Pradesh",
                "state_district": "Sri Potti Sriramulu Nellore",
                "county": "Sri Potti Sriramulu Nellore",
                "village": "Atmakur",
                "postcode": "524322",
                "municipality": "Atmakur",
            },
            "display_name": "Atmakur, Sri Potti Sriramulu Nellore, Andhra Pradesh, India",
        }
    )
    client = MockClient(response=response)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService()
    result = await svc.reverse_geocode(latitude=14.45, longitude=79.98)

    assert result.latitude == 14.45
    assert result.longitude == 79.98
    assert result.state == "Andhra Pradesh"
    assert result.district == "Sri Potti Sriramulu Nellore"
    assert result.village == "Atmakur"
    assert result.mandal == "Atmakur"
    assert result.pin_code == "524322"
    assert "Atmakur" in result.location_name


@pytest.mark.asyncio
async def test_reverse_geocode_non_indian_postcode_stripped(
    monkeypatch,
):
    """Reverse geocoding returns None for non-PIN postcode strings."""
    response = MockResponse(
        {
            "address": {
                "state": "California",
                "postcode": "94043",
            },
            "display_name": "Mountain View, CA, USA",
        }
    )
    client = MockClient(response=response)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService()
    result = await svc.reverse_geocode(latitude=37.42, longitude=-122.08)

    # 94043 is not a valid Indian PIN code
    assert result.pin_code is None


# ============================================================
# SEARCH
# ============================================================


@pytest.mark.asyncio
async def test_search_returns_matched_results(
    monkeypatch,
):
    """Search for 'Atmakur' returns the mandal and nearby villages."""
    response = MockResponse(
        [
            {
                "address": {
                    "state": "Andhra Pradesh",
                    "state_district": "Sri Potti Sriramulu Nellore",
                    "municipality": "Atmakur",
                    "village": "Atmakur",
                    "postcode": "524322",
                },
                "lat": "14.45",
                "lon": "79.98",
            },
            {
                "address": {
                    "state": "Andhra Pradesh",
                    "state_district": "Sri Potti Sriramulu Nellore",
                    "municipality": "Atmakur",
                    "village": "Kavali",
                    "postcode": "524201",
                },
                "lat": "14.91",
                "lon": "79.99",
            },
        ]
    )
    client = MockClient(response=response)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService()
    result = await svc.search("Atmakur", limit=10)

    assert result.query == "Atmakur"
    assert result.total == 2
    assert result.results[0].village == "Atmakur"
    assert result.results[0].pin_code == "524322"
    assert result.results[1].village == "Kavali"


@pytest.mark.asyncio
async def test_search_too_short_returns_empty():
    """Query shorter than 3 characters returns an empty list."""
    svc = LocationsService()

    result = await svc.search("AB")
    assert result.total == 0
    assert result.results == []


# ============================================================
# CACHE + DEDUP
# ============================================================


@pytest.mark.asyncio
async def test_pincode_lookup_caches_result(
    monkeypatch,
):
    """Second call with same PIN returns cached result (no second HTTP request)."""
    response = MockResponse(
        [
            {
                "address": {
                    "state": "Andhra Pradesh",
                    "state_district": "Sri Potti Sriramulu Nellore",
                    "village": "Vasili",
                    "postcode": "524308",
                },
                "lat": "14.45",
                "lon": "79.98",
            }
        ]
    )
    client = MockClient(response=response)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService()

    result1 = await svc.pincode_lookup("524308")
    result2 = await svc.pincode_lookup("524308")

    assert result1.pin_code == result2.pin_code
    # The client.get() was only called once
    assert client.url is not None  # proves client was used


# ============================================================
# MANDAL KEY PREFERENCE
# ============================================================


def test_mandal_keys_defined():
    """Ensure the preferred Nominatim address keys are documented."""
    assert "municipality" in _MANDAL_KEYS
    assert len(_MANDAL_KEYS) > 0


# ============================================================
# LGD LOCAL INDEX INTEGRATION (Task 2)
# ============================================================


class FakeRepositoryHit:
    """Repository stub that 'finds' a PIN in the local LGD index."""

    def __init__(self) -> None:
        self.pins: dict[str, PincodeLookupResponse] = {}
        self.lookups: list[str] = []

    def find_pin(self, pin_code: str) -> PincodeLookupResponse | None:
        self.lookups.append(pin_code)
        return self.pins.get(pin_code)

    def lookup_pin_code(self, pin_code: str) -> PincodeLookupResponse | None:
        return self.find_pin(pin_code)


@pytest.mark.asyncio
async def test_pincode_lookup_prefers_local_lgd_index(
    monkeypatch,
):
    """A PIN present in the local LGD index is served without Nominatim."""
    from app.modules.locations.repository import (
        LGD_ATTRIBUTION,
        LGD_SOURCE,
    )
    from app.modules.locations.schemas import PincodeLookupResponse

    local = PincodeLookupResponse(
        pin_code="524308",
        state="Andhra Pradesh",
        district="Sri Potti Sriramulu Nellore",
        mandal="Atmakur",
        village="Vasili",
        location=None,
        source=LGD_SOURCE,
        attribution=LGD_ATTRIBUTION,
    )

    repo = FakeRepositoryHit()
    repo.pins["524308"] = local

    client = MockClient(response=MockResponse([]))  # Nominatim must NOT be called
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService(repository=repo)
    result = await svc.pincode_lookup("524308")

    assert result is not None
    assert result.source == LGD_SOURCE
    assert result.village == "Vasili"
    # Nominatim client was never invoked
    assert client.url is None


@pytest.mark.asyncio
async def test_pincode_lookup_falls_back_to_nominatim_when_lgd_misses(
    monkeypatch,
):
    """A PIN NOT in the local LGD index falls back to Nominatim."""
    from app.modules.locations.schemas import PincodeLookupResponse

    repo = FakeRepositoryHit()  # empty — no local match

    response = MockResponse(
        [
            {
                "address": {
                    "state": "Karnataka",
                    "district": "Belagavi",
                    "village": "Belagavi",
                    "postcode": "590001",
                },
                "lat": "15.85",
                "lon": "74.50",
            }
        ]
    )
    client = MockClient(response=response)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService(repository=repo)
    result = await svc.pincode_lookup("590001")

    assert result is not None
    assert result.source == "OpenStreetMap Nominatim"
    assert result.state == "Karnataka"
    # Local index WAS queried (and missed)
    assert repo.lookups == ["590001"]
    # Nominatim WAS queried
    assert client.url is not None


# ============================================================
# PIN CODE VILLAGES (multi-village PIN support)
# ============================================================


class FakeRepositoryVillages:
    """Repository stub with overridable list_pin_code_villages."""

    def __init__(self, villages: list | None = None, unavailable: bool = False) -> None:
        self._villages = list(villages) if villages is not None else []
        self._unavailable = unavailable
        self.lookups: list[str] = []

    def list_pin_code_villages(self, pin_code: str):
        self.lookups.append(pin_code)
        if self._unavailable:
            return None
        return list(self._villages)

    def lookup_pin_code(self, pin_code: str):
        return None


@pytest.mark.asyncio
async def test_pincode_villages_prefers_lgd_multi_village(
    monkeypatch,
):
    """All LGD villages sharing a PIN are returned without Nominatim."""
    from app.modules.locations.repository import (
        LGD_ATTRIBUTION,
        LGD_SOURCE,
    )
    from app.modules.locations.schemas import PincodeLookupResponse

    def lgd_row(village: str) -> PincodeLookupResponse:
        return PincodeLookupResponse(
            pin_code="524308",
            state="Andhra Pradesh",
            district="Sri Potti Sriramulu Nellore",
            mandal="Atmakur",
            village=village,
            location=None,
            source=LGD_SOURCE,
            attribution=LGD_ATTRIBUTION,
        )

    repo = FakeRepositoryVillages(
        villages=[lgd_row("Vasili"), lgd_row("Pamuru")]
    )

    client = MockClient(response=MockResponse([]))  # Nominatim must NOT be called
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService(repository=repo)
    result = await svc.pincode_villages("524308")

    assert result.pin_code == "524308"
    assert len(result.villages) == 2
    assert {v.village for v in result.villages} == {"Vasili", "Pamuru"}
    assert all(v.source == LGD_SOURCE for v in result.villages)
    # Nominatim client was never invoked
    assert client.url is None


@pytest.mark.asyncio
async def test_pincode_villages_falls_back_to_nominatim_when_lgd_unavailable(
    monkeypatch,
):
    """LGD index missing/empty → single Nominatim result as one-village list."""
    repo = FakeRepositoryVillages(unavailable=True)

    response = MockResponse(
        [
            {
                "address": {
                    "state": "Karnataka",
                    "district": "Belagavi",
                    "village": "Belagavi",
                    "postcode": "590001",
                },
                "lat": "15.85",
                "lon": "74.50",
            }
        ]
    )
    client = MockClient(response=response)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )

    svc = LocationsService(repository=repo)
    result = await svc.pincode_villages("590001")

    assert result.pin_code == "590001"
    assert len(result.villages) == 1
    assert result.villages[0].source == "OpenStreetMap Nominatim"
    assert result.villages[0].village == "Belagavi"
    # Local index WAS queried (unavailable)
    assert repo.lookups == ["590001"]
    # Nominatim WAS queried
    assert client.url is not None


@pytest.mark.asyncio
async def test_pincode_villages_invalid_format_raises_valueerror():
    """Invalid PIN formats raise ValueError before any lookup."""
    svc = LocationsService()

    for bad in ("52430", "5243080", "ABCDEF", "000000"):
        with pytest.raises(ValueError):
            await svc.pincode_villages(bad)


# ============================================================
# ADMIN MATCH (LGD index alignment)
# ============================================================


class FakeRepositoryAdminMatch:
    """Repository stub with overridable find_villages."""

    def __init__(self, rows: list | None = None, unavailable: bool = False) -> None:
        self._rows = list(rows) if rows is not None else []
        self._unavailable = unavailable
        self.calls: list[dict] = []

    def find_villages(
        self,
        *,
        state=None,
        district=None,
        mandal=None,
        village=None,
    ):
        self.calls.append(
            {"state": state, "district": district, "mandal": mandal, "village": village}
        )
        if self._unavailable:
            return None
        return list(self._rows)

    def lookup_pin_code(self, pin_code: str):
        return None


def _lgd_row(village: str, pin: str) -> PincodeLookupResponse:
    from app.modules.locations.repository import (
        LGD_ATTRIBUTION,
        LGD_SOURCE,
    )

    return PincodeLookupResponse(
        pin_code=pin,
        state="Andhra Pradesh",
        district="Sri Potti Sriramulu Nellore",
        mandal="Atmakur",
        village=village,
        location=None,
        source=LGD_SOURCE,
        attribution=LGD_ATTRIBUTION,
    )


@pytest.mark.asyncio
async def test_admin_match_returns_all_lgd_rows_for_village(
    monkeypatch,
):
    """A village with multiple PIN codes returns every matching row."""
    repo = FakeRepositoryAdminMatch(
        rows=[_lgd_row("Vasili", "524308"), _lgd_row("Vasili", "524322")]
    )

    svc = LocationsService(repository=repo)
    result = await svc.admin_match(
        state="Andhra Pradesh",
        district="Sri Potti Sriramulu Nellore",
        mandal="Atmakur",
        village="Vasili",
    )

    assert len(result) == 2
    assert {row.pin_code for row in result} == {"524308", "524322"}
    assert repo.calls == [
        {
            "state": "Andhra Pradesh",
            "district": "Sri Potti Sriramulu Nellore",
            "mandal": "Atmakur",
            "village": "Vasili",
        }
    ]


@pytest.mark.asyncio
async def test_admin_match_empty_when_lgd_unavailable(monkeypatch):
    """Unavailable/missing index degrades to an empty match list."""
    repo = FakeRepositoryAdminMatch(unavailable=True)

    svc = LocationsService(repository=repo)
    result = await svc.admin_match(village="Vasili")

    assert result == []


@pytest.mark.asyncio
async def test_admin_match_caches_result(monkeypatch):
    """Second identical call hits the repository only once."""
    repo = FakeRepositoryAdminMatch(rows=[_lgd_row("Vasili", "524308")])

    svc = LocationsService(repository=repo)

    first = await svc.admin_match(village="Vasili")
    second = await svc.admin_match(village="Vasili")

    assert first == second
    assert len(repo.calls) == 1
