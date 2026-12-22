#!/usr/bin/env python3
"""
LGD Villages with PIN Codes Dataset Downloader

Fetches the official dataset from data.gov.in API and generates a
deduplicated CSV compatible with the FarmMate AI pincode_locations table.

Official API: https://api.data.gov.in/resource/f17a1608-5f10-4610-bb50-a63c80d83974
Resource ID:  f17a1608-5f10-4610-bb50-a63c80d83974

Usage:
    DATA_GOV_API_KEY=<key> python scripts/download_lgd_dataset.py [--state STATE_CODE] [--all]

Security:
    - API key is read from DATA_GOV_API_KEY environment variable
    - Key is NEVER printed or exposed in logs
    - Requests include rate limiting to respect API limits
"""

from __future__ import annotations

import argparse
import csv
import json
import logging
import os
import sys
import time
from pathlib import Path
from typing import Any

import requests
from dotenv import load_dotenv

# Project paths
PROJECT_ROOT = Path(__file__).resolve().parent.parent
OUTPUT_CSV = PROJECT_ROOT / "app" / "data" / "lgd_villages_pincodes.csv"

# Explicitly load backend/.env.test (the developer-configured env file for
# this script). load_dotenv never overrides existing os.environ entries.
# APP_ENV drives config selection elsewhere; .env.test is the canonical
# location for the DATA_GOV_API_KEY used here.
load_dotenv(PROJECT_ROOT / ".env.test")

# API Configuration
DATA_GOV_API_BASE = "https://api.data.gov.in"
RESOURCE_ID = "f17a1608-5f10-4610-bb50-a63c80d83974"
API_KEY = os.environ.get("DATA_GOV_API_KEY")

# Resumable-download partial file (JSONL: one record per line). If it
# exists on start, the download continues from the offset implied by the
# line count instead of re-fetching everything.
PARTIAL_FILE = PROJECT_ROOT / "app" / "data" / ".lgd_download.partial.jsonl"

# Per-state completion manifest (JSON): {"done": [state codes...]}.
# A state already marked done is never re-fetched, so interrupted runs
# resume exactly where they stopped.
STATES_MANIFEST = PROJECT_ROOT / "app" / "data" / ".lgd_states_manifest.json"

# Rate limiting
REQUESTS_PER_SECOND = 5  # Conservative rate limit
MIN_REQUEST_INTERVAL = 1.0 / REQUESTS_PER_SECOND

# data.gov.in hangs (ReadTimeout) on the default python-requests User-Agent;
# any other UA works. Use a descriptive app UA.
REQUEST_HEADERS = {"User-Agent": "FarmMate-AI/1.0"}

# Pagination
# Page size 5,000: the API races/resets large 20k responses (~1 in 3
# requests). Smaller pages are slower but much more reliable.
DEFAULT_PAGE_SIZE = 5_000
MAX_RETRIES = 6
# Exponential backoff between retries (seconds): 5, 15, 45, 90, 180, 300.
RETRY_BACKOFF = (5, 15, 45, 90, 180, 300)

# LGD state codes (stateCode field). Used by --all-states to download
# per-state and verify each state's total against the API's declared count.
LGD_STATE_CODES = [
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
    19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34,
    35, 36, 37, 38,
]

# Logging
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%H:%M:%S",
)
logger = logging.getLogger(__name__)


# ----------------------------------------------------------------------
# API Client
# ----------------------------------------------------------------------


def _get_api_key() -> str:
    """Get API key from environment variable."""
    if not API_KEY:
        raise EnvironmentError(
            "DATA_GOV_API_KEY environment variable is not set.\n"
            "Get your free API key at: https://api.data.gov.in"
        )
    # Verify key is non-empty
    if len(API_KEY.strip()) < 10:
        raise ValueError("API key appears to be invalid (too short)")
    return API_KEY


def _mask_key(key: str) -> str:
    """Mask API key for safe logging."""
    if len(key) <= 8:
        return "***"
    return key[:4] + "***" + key[-4:]


def _redact(text: str) -> str:
    """
    Redact the API key from any text (URLs, exception messages, etc.).

    The key travels as the api-key query parameter, so request exceptions
    embed it in their string form. This strips every occurrence.
    """
    if API_KEY:
        return text.replace(API_KEY, "***")
    return text


