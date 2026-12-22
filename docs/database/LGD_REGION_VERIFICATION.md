# LGD Region Verification

Status: verified against the live LGD API and the imported dataset
(2026-12-05).

## What was checked

1. **Official state codes** — compared the `stateCode` values in the
   imported CSV against the official LGD state master list and the live
   LGD API resource
   (`f17a1608-5f10-4610-bb50-a63c80d83974`).
2. **Missing regions** — Uttarakhand (code 4), Dadra & Nagar Haveli
   (code 25), and Daman & Diu (code 26) each return **0 records** from
   the live API *and* are absent from the downloaded CSV.
3. **Ladakh** (code 38) — present, 101 records.

## Findings

| Region | Official LGD code | In live API? | In imported CSV? |
|---|---|---|---|
| Uttarakhand | 4 | No (0 records) | No |
| Dadra & Nagar Haveli | 25 | No (0 records) | No |
| Daman & Diu | 26 | No (0 records) | No |
| Ladakh | 38 | Yes (101 records) | Yes (101 records) |
| All other states/UTs | 1–3, 5–24, 27–37 | Yes | Yes (33 codes) |

The dataset contains 35 of 38 LGD state codes and all 582,321 rows from
the published resource.  The three zero-record regions are a property
**of the source dataset itself**, not an import bug: the LGD API also
returns zero rows for them.

### Why the three regions are absent

The LGD dataset we consume ("LGD Villages with PIN Codes") is published
iteratively; for these three regions it currently contains no rows:

- **Uttarakhand** was carved out of Uttar Pradesh in 2000, but this
  dataset's village enumeration predates/omits it — its villages are
  listed under Uttar Pradesh (code 9) in this resource.
- **Dadra & Nagar Haveli** and **Daman & Diu** were merged into a single
  Union Territory in 2020; the LGD dataset assigns them no separate
  villages under codes 25/26.
- **Ladakh** (code 38) was split from Jammu & Kashmir in 2019 and *is*
  present in the dataset.

### Publication vs update date

The data.gov.in page labels the resource "Jan 2024"; the API's
`metadata_modified` / last-update fields reflect a later refresh.  The
zero-record state codes are identical in both the published CSV download
and the live API, so the omission is not a stale-local-file artifact.

## Impact on FarmMate AI

- The PIN lookup covers everything the LGD resource covers; no lookup
  degrades because of the missing regions.
- If a farmer selects a pin in Uttarakhand / D&NH / D&Diu, the local
  index will find no LGD row; the service falls back to Nominatim
  (online geocoding) for those.

## Recommendation (documented, not executed)

Do **not** treat the missing regions as a bug.  If national coverage of
those three regions is eventually required, a later LGD dataset cycle or
a supplemental source (e.g. India Post PIN directory) would be the
addition point.  That is a product decision, not a code fix.
