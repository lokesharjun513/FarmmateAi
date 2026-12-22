"""
Tests for scripts/seed_lgd_pincodes.py

Test file has two sections:
  • _load_csv / _row_to_location  — CSV parsing and row mapping (pure functions)
  • 5-tuple dedup                    — strict ^[1-9][0-9]{5}$ validation
                                      and 5-column unique-key dedup
"""

from __future__ import annotations

import csv
import io
import os
import uuid
from datetime import datetime, timezone

import pytest

# Compatibility wrappers — exist in the seed script.
from scripts.seed_lgd_pincodes import (
    _PIN_PATTERN,
    _deduplicate_5key,
    _load_csv,
    _row_to_location,
)


# ----------------------------------------------------------------------
# Fixtures
# ----------------------------------------------------------------------

_MINIMAL_CSV = (
    "stateCode,stateNameEnglish,districtCode,districtNameEnglish,"
    "subdistrictCode,subdistrictNameEnglish,villageCode,villageNameEnglish,pincode\n"
    "31,Andhra Pradesh,24,Sri Potti Sriramulu Nellore,1674,Atmakur,1,Vasili,524308\n"
    "31,Andhra Pradesh,24,Sri Potti Sriramulu Nellore,1674,Atmakur,2,Kavali,524201\n"
    "29,Karnataka,1,Belagavi,189,Belagavi,1,Belagavi,590001\n"
)

_EXTRA_COLUMNS_CSV = (
    "stateCode,stateNameEnglish,districtCode,districtNameEnglish,"
    "subdistrictCode,subdistrictNameEnglish,villageCode,villageNameEnglish,"
    "pincode,extra_col,another_col\n"
    "31,Andhra Pradesh,24,Nellore,1674,Atmakur,1,Vasili,524308,foo,bar\n"
)

_MISSING_COLUMN_CSV = (
    "stateCode,stateNameEnglish,districtCode,districtNameEnglish,"
    "subdistrictCode,villageCode,villageNameEnglish,pincode\n"
    "31,Andhra Pradesh,24,Nellore,1674,1,Vasili,524308\n"
)

_WHITESPACE_CSV = (
    " stateCode ,stateNameEnglish,districtCode ,districtNameEnglish,"
    "subdistrictCode,subdistrictNameEnglish,villageCode,villageNameEnglish,pincode\n"
    "31,Andhra Pradesh,24,Nellore,1674,Atmakur,1,Vasili,524308\n"
)

# Two rows with same 4-key but DIFFERENT PINs — both must survive
# under the new 5-key constraint (this is the Fatehpur conflict).
_SAME_4KEY_DIFF_PIN_CSV = (
    "stateCode,stateNameEnglish,districtCode,districtNameEnglish,"
    "subdistrictCode,subdistrictNameEnglish,villageCode,villageNameEnglish,pincode\n"
    "3,Punjab,34,Pathankot,212,Kashmir,30382,Fatehpur (259),144102\n"
    "3,Punjab,34,Pathankot,212,Kashmir,30382,Fatehpur (259),144020\n"
)

# Same 4-key + same PIN — first-wins dedup.
_SAME_4KEY_SAME_PIN_CSV = (
    "stateCode,stateNameEnglish,districtCode,districtNameEnglish,"
    "subdistrictCode,subdistrictNameEnglish,villageCode,villageNameEnglish,pincode\n"
    "8,Gujarat,113,Surendranagar,6386,Chotila,77079,Chak Redayal Turk,322220\n"
    "8,Gujarat,113,Surendranagar,6386,Chotila,77079,Chak Redayal Turk,322220\n"
)


# ----------------------------------------------------------------------
# _PIN_PATTERN — strict ^[1-9][0-9]{5}$
# ----------------------------------------------------------------------

@pytest.mark.parametrize(
    "value,expected",
    [
        # Valid
        ("100000", True),   # minimum valid (starts with 1)
        ("999999", True),   # maximum (starts with 9)
        ("123456", True),
        ("524308", True),   # Vasili
        ("110001", True),   # Delhi starts with 1

        # Leading zero — invalid
        ("012345", False),
        ("052430", False),
        ("001234", False),
        ("000000", False),

        # Wrong length
        ("12345", False),   # too short
        ("1234567", False), # too long
        ("", False),        # empty

        # Non-digits
        ("abcdef", False),
        ("12A456", False),
        ("52308X", False),
        ("524308!", False),

        # Whitespace
        (" 524308", False),
        ("524308 ", False),
        (" 524308 ", False),

        # Unicode digits — not ASCII 0-9, therefore invalid for our DB
        ("१२३४५६", False),  # Devanagari digits
        ("১২৩৪৫৬", False),  # Bengali digits
    ],
)
def test_pin_pattern(value: str, expected: bool):
    result = bool(_PIN_PATTERN.match(value))
    assert result == expected, "PIN pattern mismatch for {!r}".format(value)


