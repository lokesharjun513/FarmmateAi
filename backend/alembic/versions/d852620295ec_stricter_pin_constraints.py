"""stricter pin validation + 5-column unique constraint

Revision ID: d852620295ec
Revises: 58f4ca2fd2a3
Create Date: 2026-12-05 00:00:00.000000

Changes:
  - Replace uq_pincode_location_lgd_keys (4-key) with uq_pincode_location_5key
    (5-key including pin_code) so the same village can be stored with
    multiple alternative PIN mappings (188 genuine alternatives exist in
    the LGD source).
  - Replace the loose check constraint (length + NOT LIKE '0%') with a
    strict regex equivalent to ^[1-9][0-9]{5}$ on PostgreSQL and a
    length+range check (GLOB) on SQLite.
  - Tighten ck_farm_pin_code_valid on the farms table to the same standard.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "d852620295ec"
down_revision: Union[str, Sequence[str], None] = "58f4ca2fd2a3"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


# -----------------------------------------------------------------------
# helpers that work on both PostgreSQL and SQLite
# -----------------------------------------------------------------------

_PIN_CHECK_POSTGRES = r"pin_code ~ '^[1-9][0-9]{5}$'"
# SQLite: GLOB uses glob(7) patterns; [1-9] means any single character in range.
# '[1-9]' means ASCII 1-9 (same as our range).  '?' means single char.
_PIN_CHECK_SQLITE = (
    r"length(pin_code) = 6 "
    r"AND pin_code GLOB '[1-9][0-9][0-9][0-9][0-9][0-9]'"
)


def _pin_check(dialect: str) -> str:
    return _PIN_CHECK_POSTGRES if dialect == "postgresql" else _PIN_CHECK_SQLITE


def upgrade() -> None:
    conn = op.get_bind()
    dialect = conn.dialect.name

    # ------------------------------------------------------
    # pincode_locations — replace unique constraint
    # ------------------------------------------------------
    op.drop_constraint(
        "uq_pincode_location_lgd_keys",
        "pincode_locations",
        type_="unique",
    )
    op.create_unique_constraint(
        "uq_pincode_location_5key",
        "pincode_locations",
        ["state_code", "district_code", "subdistrict_code", "village_code", "pin_code"],
    )

    # ------------------------------------------------------
    # pincode_locations — replace check constraint
    # ------------------------------------------------------
    op.drop_constraint(
        "ck_pincode_location_pin_code_valid",
        "pincode_locations",
        type_="check",
    )
    op.create_check_constraint(
        "ck_pincode_location_pin_code_strict",
        "pincode_locations",
        _pin_check(dialect),
    )

    # ------------------------------------------------------
    # farms — replace check constraint
    # ------------------------------------------------------
    op.drop_constraint(
        "ck_farm_pin_code_valid",
        "farms",
        type_="check",
    )
    op.create_check_constraint(
        "ck_farm_pin_code_strict",
        "farms",
        f"pin_code IS NULL OR ({_pin_check(dialect)})",
    )


def downgrade() -> None:
    conn = op.get_bind()
    dialect = conn.dialect.name

    # ------------------------------------------------------
    # pincode_locations — restore 4-key unique constraint
    # ------------------------------------------------------
    op.drop_constraint(
        "uq_pincode_location_5key",
        "pincode_locations",
        type_="unique",
    )
    op.create_unique_constraint(
        "uq_pincode_location_lgd_keys",
        "pincode_locations",
        ["state_code", "district_code", "subdistrict_code", "village_code"],
    )

    # ------------------------------------------------------
    # pincode_locations — restore loose check constraint
    # ------------------------------------------------------
    op.drop_constraint(
        "ck_pincode_location_pin_code_strict",
        "pincode_locations",
        type_="check",
    )
    op.create_check_constraint(
        "ck_pincode_location_pin_code_valid",
        "pincode_locations",
        "length(pin_code) = 6 AND pin_code NOT LIKE '0%'",
    )

    # ------------------------------------------------------
    # farms — restore loose check constraint
    # ------------------------------------------------------
    op.drop_constraint(
        "ck_farm_pin_code_strict",
        "farms",
        type_="check",
    )
    op.create_check_constraint(
        "ck_farm_pin_code_valid",
        "farms",
        "pin_code IS NULL OR (length(pin_code) = 6 AND pin_code NOT LIKE '0%')",
    )
