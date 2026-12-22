# PIN Code Address Resolution Report

## Overview
Implemented Indian PIN code auto-detection and address resolution using LGD (Local Government Directory) data as primary source and Nominatim as fallback.

## Implementation Details
- **Backend Schema**: Added `pincode_locations` lookup table with unique key `(state_code, district_code, subdistrict_code, village_code, pin_code)` (5 columns, replaces the earlier 4-column key) and strict 6-digit PIN check constraint (regex `^[1-9][0-9]{5}$` on PostgreSQL, GLOB equivalent on SQLite). Added nullable `pin_code` column to `farms` table with the same strict validation.
- **Backend API**: Added `GET /api/v1/locations/pincode/{pin_code}` for single-village lookups, `GET /api/v1/locations/pincode/{pin_code}/villages` for multi-village resolution, and `/reverse` / `/search` endpoints.
- **Data Source**: Official LGD villages dataset, seeded via `scripts/seed_lgd_pincodes.py` (nationwide, 582,321 imported rows, 35 states/UTs covered) using an atomic staging-table importer with advisory locking (`lgd_import_lock`).

## Root Causes & Fixes
- **API 502 (Location Service Unavailable)**: Root cause was a naming conflict in `app/modules/locations/router.py` where a memoized global variable and the factory function were both named `_service`, leading to function shadowing. Fixed by renaming the variable to `_locations_service`.

## Data Sources & Licensing
- LGD Villages PIN Codes: GODL license (Government Open Data License). Attribution included in responses.
- OpenStreetMap Nominatim: Used as a fallback/secondary source. Attribution included.

## Migration Requirements
- Alembic migration `52a1b3c4d6e7` creates `pincode_locations`.
- Alembic migration `edb03dd6ee2d` adds `pin_code` to `farms`.
- Alembic migration `d852620295ec` replaces the 4-column unique key with the 5-column key and applies strict PIN checks to both tables.
- Alembic migration `2b3e6e9199f2` adds the `lgd_import_lock` advisory-lock table.
- Alembic migration `3c4d5e6f7g8h` enables RLS + read-only policies on `pincode_locations` (PostgreSQL only; no-op on SQLite).
- **Current Alembic head**: `3c4d5e6f7g8h`.

## Test Results
- **Dataset**: 823,099 raw rows → 582,321 unique → 582,321 imported with the 5-key importer (35 of 38 LGD state codes covered; Uttarakhand, Dadra & Nagar Haveli, Daman & Diu absent from source — see `LGD_REGION_VERIFICATION.md`).
- **API**: Verified Vasili/524308 lookup and 16-village/4-mandal ambiguity handling; invalid PINs (000000) return 400; out-of-coverage PINs fall back to Nominatim.
- **E2E**: Flutter web flow (Register → Login → Farmer Profile → Create Farm with Vasili address → Persist → List farms → Verify) passed.
- **Suite**: Backend pytest (1644 passed), Flutter test (258 passed), Flutter analyze (clean).

## Deployment & Updates
- **Deployment**: Use `scripts/development/start-backend-test.ps1` for development.
- **Updates**: Re-run `scripts/seed_lgd_pincodes.py` monthly or when data.gov.in provides a newer dataset.

## Limitations
- LGD dataset does not contain coordinates; uses Nominatim for location fallback when exact LGD match is found.
- PIN code boundaries are not yet used; reliance is on village-level LGD record mapping.
- First-wins deduplication applied during import when village appears multiple times in the source (within the same 5-column key).
- The LGD source contains no villages for Uttarakhand (4), Dadra & Nagar Haveli (25), and Daman & Diu (26); those regions rely on the Nominatim fallback until a supplemental source is added.
- RLS migration requires the `anon`/`authenticated` roles (present on Supabase by default); it cannot run on a local dev cluster without those roles.