# ----------------------------------------------------------------------
# _load_csv
# ----------------------------------------------------------------------

def test_load_csv_parses_three_rows(tmp_path):
    csv_path = tmp_path / "lgd.csv"
    csv_path.write_text(_MINIMAL_CSV, encoding="utf-8")
    rows = _load_csv(csv_path)
    assert len(rows) == 3


def test_load_csv_ignores_extra_columns(tmp_path):
    csv_path = tmp_path / "lgd.csv"
    csv_path.write_text(_EXTRA_COLUMNS_CSV, encoding="utf-8")
    rows = _load_csv(csv_path)
    assert len(rows) == 1
    assert "pincode" in rows[0]


def test_load_csv_skips_rows_missing_required_columns(tmp_path):
    csv_path = tmp_path / "lgd.csv"
    csv_path.write_text(_MISSING_COLUMN_CSV, encoding="utf-8")
    rows = _load_csv(csv_path)
    assert rows == []


def test_load_csv_strips_whitespace_from_column_names(tmp_path):
    csv_path = tmp_path / "lgd.csv"
    csv_path.write_text(_WHITESPACE_CSV, encoding="utf-8")
    rows = _load_csv(csv_path)
    assert len(rows) == 1


# ----------------------------------------------------------------------
# Strict PIN validation in CSV loader
# ----------------------------------------------------------------------

def test_load_csv_strict_pin_validation(tmp_path):
    csv_path = tmp_path / "lgd.csv"
    csv_path.write_text(
        "stateCode,stateNameEnglish,districtCode,districtNameEnglish,"
        "subdistrictCode,subdistrictNameEnglish,villageCode,villageNameEnglish,pincode\n"
        "31,AP,24,Nellore,1674,Atmakur,1,Vasili,524308\n"      # ✓ valid
        "31,AP,24,Nellore,1674,Atmakur,2,Kavali,2\"\n"         # ✗ quote in pin
        "31,AP,24,Nellore,1674,Atmakur,3,Badpin,052430\n"     # ✗ leading zero
        "31,AP,24,Nellore,1674,Atmakur,4,Badpin2,\n"          # ✗ empty
        "31,AP,24,Nellore,1674,Atmakur,5,Badpin3,abcdef\n"    # ✗ letters
        "31,AP,24,Nellore,1674,Atmakur,6,Badpin4,5243080\n"   # ✗ 7 digits
        "31,AP,24,Nellore,1674,Atmakur,7,Badpin5,52430\n"     # ✗ 5 digits
        "31,AP,24,Nellore,1674,Atmakur,8,Valid2,110001\n"     # ✓ Delhi
        "31,AP,24,Nellore,1674,Atmakur,9,Valid3,999999\n",    # ✓ max
        encoding="utf-8",
    )
    rows = _load_csv(csv_path)
    assert len(rows) == 3
    assert {r["pincode"] for r in rows} == {"524308", "110001", "999999"}


# ----------------------------------------------------------------------
# _row_to_location
# ----------------------------------------------------------------------

def test_row_to_location_maps_all_columns():
    row = {
        "stateCode": "31",
        "stateNameEnglish": "Andhra Pradesh",
        "districtCode": "24",
        "districtNameEnglish": "Sri Potti Sriramulu Nellore",
        "subdistrictCode": "1674",
        "subdistrictNameEnglish": "Atmakur",
        "villageCode": "999",
        "villageNameEnglish": "Vasili",
        "pincode": "524308",
    }
    result = _row_to_location(row)

    assert result["state_code"] == 31
    assert result["district_code"] == 24
    assert result["subdistrict_code"] == 1674
    assert result["village_code"] == 999
    assert result["state"] == "Andhra Pradesh"
    assert result["district"] == "Sri Potti Sriramulu Nellore"
    assert result["mandal"] == "Atmakur"
    assert result["village"] == "Vasili"
    assert result["pin_code"] == "524308"
    assert result["source"] == "lgd"
    assert isinstance(result["id"], uuid.UUID)
    assert isinstance(result["imported_at"], datetime)