def _make_request(
    offset: int,
    limit: int,
    state_code: int | None = None,
) -> dict[str, Any]:
    """
    Make paginated request to data.gov.in API.

    Args:
        offset: Pagination offset (0-indexed)
        limit: Number of records per page
        state_code: Optional state filter

    Returns:
        JSON response dict with 'records' and 'total' keys
    """
    # data.gov.in authenticates via the api-key QUERY parameter (the
    # Authorization/api-key header returns "Authorization field missing").
    params: dict[str, Any] = {
        "api-key": API_KEY,
        "limit": limit,
        "offset": offset,
        "format": "json",
    }

    # Build URL
    url = f"{DATA_GOV_API_BASE}/resource/{RESOURCE_ID}"

    logger.debug("Requesting offset=%d limit=%d", offset, limit)

    for attempt in range(MAX_RETRIES):
        try:
            response = requests.get(url, params=params, headers=REQUEST_HEADERS, timeout=60)
            response.raise_for_status()
            return response.json()

        except requests.exceptions.RequestException as exc:
            logger.warning(
                "Request failed (attempt %d/%d): %s",
                attempt + 1,
                MAX_RETRIES,
                _redact(str(exc)),
            )
            if attempt < MAX_RETRIES - 1:
                time.sleep(RETRY_BACKOFF[attempt])
            else:
                raise


def _check_api_connectivity() -> dict[str, Any]:
    """
    Verify API connectivity and inspect response structure.

    Returns metadata about the API including total records and fields.
    """
    logger.info("Verifying API connectivity...")
    # Never log the full URL — it contains the api-key query parameter.
    logger.info("API endpoint: %s/resource/%s", DATA_GOV_API_BASE, RESOURCE_ID)

    # data.gov.in authenticates via the api-key QUERY parameter.
    params = {
        "api-key": API_KEY,
        "limit": 1,
        "offset": 0,
        "format": "json",
    }

    url = f"{DATA_GOV_API_BASE}/resource/{RESOURCE_ID}"

    try:
        response = requests.get(url, params=params, headers=REQUEST_HEADERS, timeout=60)
        response.raise_for_status()
        data = response.json()

        logger.info("✅ API connectivity verified")

        # Extract metadata
        total_records = data.get("count", "unknown")
        fields = list(data.get("records", [{}])[0].keys()) if data.get("records") else []

        result = {
            "status": "connected",
            "total_records": total_records,
            "fields": fields,
            "api_version": response.headers.get("x-api-version", "unknown"),
        }

        logger.info("Total records available: %s", total_records)
        logger.info("Response fields: %s", fields)

        return result

    except requests.exceptions.HTTPError as exc:
        logger.error("HTTP error %d: %s", exc.response.status_code, _redact(exc.response.reason))
        if exc.response.status_code == 401:
            logger.error("Authentication failed. Check your API key.")
        elif exc.response.status_code == 403:
            logger.error("Access forbidden. Verify API key has access to this resource.")
        raise

    except requests.exceptions.RequestException as exc:
        logger.error("Connection failed: %s", _redact(str(exc)))
        raise


