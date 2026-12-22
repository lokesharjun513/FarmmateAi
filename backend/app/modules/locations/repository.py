"""Local government-data index for PIN code lookups.

Reads from the ``pincode_locations`` table, which is populated by
``scripts/seed_lgd_pincodes.py`` from the official LGD Villages with
PIN Codes dataset (data.gov.in, GODL license).

When the table exists and contains a match, the LGD record is
authoritative for the administrative names (state / district / mandal /
village).  The LGD dataset has no coordinates, so ``location`` is left
``None`` — callers that need coordinates use the Nominatim fallback.

If the table is missing (migration not applied) or the DB is
unreachable, the repository returns ``None`` so the service falls back
to Nominatim rather than failing the request.
"""

from __future__ import annotations

import logging
import re

from sqlalchemy import func
from sqlalchemy.exc import DBAPIError

from app.database.session import SessionLocal
from app.modules.locations.models import PincodeLocation
from app.modules.locations.schemas import PincodeLookupResponse

logger = logging.getLogger(__name__)

LGD_SOURCE = "LGD Villages with PIN Codes (data.gov.in)"
LGD_ATTRIBUTION = "© Directorate of Census Operations, Government of India (GODL)"


class PincodeRepository:
    """Query-helper for the local LGD pincode index."""

    def lookup_pin_code(self, pin_code: str) -> PincodeLookupResponse | None:
        """Return the LGD row for a PIN code, or None when unavailable."""
        try:
            session = SessionLocal()
            try:
                row = (
                    session.query(PincodeLocation)
                    .filter(PincodeLocation.pin_code == pin_code)
                    .order_by(PincodeLocation.village)
                    .first()
                )
            finally:
                session.close()
        except DBAPIError:
            # pincode_locations not migrated/created yet — local index
            # is unavailable; let the caller fall back to Nominatim.
            logger.debug("pincode_locations unavailable: %s", pin_code)
            return None

        if row is None:
            return None

        return PincodeLookupResponse(
            pin_code=row.pin_code,
            state=row.state,
            district=row.district,
            mandal=row.mandal,
            village=row.village,
            location=None,  # LGD dataset carries no coordinates
            source=LGD_SOURCE,
            attribution=LGD_ATTRIBUTION,
        )

    def list_pin_code_villages(
        self, pin_code: str
    ) -> list[PincodeLookupResponse] | None:
        """Return every LGD village sharing a PIN code, or None when the
        local index is unavailable (fall back to Nominatim)."""
        try:
            session = SessionLocal()
            try:
                rows = (
                    session.query(PincodeLocation)
                    .filter(PincodeLocation.pin_code == pin_code)
                    .order_by(PincodeLocation.village)
                    .all()
                )
            finally:
                session.close()
        except DBAPIError:
            logger.debug("pincode_locations unavailable: %s", pin_code)
            return None

        return [
            PincodeLookupResponse(
                pin_code=row.pin_code,
                state=row.state,
                district=row.district,
                mandal=row.mandal,
                village=row.village,
                location=None,  # LGD dataset carries no coordinates
                source=LGD_SOURCE,
                attribution=LGD_ATTRIBUTION,
            )
            for row in rows
        ]

    @staticmethod
    def _normalize(value: str | None) -> str | None:
        """Case-insensitive comparable form of an administrative name."""
        if not value:
            return None
        return re.sub(r"\s+", " ", value.strip().lower())

    def find_villages(
        self,
        *,
        state: str | None = None,
        district: str | None = None,
        mandal: str | None = None,
        village: str | None = None,
    ) -> list[PincodeLookupResponse] | None:
        """Return every LGD row whose administrative names match, or None
        when the local index is unavailable (fall back to Nominatim).

        Matching is case-insensitive and tolerant of extra whitespace.
        A village can legitimately map to several PIN codes — every row
        is returned so the API can surface all options.
        """
        try:
            session = SessionLocal()
            try:
                query = session.query(PincodeLocation)

                if village:
                    query = query.filter(
                        func.lower(PincodeLocation.village)
                        == self._normalize(village)
                    )
                if mandal:
                    query = query.filter(
                        func.lower(PincodeLocation.mandal)
                        == self._normalize(mandal)
                    )
                if district:
                    query = query.filter(
                        func.lower(PincodeLocation.district)
                        == self._normalize(district)
                    )
                if state:
                    query = query.filter(
                        func.lower(PincodeLocation.state)
                        == self._normalize(state)
                    )

                rows = (
                    query.order_by(
                        PincodeLocation.village,
                        PincodeLocation.pin_code,
                    )
                    .all()
                )
            finally:
                session.close()
        except DBAPIError:
            logger.debug("pincode_locations unavailable: admin match")
            return None

        return [
            PincodeLookupResponse(
                pin_code=row.pin_code,
                state=row.state,
                district=row.district,
                mandal=row.mandal,
                village=row.village,
                location=None,  # LGD dataset carries no coordinates
                source=LGD_SOURCE,
                attribution=LGD_ATTRIBUTION,
            )
            for row in rows
        ]