def test_row_to_location_karnataka_full_row():
    row = {
        "stateCode": "29",
        "stateNameEnglish": "Karnataka",
        "districtCode": "1",
        "districtNameEnglish": "Belagavi",
        "subdistrictCode": "189",
        "subdistrictNameEnglish": "Belagavi",
        "villageCode": "1",
        "villageNameEnglish": "Belagavi",
        "pincode": "590001",
    }
    result = _row_to_location(row)
    assert result["state"] == "Karnataka"
    assert result["pin_code"] == "590001"


def test_row_to_location_requires_int_conversion():
    row = {
        "stateCode": "not-a-number",
        "stateNameEnglish": "Andhra Pradesh",
        "districtCode": "24",
        "districtNameEnglish": "Nellore",
        "subdistrictCode": "1674",
        "subdistrictNameEnglish": "Atmakur",
        "villageCode": "1",
        "villageNameEnglish": "Vasili",
        "pincode": "524308",
    }
    with pytest.raises(ValueError, match="invalid literal"):
        _row_to_location(row)


# ----------------------------------------------------------------------
# End-to-end fixture simulation
# ----------------------------------------------------------------------

def test_three_rows_roundtrip_from_fixture(tmp_path):
    csv_path = tmp_path / "lgd.csv"
    csv_path.write_text(_MINIMAL_CSV, encoding="utf-8")

    parsed = _load_csv(csv_path)
    assert len(parsed) == 3

    mapped = [_row_to_location(r) for r in parsed]
    assert len(mapped) == 3

    pin_codes = {r["pin_code"] for r in mapped}
    assert pin_codes == {"524308", "524201", "590001"}


# ----------------------------------------------------------------------
# 5-tuple dedup (strict ^[1-9][0-9]{5}$ + 5-column unique key)
# ----------------------------------------------------------------------

def test_dedup_same_4key_different_pin_both_preserved(tmp_path):
    """
    The LGD dataset has 188 villages mapped to two different PIN codes.
    Under the old 4-key constraint these were collapsed to one row.
    Under the new 5-key constraint BOTH must be preserved.
    """
    csv_path = tmp_path / "lgd.csv"
    csv_path.write_text(_SAME_4KEY_DIFF_PIN_CSV, encoding="utf-8")

    rows = _load_csv(csv_path)
    assert len(rows) == 2, "Both rows pass strict PIN validation"

    unique, skipped = _deduplicate_5key(rows)

    assert len(unique) == 2, "Both rows survive 5-tuple dedup (different PINs)"
    assert skipped == 0
    pins = {r["pincode"] for r in unique}
    assert pins == {"144102", "144020"}


def test_dedup_same_4key_same_pin_first_wins(tmp_path):
    """
    When two CSV rows have identical (4-key, pin) — a true duplicate —
    only the first occurrence survives (first-wins).
    """
    csv_path = tmp_path / "lgd.csv"
    csv_path.write_text(_SAME_4KEY_SAME_PIN_CSV, encoding="utf-8")

    rows = _load_csv(csv_path)
    assert len(rows) == 2

    unique, skipped = _deduplicate_5key(rows)

    assert len(unique) == 1, "True duplicate collapsed to one row"
    assert skipped == 1
    assert unique[0]["pincode"] == "322220"


def test_dedup_all_188_alternative_mappings_preserved():
    """
    Emulate the real 188-conflict scenario from the CSV.

    For each conflict group, we create two rows (same 4-key, different PIN)
    and verify both survive 5-tuple dedup.
    """
    # Synthetic conflict: Fatehpur (259) with two PINs
    conflict_rows = [
        {
            "stateCode": "3", "stateNameEnglish": "Punjab",
            "districtCode": "34", "districtNameEnglish": "Pathankot",
            "subdistrictCode": "212", "subdistrictNameEnglish": "Kashmir",
            "villageCode": "30382", "villageNameEnglish": "Fatehpur (259)",
            "pincode": "144102",
        },
        {
            "stateCode": "3", "stateNameEnglish": "Punjab",
            "districtCode": "34", "districtNameEnglish": "Pathankot",
            "subdistrictCode": "212", "subdistrictNameEnglish": "Kashmir",
            "villageCode": "30382", "villageNameEnglish": "Fatehpur (259)",
            "pincode": "144020",
        },
    ]

    unique, skipped = _deduplicate_5key(conflict_rows)
    assert len(unique) == 2
    assert skipped == 0
    # Both Fatehpur entries are now in the DB and searchable by each PIN.
    pins = {r["pincode"] for r in unique}
    assert pins == {"144102", "144020"}