def _download_all_records(
    state_code: int | None = None,
    progress_callback=None,
    resume: bool = True,
) -> list[dict[str, Any]]:
    """
    Download all records from the API with pagination.

    Resumability: if PARTIAL_FILE exists, we count its lines and resume
    from that offset. On Ctrl-C / crash the partial file is kept so a
    re-run picks up where it left off. After successful completion the
    partial file is deleted.

    Args:
        state_code: Filter by state code (None for all states)
        progress_callback: Optional callback(loaded, total) for progress updates
        resume: Use partial-file resume if True (default)

    Returns:
        List of all records
    """
    all_records: list[dict[str, Any]] = []
    offset = 0
    total = None
    partial_handle = None

    # Determine starting offset from partial file
    if resume and PARTIAL_FILE.exists():
        with PARTIAL_FILE.open(encoding="utf-8") as pf:
            offset = sum(1 for _ in pf)
        logger.info("Resuming from partial file: offset=%d", offset)
        # Load already-downloaded records back into memory
        with PARTIAL_FILE.open(encoding="utf-8") as pf:
            for line in pf:
                line = line.strip()
                if line:
                    all_records.append(json.loads(line))

    logger.info("Starting download (offset=%d)...", offset)

    done = False
    while not done:
        # data.gov.in authenticates via the api-key QUERY parameter.
        params: dict[str, Any] = {
            "api-key": API_KEY,
            "limit": DEFAULT_PAGE_SIZE,
            "offset": offset,
            "format": "json",
        }

        # Add state filter if specified
        if state_code is not None:
            params["filters[stateCode]"] = state_code

        url = f"{DATA_GOV_API_BASE}/resource/{RESOURCE_ID}"

        # Open / re-open partial file in append mode
        if partial_handle is None:
            partial_handle = PARTIAL_FILE.open("a", encoding="utf-8")

        for attempt in range(MAX_RETRIES):
            try:
                time.sleep(MIN_REQUEST_INTERVAL)  # Rate limiting
                response = requests.get(url, headers=REQUEST_HEADERS, params=params, timeout=60)
                response.raise_for_status()
                data = response.json()

                # Get total on first request — use "total" (API's full dataset size)
                # NOT "count" (which is just the page size returned).
                if total is None:
                    total = data.get("total", data.get("count", 0))
                    logger.info("Total records in API dataset: %s", total)
                    if progress_callback:
                        progress_callback(offset, total)

                records = data.get("records", [])
                if not records:
                    logger.info("No more records to fetch")
                    done = True
                    break

                # Append each record to the partial file immediately
                for rec in records:
                    partial_handle.write(json.dumps(rec) + "\n")
                    partial_handle.flush()

                all_records.extend(records)
                loaded = offset + len(records)

                logger.info(
                    "Fetched %d/%s records (offset=%d, batch=%d)",
                    loaded,
                    total,
                    offset,
                    len(records),
                )

                if progress_callback:
                    progress_callback(loaded, total)

                offset += DEFAULT_PAGE_SIZE

                # Check if we've fetched all records
                if loaded >= total:
                    done = True
                    break

                break  # Success, exit retry loop

            except requests.exceptions.RequestException as exc:
                logger.warning(
                    "Download failed (attempt %d/%d): %s",
                    attempt + 1,
                    MAX_RETRIES,
                    _redact(str(exc)),
                )
                if attempt < MAX_RETRIES - 1:
                    time.sleep(RETRY_BACKOFF[attempt])
                else:
                    raise

    # Clean up partial file on success
    if partial_handle:
        partial_handle.close()
    if PARTIAL_FILE.exists():
        PARTIAL_FILE.unlink()
        logger.info("Partial file removed (download complete)")

    return all_records


# ----------------------------------------------------------------------
# Data Processing
# ----------------------------------------------------------------------


def _normalize_record(record: dict[str, Any]) -> dict[str, Any]:
    """
    Normalize a record from the API to match CSV column names.

    The API may return fields with different naming conventions.
    This function maps them to the expected output format.
    """
    # Handle nested fields and flatten if needed
    normalized = {}

    # Map common field name variations
    field_mappings = {
        "stateCode": "stateCode",
        "stateNameEnglish": "stateNameEnglish",
        "districtCode": "districtCode",
        "districtNameEnglish": "districtNameEnglish",
        "subdistrictCode": "subdistrictCode",
        "subdistrictNameEnglish": "subdistrictNameEnglish",
        "villageCode": "villageCode",
        "villageNameEnglish": "villageNameEnglish",
        "pincode": "pincode",
    }

    for source_key, target_key in field_mappings.items():
        if source_key in record:
            normalized[target_key] = record[source_key]

    # Validate required fields
    required = {"stateCode", "stateNameEnglish", "districtCode", "districtNameEnglish",
                "subdistrictCode", "subdistrictNameEnglish", "villageCode",
                "villageNameEnglish", "pincode"}

    missing = required - set(normalized.keys())
    if missing:
        logger.debug("Record missing fields: %s", missing)
        return {}

    return normalized


