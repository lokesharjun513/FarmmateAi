"""
PincodeLocation — locally-indexed government administrative data.

Mirrors the LGD Villages with PIN Codes dataset published by the
Directorate of Geography (NIC) on data.gov.in.

Schema mirrors the CSV columns:
  stateCode, stateNameEnglish, districtCode, districtNameEnglish,
  subdistrictCode, subdistrictNameEnglish, villageCode,
  villageNameEnglish, pincode

Alembic: alembic/versions/ creates this table (parents to mergepoint
  58f4ca2fd2a3 / d852620295ec).

Seed: run  scripts/seed_lgd_pincodes.py  after the CSV is placed at
  app/data/lgd_villages_pincodes.csv
The script uses a staging-table import: validate then swap in a single
transaction; it is idempotent but requires explicit --production.

Licensing: GODL (Open Government Data License) — attribution required;
  commercial use permitted.  Source URL:
  https://data.gov.in/resources/lgd-villages-pin-codes-date-jan-2024
"""

from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import CheckConstraint, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.database.base import Base
from app.database.constraints import PinCodeCheck


class PincodeLocation(Base):
    """
    One row per unique (village + PIN code) pair from the LGD dataset.

    The composite unique constraint on the five columns
    (state_code, district_code, subdistrict_code, village_code, pin_code)
    preserves every alternative PIN mapping for a village.  The LGD source
    contains 188 villages that map to two different PIN codes; all of those
    are now stored so the API can surface every option to the farmer.
    """

    __tablename__ = "pincode_locations"
    __table_args__ = (
        UniqueConstraint(
            "state_code",
            "district_code",
            "subdistrict_code",
            "village_code",
            "pin_code",
            name="uq_pincode_location_5key",
        ),
        CheckConstraint(
            PinCodeCheck(),
            name="ck_pincode_location_pin_code_strict",
        ),
    )

    # Standard UUID primary key (matches the pattern used by all other
    # tables in this codebase).
    id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)

    # LGD identifier columns — used only for the unique constraint.
    # Not exposed via the public API.
    state_code: Mapped[int] = mapped_column(nullable=False)
    district_code: Mapped[int] = mapped_column(nullable=False)
    subdistrict_code: Mapped[int] = mapped_column(nullable=False)
    village_code: Mapped[int] = mapped_column(nullable=False)

    # Human-readable administrative names — used in API responses.
    state: Mapped[str] = mapped_column(String(100), nullable=False, index=True)
    district: Mapped[str] = mapped_column(String(100), nullable=False, index=True)
    mandal: Mapped[str] = mapped_column(String(100), nullable=False)
    village: Mapped[str] = mapped_column(String(200), nullable=False, index=True)

    # Six-digit Indian PIN code — the primary lookup key.
    # Strictly validated: ^[1-9][0-9]{5}$
    pin_code: Mapped[str] = mapped_column(
        String(6),
        nullable=False,
        index=True,
    )

    # Provenance: 'lgd' for LGD-sourced rows; 'manual' for any future
    # user-contributed additions.
    source: Mapped[str] = mapped_column(
        String(20),
        nullable=False,
        default="lgd",
    )

    imported_at: Mapped[datetime] = mapped_column(
        default=datetime.utcnow,
    )


class LGDImportLock(Base):
    """
    Advisory lock table for the LGD seed script.

    One row with id=1.  The running script atomically claims it by writing
    its PID + hostname + timestamp.  If another process finds a stale lock
    (different PID, or same PID but hostname mismatch indicating a crash),
    it can override after a manual confirmation flag.
    """

    __tablename__ = "lgd_import_lock"

    id: Mapped[int] = mapped_column(primary_key=True)
    pid: Mapped[int] = mapped_column(nullable=False)
    started_at: Mapped[datetime] = mapped_column(nullable=False)
    hostname: Mapped[str] = mapped_column(String(255), nullable=False)