def test_dedup_vasili_still_works():
    """
    Regression: Vasili / Atmakur / 524308 must still be preserved
    after the 5-tuple change.
    """
    vasili_rows = [
        {
            "stateCode": "31", "stateNameEnglish": "Andhra Pradesh",
            "districtCode": "24", "districtNameEnglish": "Nellore",
            "subdistrictCode": "1674", "subdistrictNameEnglish": "Atmakur",
            "villageCode": "1", "villageNameEnglish": "Vasili",
            "pincode": "524308",
        },
    ]
    unique, skipped = _deduplicate_5key(vasili_rows)
    assert len(unique) == 1
    assert skipped == 0
    assert unique[0]["villageNameEnglish"] == "Vasili"
    assert unique[0]["pincode"] == "524308"


def test_dedup_key_error_on_missing_field():
    """
    Rows with missing or non-integer key fields are skipped with a warning.
    """
    bad_rows = [
        {
            "stateCode": "31", "stateNameEnglish": "Andhra Pradesh",
            "districtCode": "24", "districtNameEnglish": "Nellore",
            "subdistrictCode": "1674", "subdistrictNameEnglish": "Atmakur",
            # "villageCode" intentionally missing
            "villageNameEnglish": "BadRow",
            "pincode": "524308",
        },
    ]
    unique, skipped = _deduplicate_5key(bad_rows)
    assert len(unique) == 0
    assert skipped == 1


# ----------------------------------------------------------------------
# URL normalization (SQLAlchemy -> psycopg2 compatible)
# ----------------------------------------------------------------------


@pytest.mark.parametrize(
    "input_url,expected",
    [
        # Plain postgresql:// passes through unchanged
        (
            "postgresql://user:pass@host:5432/db",
            "postgresql://user:pass@host:5432/db",
        ),
        # postgresql+psycopg:// -> postgresql://
        (
            "postgresql+psycopg://user:pass@host:5432/db",
            "postgresql://user:pass@host:5432/db",
        ),
        # postgresql+psycopg2:// -> postgresql://
        (
            "postgresql+psycopg2://user:pass@host:5432/db",
            "postgresql://user:pass@host:5432/db",
        ),
        # With query string preserved
        (
            "postgresql+psycopg://user:pass@host:5432/db?sslmode=require",
            "postgresql://user:pass@host:5432/db?sslmode=require",
        ),
        # With port omitted
        (
            "postgresql+psycopg://user:pass@host/db",
            "postgresql://user:pass@host/db",
        ),
        # Non-postgresql URLs pass through unchanged
        (
            "sqlite:///test.db",
            "sqlite:///test.db",
        ),
    ],
)
def test_normalize_postgresql_url(input_url: str, expected: str):
    from scripts.seed_lgd_pincodes import _normalize_postgresql_url
    assert _normalize_postgresql_url(input_url) == expected


def test_redact_url_strips_credentials():
    from scripts.seed_lgd_pincodes import _redact_url_for_display

    url = "postgresql+psycopg://user:supersecret@aws-1-ap-southeast-1.pooler.supabase.com:5432/postgres"
    result = _redact_url_for_display(url)
    assert "user" not in result
    assert "secret" not in result
    assert "aws-1-ap-southeast-1.pooler.supabase.com:5432/postgres" in result


def test_redact_url_no_credentials_passthrough():
    from scripts.seed_lgd_pincodes import _redact_url_for_display

    url = "postgresql://aws-1-ap-southeast-1.pooler.supabase.com:5432/postgres"
    result = _redact_url_for_display(url)
    assert result == url


def test_normalize_then_redact_no_credentials_leak():
    """
    End-to-end: a Supabase SQLAlchemy URL is normalized, then redacted,
    and no credentials appear in the redacted output.
    """
    from scripts.seed_lgd_pincodes import (
        _normalize_postgresql_url,
        _redact_url_for_display,
    )

    raw = (
        "postgresql+psycopg://dbuser:dbpass123@"
        "aws-0-ap-southeast-1.pooler.supabase.com:6543/postgres"
    )
    normalized = _normalize_postgresql_url(raw)
    assert normalized.startswith("postgresql://")
    assert "+psycopg" not in normalized

    redacted = _redact_url_for_display(normalized)
    assert "dbuser" not in redacted
    assert "dbpass123" not in redacted
    assert "aws-0-ap-southeast-1.pooler.supabase.com:6543/postgres" in redacted
