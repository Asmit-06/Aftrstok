# LoopKitchen · Project Tracker

**Stack:** Python 3.11+ · FastAPI · SQLAlchemy 2.0 (async) · PostgreSQL 15+ · Uvicorn (1 worker)  
**Goal:** Pass `scripts/golden_path.py` 3 times in a row (live, `FORCE_AI_FALLBACK`, and `FORCE_OSRM_FALLBACK`) before touching P2.

---

## Status Legend
- `[ ]` Not started
- `[/]` In progress
- `[x]` Done & verified

---

## Phase 0 · Foundation & Scaffolding (`03`, `04`, `05`)
- [x] Folder structure created (`app/core`, `app/models`, `app/modules`, `app/ws`, `scripts`, `tests`)
- [x] `app/config.py`: `Settings` (env vars, `QR_HMAC_SECRET >= 32` check) + `RULES` (pricing, BOM ratios, thresholds)
- [x] `app/core/db.py`: async engine, `expire_on_commit=False`, `unit_of_work` (with shared advisory lock)
- [x] `app/core/errors.py`: `AppError`, `ErrorCode` enum, 4 global exception handlers (uniform error shape)
- [x] `app/core/security.py`: HMAC `sign_bin_id` / `verify_bin_sig` / `require_valid_qr_sig`, 7-step Pillow image pipeline, sliding-window rate limiter, security headers + `?sig=` redaction middleware
- [x] `app/core/hub.py` & `app/core/telemetry.py`: in-memory WS hub (20 s PING), 200-line log ring buffer
- [x] `app/core/resilience.py`: `CircuitBreaker`, `asyncio.wait_for` helpers
- [x] `app/models/` + Alembic `0001_initial`: all 10 tables, `VARCHAR` + `CHECK` enums, partial indexes, `naming_convention`
- [x] `app/modules/system/seed.py` & `scripts/seed.py`: `restore_seed_state()` with deterministic UUIDs (12 kitchens, 3 buyers, 16 bins, 16 genesis audits, K01 wallet history)
- [x] `Dockerfile` & `docker-compose.yml`: `alembic upgrade head` → `seed --if-empty` → `uvicorn --workers 1`

---

## Phase 1 · Mode 1 Core: QR, Bin State Machine & Kitchens (`06`)
- [x] `app/modules/bins/state_machine.py`: `ALLOWED_TRANSITIONS`, `transition()` (with `version` guard + audit append), `reset_to_empty()`
- [x] `GET /api/v1/kitchens/{id}/bins` (computes signed `qr_url`)
- [x] `GET /api/v1/scan/{bin_id}?sig=` (7-state decision table + `SCAN_OPENED`)
- [x] `POST /api/v1/scan/{bin_id}/pickup?sig=` (idempotent, advisory sequence check, atomic completion + payout + reset)
- [x] Unit tests: all legal & illegal transitions, `403 INVALID_QR_SIGNATURE` before DB lookup

---

## Phase 2 · Mode 1 Supply & Trust: POS Sync & AI Purity (`07`)
- [x] `app/modules/pos/bom.py`: BOM ratio engine (sum then round to 2 dp, `ignored_items[]`)
- [x] `POST /api/v1/pos/sync` (`Idempotency-Key`, skips non-accepting bins, `94` orange juices = `15.04 kg`)
- [x] `app/assets/samples/manifest.json` + 4 demo sample JPEGs (`citrus_clean`, `citrus_contaminated`, `coffee_clean`, `oil_clean`)
- [x] `app/modules/purity/gemini_client.py`: `google-genai` async call, 3.5 s timeout, 1 retry `< 1.5 s`, circuit breaker, prompt-injection hardening
- [x] `POST /api/v1/scan/{bin_id}/verify`: 2-transaction `QC_PENDING` flow, `(bin_id, image_hash)` idempotency, `STALE_VERIFICATION`, `CATEGORY_MISMATCH`, fallback chain → `503 AI_UNAVAILABLE`
- [x] Integration tests: POS idempotency, contaminated → fixed loop, `FORCE_AI_FALLBACK=true`

---

## Phase 3 · Mode 2: Live Pool, Spatial Pooling & Routing (`08`)
- [x] `app/core/geo.py`: Haversine distance, nearest-neighbor TSP fallback, axis-order helpers (`lat,lng` ↔ `lng,lat` ↔ GeoJSON)
- [x] `GET /api/v1/pool/summary` (derived query on `VERIFIED_PURE`, all 3 categories always returned)
- [x] `app/modules/orders/pooling.py`: distance-ranked greedy whole-bin selection + `engine_telemetry`
- [x] `app/modules/routing/`: OSRM `/trip` (2 s timeout, no retry) + `LOCAL_FALLBACK` + CO2 estimates
- [x] `POST /api/v1/orders`: `tx1` (`FOR UPDATE SKIP LOCKED`, price snapshot, `POOLED`) → external route → `tx2` (`ROUTED`)
- [x] `GET /api/v1/orders/{id}` and `GET /api/v1/orders/{id}/route`
- [x] `scripts/concurrency_test.py`: 2 simultaneous orders → 1 `201`, 1 `409 INSUFFICIENT_SUPPLY`

---

## Phase 4 · Proof, Wallet, ESG & Demo Ops (`09`)
- [x] `app/modules/ledger/service.py`: SHA-256 hash chain (string-only numbers in `meta`) + `GET /api/v1/bins/{bin_id}/ledger/verify`
- [x] `app/modules/wallet/`: `credit_order_payouts()`, derived `GET /api/v1/kitchens/{id}/wallet`
- [x] `GET /api/v1/kitchens/{id}/esg-report` (`document_label: "SAMPLE"`, per-bin chain proofs)
- [x] `POST /api/v1/system/reset-demo` (`RESET_ENABLED`, 3/min limit, exclusive advisory lock, `< 1 s`, `DEMO_RESET`)
- [x] `GET /api/v1/system/health` (`warming_up` → `ready`, DB, AI breaker, routing)
- [x] `app/modules/system/sweeper.py`: 10 s background task reverting `QC_PENDING > 30 s` to `qc_prev_state`
- [x] `app/ws/router.py`: `/api/v1/ws/events` and `/api/v1/system/logs/stream` (Origin check, 10/IP cap, redaction)

---

## Phase 5 · Verification, Docs & Deploy (`01`, `03`, `09`)
- [x] `scripts/golden_path.py` passes **3 consecutive times** (exact numbers: `50.04 kg`, `₹1000.80`, `₹1470.60`, `₹392.16`)
- [x] Golden path passes with `FORCE_AI_FALLBACK=true`
- [x] Golden path passes with `FORCE_OSRM_FALLBACK=true`
- [x] `/docs` Swagger UI verified: tags, examples, stable operation IDs
- [ ] Deployed to host (1 instance, 1 worker) + Flutter Web URL in `ALLOWED_ORIGINS` & `PUBLIC_FRONTEND_URL`
- [x] `README.md` complete: architecture diagram, "simulated vs real" table, `golden_path.py` output, `<= 3` setup commands