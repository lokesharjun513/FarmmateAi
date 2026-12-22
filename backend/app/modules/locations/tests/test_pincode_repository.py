"""Unit tests for app.modules.locations.repository.PincodeRepository."""

from __future__ import annotations

from unittest.mock import MagicMock, patch

import pytest

from app.modules.locations.repository import LGD_ATTRIBUTION, LGD_SOURCE, PincodeRepository
from app.modules.locations.schemas import PincodeLookupResponse


class TestPincodeRepositoryLookup:
    """PincodeRepository.lookup_pin_code(...) — synchronous, no network."""

    def test_returns_pincode_lookup_response_when_row_found(self):
        repo = PincodeRepository()
        mock_row = MagicMock()
        mock_row.pin_code = "524308"
        mock_row.state = "Andhra Pradesh"
        mock_row.district = "Sri Potti Sriramulu Nellore"
        mock_row.mandal = "Atmakur"
        mock_row.village = "Vasili"

        mock_session = MagicMock()
        mock_query = MagicMock()
        mock_query.filter.return_value = mock_query
        mock_query.order_by.return_value = mock_query
        mock_query.first.return_value = mock_row
        mock_session.query.return_value = mock_query

        with patch("app.modules.locations.repository.SessionLocal", return_value=mock_session):
            result = repo.lookup_pin_code("524308")

        assert result is not None
        assert isinstance(result, PincodeLookupResponse)
        assert result.pin_code == "524308"
        assert result.state == "Andhra Pradesh"
        assert result.district == "Sri Potti Sriramulu Nellore"
        assert result.mandal == "Atmakur"
        assert result.village == "Vasili"
        assert result.location is None  # LGD has no coordinates
        assert result.source == LGD_SOURCE
        assert result.attribution == LGD_ATTRIBUTION

    def test_returns_none_when_no_row_found(self):
        repo = PincodeRepository()

        mock_session = MagicMock()
        mock_query = MagicMock()
        mock_query.filter.return_value = mock_query
        mock_query.order_by.return_value = mock_query
        mock_query.first.return_value = None
        mock_session.query.return_value = mock_query

        with patch("app.modules.locations.repository.SessionLocal", return_value=mock_session):
            result = repo.lookup_pin_code("999999")

        assert result is None

    def test_returns_none_when_database_unavailable(self):
        """When the pincode_locations table does not exist yet (migration
        not applied) or the DB is otherwise unreachable, the repository
        must not raise — it degrades gracefully so the service falls back
        to Nominatim.
        """
        from sqlalchemy.exc import OperationalError

        repo = PincodeRepository()

        with patch("app.modules.locations.repository.SessionLocal") as mock_session_local:
            mock_session_local.side_effect = OperationalError(
                "connection", None, "relation 'pincode_locations' does not exist"
            )
            result = repo.lookup_pin_code("524308")

        assert result is None

    def test_returns_none_on_unexpected_db_error(self):
        from sqlalchemy.exc import DBAPIError

        repo = PincodeRepository()

        with patch("app.modules.locations.repository.SessionLocal") as mock_session_local:
            mock_session_local.side_effect = DBAPIError("boom", None, None)
            result = repo.lookup_pin_code("524308")

        assert result is None


class TestPincodeRepositoryFindVillages:
    """PincodeRepository.find_villages(...) — admin-address → LGD rows."""

    def _row(self, village: str, pin: str = "524308"):
        row = MagicMock()
        row.pin_code = pin
        row.state = "Andhra Pradesh"
        row.district = "Sri Potti Sriramulu Nellore"
        row.mandal = "Atmakur"
        row.village = village
        return row

    def test_returns_all_matching_rows_including_multiple_pins(self):
        """A village with several PIN codes returns every row."""
        repo = PincodeRepository()
        vasili_308 = self._row("Vasili", "524308")
        vasili_322 = self._row("Vasili", "524322")
        pamuru = self._row("Pamuru")

        mock_session = MagicMock()
        mock_query = MagicMock()
        mock_query.filter.return_value = mock_query
        mock_query.order_by.return_value = mock_query
        mock_query.all.return_value = [vasili_308, vasili_322, pamuru]
        mock_session.query.return_value = mock_query

        with patch("app.modules.locations.repository.SessionLocal", return_value=mock_session):
            result = repo.find_villages(
                state="Andhra Pradesh",
                district="Sri Potti Sriramulu Nellore",
                mandal="Atmakur",
                village="Vasili",
            )

        assert result is not None
        assert len(result) == 3
        pins = {row.pin_code for row in result}
        assert pins == {"524308", "524322"}
        assert all(isinstance(row, PincodeLookupResponse) for row in result)
        assert all(row.source == LGD_SOURCE for row in result)
        # Village filter was applied against the normalized name.
        assert mock_query.filter.called

    def test_returns_empty_list_when_no_row_matches(self):
        repo = PincodeRepository()

        mock_session = MagicMock()
        mock_query = MagicMock()
        mock_query.filter.return_value = mock_query
        mock_query.order_by.return_value = mock_query
        mock_query.all.return_value = []
        mock_session.query.return_value = mock_query

        with patch("app.modules.locations.repository.SessionLocal", return_value=mock_session):
            result = repo.find_villages(village="Nonexistent")

        assert result == []

    def test_returns_none_when_database_unavailable(self):
        from sqlalchemy.exc import OperationalError

        repo = PincodeRepository()

        with patch("app.modules.locations.repository.SessionLocal") as mock_session_local:
            mock_session_local.side_effect = OperationalError(
                "connection", None, "relation 'pincode_locations' does not exist"
            )
            result = repo.find_villages(village="Vasili")

        assert result is None

    def test_returns_all_rows_when_only_village_given(self):
        """A village-only query still filters — no empty filter requirement."""
        repo = PincodeRepository()

        mock_session = MagicMock()
        mock_query = MagicMock()
        mock_query.filter.return_value = mock_query
        mock_query.order_by.return_value = mock_query
        mock_query.all.return_value = [self._row("Vasili")]
        mock_session.query.return_value = mock_query

        with patch("app.modules.locations.repository.SessionLocal", return_value=mock_session):
            result = repo.find_villages(village="Vasili")

        assert result is not None
        assert len(result) == 1
        assert result[0].village == "Vasili"