def _deduplicate_records(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """
    Deduplicate records based on (state, district, subdistrict, village, pincode).
    Keeps the first occurrence of each unique combination.
    """
    seen: set[tuple] = set()
    unique_records: list[dict[str, Any]] = []

    for record in records:
        key = (
            record.get("stateCode"),
            record.get("districtCode"),
            record.get("subdistrictCode"),
            record.get("villageCode"),
            record.get("pincode"),
        )
        if key not in seen:
            seen.add(key)
            unique_records.append(record)

    return unique_records


def _api_state_total(state_code: int) -> int:
    """Return the API-declared record total for a state code."""
    params = {
        "api-key": API_KEY,
        "limit": 1,
        "offset": 0,
        "format": "json",
        "filters[stateCode]": state_code,
    }
    url = f"{DATA_GOV_API_BASE}/resource/{RESOURCE_ID}"
    response = requests.get(url, params=params, headers=REQUEST_HEADERS, timeout=60)
    response.raise_for_status()
    return int(response.json().get("total", 0))


def _load_partial() -> list[dict[str, Any]]:
    """Load previously-downloaded records from the partial JSONL."""
    if not PARTIAL_FILE.exists():
        return []
    records = []
    with PARTIAL_FILE.open(encoding="utf-8") as pf:
        for line in pf:
            line = line.strip()
            if line:
                records.append(json.loads(line))
    return records


def _save_partial(records: list[dict[str, Any]]) -> None:
    """Append records to the partial JSONL (idempotent per state run:
    each state is written once when its count verifies)."""
    PARTIAL_FILE.parent.mkdir(parents=True, exist_ok=True)
    with PARTIAL_FILE.open("a", encoding="utf-8") as fh:
        for rec in records:
            fh.write(json.dumps(rec) + "\n")


def _states_done() -> set[int]:
    """Return the set of state codes already completed."""
    if not STATES_MANIFEST.exists():
        return set()
    try:
        data = json.loads(STATES_MANIFEST.read_text(encoding="utf-8"))
        return set(data.get("done", []))
    except (ValueError, OSError):
        return set()


def _mark_state_done(state_code: int) -> None:
    """Persist a state as complete in the manifest."""
    done = _states_done()
    done.add(state_code)
    STATES_MANIFEST.write_text(
        json.dumps({"done": sorted(done)}), encoding="utf-8"
    )


def _fetch_state_page(state_code: int, offset: int) -> dict[str, Any]:
    """Fetch one page for a state with retries + exponential backoff."""
    params = {
        "api-key": API_KEY,
        "limit": DEFAULT_PAGE_SIZE,
        "offset": offset,
        "format": "json",
        "filters[stateCode]": state_code,
    }
    url = f"{DATA_GOV_API_BASE}/resource/{RESOURCE_ID}"
    last_exc = None
    for attempt in range(MAX_RETRIES):
        try:
            time.sleep(MIN_REQUEST_INTERVAL)
            response = requests.get(url, params=params, headers=REQUEST_HEADERS, timeout=90)
            response.raise_for_status()
            return response.json()
        except requests.exceptions.RequestException as exc:
            last_exc = exc
            logger.warning(
                "State %d page offset=%d failed (attempt %d/%d): %s",
                state_code, offset, attempt + 1, MAX_RETRIES,
                _redact(str(exc)),
            )
            if attempt < MAX_RETRIES - 1:
                time.sleep(RETRY_BACKOFF[attempt])
    raise last_exc


def _download_state(state_code: int) -> tuple[list[dict[str, Any]], bool]:
    """Download every record for one state, verifying the fetched count
    against the API's declared total. Offset pagination on the per-state
    filter has far narrower drift windows than a global sweep, and the
    count check catches any residual drift.

    Returns (records, verified). verified=True only when the fetched
    count equals the API-declared total for the state."""
    declared = _api_state_total(state_code)
    if declared == 0:
        logger.info("State code %d has 0 records (skipping)", state_code)
        return [], True

    records: list[dict[str, Any]] = []
    offset = 0
    while True:
        page = _fetch_state_page(state_code, offset)
        batch = page.get("records", [])
        records.extend(batch)
        offset += len(batch)
        if not batch or offset >= declared:
            break

    if len(records) != declared:
        logger.warning(
            "State %d: fetched %d records, API declared %d (drift) — "
            "NOT marked complete; re-run to re-verify.",
            state_code, len(records), declared,
        )
        return records, False

    logger.info("State %d: verified %d/%d records", state_code, len(records), declared)
    return records, True


def _write_csv(records: list[dict[str, Any]], output_path: Path) -> int:
    """
    Write records to CSV file.

    Returns the number of records written.
    """
    if not records:
        logger.warning("No records to write")
        return 0

    # Determine columns from first record
    columns = list(records[0].keys())
    # Ensure consistent column order
    preferred_order = [
        "stateCode", "stateNameEnglish", "districtCode", "districtNameEnglish",
        "subdistrictCode", "subdistrictNameEnglish", "villageCode",
        "villageNameEnglish", "pincode"
    ]
    columns = [c for c in preferred_order if c in columns] + \
              [c for c in columns if c not in preferred_order]

    output_path.parent.mkdir(parents=True, exist_ok=True)

    with output_path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=columns, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(records)

    logger.info("Written %d records to %s", len(records), output_path)
    return len(records)


# ----------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Download LGD Villages with PIN Codes from data.gov.in"
    )
    parser.add_argument(
        "--state",
        type=int,
        help="Download records for specific state code only",
    )
    parser.add_argument(
        "--all",
        action="store_true",
        help="Download all records (default)",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=OUTPUT_CSV,
        help=f"Output CSV path (default: {OUTPUT_CSV})",
    )
    parser.add_argument(
        "--verify",
        action="store_true",
        help="Verify API connectivity and exit",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Test with first 100 records only",
    )
    parser.add_argument(
        "--all-states",
        action="store_true",
        help="Download ALL states/UTs per-state with per-state count verification",
    )

    args = parser.parse_args()

    # Get API key (validates it exists)
    try:
        key = _get_api_key()
        logger.info("API key configured: %s...", _mask_key(key))
    except (EnvironmentError, ValueError) as exc:
        logger.error("%s", exc)
        sys.exit(1)

    try:
        # Verify connectivity
        metadata = _check_api_connectivity()

        if args.verify:
            logger.info("Verification complete. Exiting.")
            sys.exit(0)

        # Download records
        logger.info("=" * 60)
        logger.info("DOWNLOADING DATASET")
        logger.info("=" * 60)

        if args.all_states:
            # Resumable: skip states already completed in the manifest;
            # write each verified state to partial + manifest immediately.
            done = _states_done()
            pending = [c for c in LGD_STATE_CODES if c not in done]
            logger.info(
                "Manifest: %d states done, %d pending", len(done), len(pending)
            )
            for state_code in pending:
                try:
                    state_records, state_verified = _download_state(state_code)
                except requests.exceptions.RequestException as exc:
                    logger.error(
                        "State %d failed after retries: %s",
                        state_code, _redact(str(exc)),
                    )
                    logger.error(
                        "Resume with the SAME command once the API recovers; "
                        "already-done states are skipped."
                    )
                    sys.exit(1)
                if state_records and state_verified:
                    _save_partial(state_records)
                    _mark_state_done(state_code)

            records = _load_partial()
            logger.info("Downloaded %d raw records across all states", len(records))
        else:
            records = _download_all_records(state_code=args.state)
            logger.info("Downloaded %d raw records", len(records))

        # Normalize and deduplicate
        normalized = [_normalize_record(r) for r in records]
        normalized = [r for r in normalized if r]  # Remove empty records

        logger.info("Normalized %d records", len(normalized))

        unique_records = _deduplicate_records(normalized)

        logger.info("Deduplicated to %d unique records", len(unique_records))

        # Apply dry-run limit
        if args.dry_run:
            unique_records = unique_records[:100]
            logger.info("Dry-run: limiting to first 100 records")

        # Write output
        count = _write_csv(unique_records, args.output)

        logger.info("=" * 60)
        logger.info("SUMMARY")
        logger.info("=" * 60)
        logger.info("Total API records:   %s", metadata.get("total_records", "unknown"))
        logger.info("Raw downloaded:       %d", len(records))
        logger.info("After normalization: %d", len(normalized))
        logger.info("After deduplication:  %d", len(unique_records))
        logger.info("Written to CSV:       %d", count)
        logger.info("Output file:          %s", args.output)
        logger.info("")
        logger.info("Dataset source: LGD Villages with PIN Codes (data.gov.in)")
        logger.info("License: GODL - attribution required; commercial use permitted.")

    except requests.exceptions.RequestException as exc:
        logger.error("API request failed: %s", _redact(str(exc)))
        sys.exit(1)
    except Exception as exc:
        logger.error("Unexpected error: %s", _redact(str(exc)))
        raise


if __name__ == "__main__":
    main()
