# REA-04: Empirical Verification & Benchmarks of Implemented Subsystems (Phases 1–3)

## 1. What Was Investigated
Empirical performance, correctness, and static hygiene of the already-implemented backend modules (`geospatial`, `security` Argon2id, `qr_service`, `order_lifecycle`, and Next.js bundle sizes).

## 2. Why It Was Investigated
To validate with measured evidence—rather than assumptions—that server-side polygon validation, password hashing, QR code generation, and frontend bundles meet commercial latency and payload targets.

## 3. Sources & Tools Used
- Python micro-benchmark run inside `c:\Flutter\resturant\backend\.venv` on Windows 11 (`Python 3.11.9`, `Shapely 2.0.6`, `pwdlib[argon2] 0.2.1`, `qrcode 8.0`, `Pillow 13.0.0`).
- `pytest` (`20` tests), `ruff`, `vitest` (`3` tests), `next build` (`Next.js 15.5.12`), and `impeccable detect`.

## 4. What Was Discovered
- **Geospatial Point-in-Polygon:** `1,000` `Polygon.covers(Point)` evaluations completed in `2.56 ms` (`2.56 µs` per check). On PostgreSQL + PostGIS with GIST spatial indexing on `delivery_zones.boundary`, single-point `ST_Covers` lookups will likewise stay sub-millisecond at single/multi-restaurant scale.
- **Password Hashing (Argon2id):** `hash_password` took `56.95 ms` and `verify_password` took `54.92 ms`. This sits squarely in the recommended interactive authentication sweet spot (~50–150 ms): strong brute-force resistance while supporting ~18 logins/sec per core (well above `10/minute` auth rate limit).
- **Printable QR Generation:**
  - `render_printable_qr_png` (branded dark header + centered QR + scan prompt) took `24.04 ms` and produced a `6,314 byte` PNG.
  - `render_qr_svg` took `7.58 ms` and produced a `13,191 byte` vector SVG.
  - Both are fast enough to generate on demand in `< 25 ms` without needing pre-rendered blob storage.
- **Customer Website Bundle Footprint:** First-load JS across all 10 App Router routes ranged from `104 kB` to `115 kB` (`checkout` with lazy-loaded Leaflet map: `114 kB` initial + dynamic client chunk), keeping mobile 4G initial loads fast.

## 5. What Could Not Be Verified
- Live PostgreSQL 16 + PostGIS 3.4 `EXPLAIN ANALYZE` query latency (pending local Docker/PostgreSQL installation).

## 6. Alternatives Considered
- Pre-generating and storing QR images on disk vs generating on demand (`GET /owner/tables/{id}/qr-image`): at `24.04 ms` PNG / `7.58 ms` SVG on demand, dynamic rendering avoids stale cached images whenever a restaurant renames or rotates a table QR token.

## 7. Technical Findings
- SQLite unit-test compatibility stubs in `tests/conftest.py` (`GeomFromEWKT`, `AsEWKB`, `ST_AsEWKB`, `CreateSpatialIndex`) allow running fast deterministic API + Shapely polygon tests without requiring Docker in CI, while `test_postgis_query_compiles_with_st_covers` guarantees the PostgreSQL codepath emits `ST_Covers(delivery_zones.boundary, ST_SetSRID(ST_MakePoint(...), 4326))`.

## 8. Recommended Implementation
- Keep on-demand QR image generation with `Cache-Control: no-store` on `/owner/tables/{id}/qr-image`.
- Run `EXPLAIN ANALYZE` on `ST_Covers` once Docker PostgreSQL + PostGIS is started in Phase 6 verification.

## 9. Testing & Benchmark Results (Measured `2026-12-07`)
- `GEO_1000_COVERS_MS=2.56` (`1000/1000` hits)
- `ARGON2_HASH_MS=56.95`, `ARGON2_VERIFY_MS=54.92`
- `QR_PNG_MS=24.04` (`6,314 bytes`), `QR_SVG_MS=7.58` (`13,191 bytes`)
- Backend suite: `20 passed`; `ruff check`: `All checks passed!`; Customer Web: `3 passed` (`vitest`), `10/10` routes built (`Next.js 15.5.12`), `impeccable detect`: `[]`.
