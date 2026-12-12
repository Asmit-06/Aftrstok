# 03 · Architecture & Tech Stack
**Project:** LoopKitchen
**Depends on:** `01_PRD.md`, `02_APP_FLOW.md`
**Feeds into:** 04 (schema), 05 (security), 06-09 (feature specs), and the frontend docs

---

## 1. Purpose & Scope

This document fixes the **technical decisions** so no one debates them mid-build:

- Final stack and why
- Folder structure and module boundaries
- Configuration, environment variables and business constants
- The error-handling convention (shared by backend and Flutter)
- Resilience patterns (timeout, circuit breaker, fallback, idempotency, sweeper)
- Realtime infrastructure
- The **Frontend Contract** (what Flutter can rely on)
- Deployment and verification plan

It does NOT define table columns (04), security rules (05) or per-feature logic (06-09).

---

## 2. Final Tech Stack

| Layer | Choice | Why | Rejected alternative |
|---|---|---|---|
| Language | **Python 3.11+** | Team choice, strong typing via Pydantic | |
| Web framework | **FastAPI** | Auto OpenAPI/Swagger, native WebSocket, Pydantic v2 | Flask (no async or schema docs) |
| Server | **Uvicorn, exactly 1 worker** | The in-memory WS hub needs a single process (see 4.1) | Gunicorn multi-worker |
| ORM | **SQLAlchemy 2.0 (async)** + **asyncpg** | `FOR UPDATE SKIP LOCKED`, explicit transactions | Sync ORM (blocks the event loop during AI/OSRM waits) |
| Migrations | **Alembic** | Standard | `create_all()` (not repeatable) |
| Database | **PostgreSQL 15+** (Neon or Supabase) | Row locks, advisory locks, JSONB | SQLite (no real locking, which breaks the concurrency demo) |
| Validation | **Pydantic v2** + **pydantic-settings** | Same lib validates API bodies, config and AI output | |
| AI | **Gemini Flash** via official `google-genai` SDK, structured JSON output | Cheap, fast, vision-capable | |
| HTTP client | **httpx (async)** | Timeouts, used for OSRM | `requests` (blocking) |
| Image handling | **Pillow** | Validate and downscale before sending to Gemini (lower latency) | |
| Routing | **OSRM public** `/trip` + local nearest-neighbor fallback | Free, no key | Google Maps (key and billing) |
| Realtime | **FastAPI WebSocket** (in-memory hub) | Flutter-friendly (`web_socket_channel`) | SSE (awkward in Dart) |
| Tests | **pytest + pytest-asyncio + httpx.AsyncClient** | | |
| Lint/format | **ruff** | One tool | |
| Packaging | **Docker + docker-compose** | "One command" setup for judges | |
| Backend host | **Render / Railway / Fly.io** (Docker) | Must support long-lived WebSockets | Vercel/Netlify functions (no WS) |
| Frontend host | **Vercel / Netlify / Firebase Hosting** (static Flutter Web) | HTTPS required for camera | |

Version-pin everything in `requirements.txt`. Check the current Gemini model name before the event
and keep it in an env var, never in code.

---

## 3. High-Level Architecture

```mermaid
flowchart TB
    subgraph Clients["Clients (Flutter Web / phone browser)"]
        DASH[Dashboard: Mode 1 and Mode 2]
        SCAN["Scan page /scan/:binId"]
        TERM[Telemetry terminal]
    end

    subgraph API["FastAPI process (1 worker)"]
        MW[Middleware: request-id, CORS, rate limit, error handler]
        RT[Routers: thin, validation only]
        SV[Services: business logic]
        SM[Bin State Machine: transition]
        HUB[WS Hub: in-memory]
        SWP[Sweeper task: QC_PENDING timeout]
        RES[Resilience: timeout, breaker, cache, idempotency]
    end

    subgraph Ext["External (all have fallbacks)"]
        GEM[Gemini Vision]
        OSRM[OSRM public]
    end

    DB[(PostgreSQL)]

    DASH -- REST --> MW
    SCAN -- REST multipart --> MW
    DASH <-- WS events --> HUB
    TERM <-- WS logs --> HUB
    MW --> RT --> SV --> SM --> DB
    SV --> RES
    RES -. "timeout 3.5s, breaker" .-> GEM
    RES -. "timeout 2s" .-> OSRM
    SV --> HUB
    SWP --> SM
```

---

## 4. Key Architectural Decisions

| # | Decision | Reason | Consequence |
|---|---|---|---|
| 4.1 | **Single Uvicorn worker** | The WS hub and circuit breaker state live in memory. Multi-worker would split them. | Do not scale horizontally. This is fine for a demo. Document it in the README. |
| 4.2 | **Async everywhere** | AI and OSRM waits must not block other requests | No sync DB or `requests` calls in handlers |
| 4.3 | **No external call inside a DB transaction** | A slow Gemini or OSRM must never hold row locks | Verify flow uses `QC_PENDING` as the lock. The route is computed after the order commit. |
| 4.4 | **Events are emitted only after commit** | Clients must never see an event for data that rolled back | Per-request event collector (Section 7) |
| 4.5 | **The pool is a query, not a table** | No counter to drift | One aggregate query, indexed |
| 4.6 | **One `transition()` function mutates bin state** | The state machine can't be bypassed, and every change is audited | Endpoints never assign `bin.state` directly |
| 4.7 | **QR signature is computed, not stored** | `HMAC(secret, bin_id)` is deterministic, so reset keeps QR codes valid and there is no column to leak | Rotating `QR_HMAC_SECRET` invalidates old QR codes |
| 4.8 | **REST is the source of truth, WS is a hint** | A dropped socket must not break the UI | Every WS event has a REST equivalent |
| 4.9 | **Business constants live in one place** (`config.py`) | PRD section 6 requires it | Pricing, ratios, thresholds are never hard-coded in logic |
| 4.10 | **Seeded AI verdicts live in a repo manifest, not the DB** | The reset endpoint can wipe the DB without ever deleting the demo fallback | Manifest loaded into memory at startup |

---

## 5. Folder Structure

```
loopkitchen-backend/
├── app/
│   ├── main.py                  # app factory, lifespan, routers, handlers
│   ├── config.py                # Settings (env) + RULES (business constants)
│   │
│   ├── core/
│   │   ├── db.py                # async engine, session factory, unit_of_work
│   │   ├── errors.py            # AppError, error-code registry, handlers
│   │   ├── context.py           # RequestContext (session, events, request_id)
│   │   ├── events.py            # Event model, EventCollector
│   │   ├── hub.py               # WebSocket connection registry + broadcast
│   │   ├── telemetry.py         # emit(component, message, duration_ms)
│   │   ├── resilience.py        # CircuitBreaker, with_timeout
│   │   ├── idempotency.py       # begin/replay/store helpers
│   │   ├── security.py          # HMAC sign/verify, image magic-byte check
│   │   └── geo.py               # haversine, nearest-neighbor TSP
│   │
│   ├── models/                  # SQLAlchemy models (all in one package, see file 04)
│   │   ├── kitchen.py  bin.py  buyer.py  order.py
│   │   ├── audit.py  wallet.py  idempotency.py  ai_cache.py
│   │   └── enums.py
│   │
│   ├── modules/
│   │   ├── kitchens/    router.py service.py schemas.py
│   │   ├── bins/        router.py service.py schemas.py state_machine.py   # file 06
│   │   ├── pos/         router.py service.py schemas.py bom.py              # file 07
│   │   ├── purity/      router.py service.py schemas.py gemini_client.py    # file 07
│   │   ├── pool/        router.py service.py schemas.py                     # file 08
│   │   ├── orders/      router.py service.py schemas.py pooling.py          # file 08
│   │   ├── routing/     service.py osrm_client.py                           # file 08
│   │   ├── ledger/      service.py                                          # file 09
│   │   ├── wallet/      router.py service.py schemas.py                     # file 09
│   │   └── system/      router.py service.py seed.py sweeper.py             # file 09
│   │
│   ├── assets/samples/          # demo images + manifest.json (hash → verdict)
│   └── ws/                      # WS endpoints (events, logs)
│
├── alembic/  alembic.ini
├── scripts/
│   ├── seed.py                  # idempotent seed (also used by reset)
│   ├── golden_path.py           # runs the full demo against any base URL
│   └── concurrency_test.py      # two simultaneous orders, one wins
├── tests/
├── docs/                        # these .md files
├── Dockerfile  docker-compose.yml
├── requirements.txt  .env.example  README.md
```

---

## 6. Module Boundaries & Dependency Rules

```
routers ──▶ services ──▶ core/*  and  models/*
              │
              └──▶ other modules' SERVICES only (never their routers or models' internals)
```

| Rule | Detail |
|---|---|
| **Routers are thin** | Parse and validate input, call one service function, return a schema. No SQL, no business logic. |
| **Services own logic** | All rules from PRD section 6 and the flows from file 02 live here. |
| **Only `bins/state_machine.py` changes bin state** | Everything else calls `transition(bin, to_state, actor, meta)`. |
| **Only `ledger` writes audit and wallet rows** | `transition()` calls `ledger.append_audit()`. Order completion calls `wallet.credit()`. |
| **Allowed cross-module calls** | `orders → pool, routing, bins, ledger, wallet`; `purity → bins`; `pos → bins`; `system → everything` (reset and seed only). |
| **No circular imports** | If two modules need each other, move the shared piece into `core/`. |
| **Schemas are per module** | Pydantic request and response models live in the module. DB models live in `models/`. Never return an ORM object from an endpoint. |
| **Actors are an enum** | `POS_WEBHOOK, KITCHEN_SCAN, AI_GATEKEEPER, BUYER_ORDER, DRIVER_SCAN, SYSTEM`. |

---

## 7. Request Lifecycle & Transaction Pattern

Every request gets a `RequestContext`: `{request_id, session, events}`.

```python
# core/db.py  (sketch)
@asynccontextmanager
async def unit_of_work(ctx):
    async with ctx.session.begin():      # BEGIN ... COMMIT / ROLLBACK
        yield ctx.session
    await ctx.events.flush(hub)          # only reached after a successful COMMIT
```

An exception inside the block rolls back and skips `flush`, so **events from failed transactions are
discarded automatically**.

### Transaction rules (the common bugs)
1. **Every DB access happens inside a `unit_of_work`.** A stray read outside one triggers SQLAlchemy
   autobegin, and the next `begin()` raises "transaction already begun".
2. `expire_on_commit=False` on the session factory (the async session can't lazy-load after commit).
3. **A request may have several sequential units of work.** The verify flow has two:
   tx1 sets `QC_PENDING`, then the AI call runs with **no transaction open**, then tx2 stores the verdict.
4. Row locks (`with_for_update`) are always taken in a stable order (ordered by `id`) to avoid deadlocks.
5. Services receive `ctx`, and never create their own sessions. The exceptions are the sweeper and the seeder.

---

## 8. Configuration

### 8.1 Environment variables (`.env.example`)

| Variable | Default | Purpose |
|---|---|---|
| `APP_ENV` | `demo` | `dev` / `demo` / `prod`. Controls log verbosity and the reset toggle. |
| `DATABASE_URL` | none | `postgresql+asyncpg://user:pass@host/db?ssl=require` |
| `PUBLIC_FRONTEND_URL` | none | Base of the Flutter app. QR links are built as `{url}/scan/{bin_id}?sig=...` |
| `ALLOWED_ORIGINS` | `http://localhost:*` | Comma-separated CORS origins (include the Flutter Web URL) |
| `QR_HMAC_SECRET` | none | 32+ random bytes. **Required** (the app refuses to start without it). |
| `GEMINI_API_KEY` | none | If empty, the AI client starts with the breaker open (fallback-only mode) |
| `GEMINI_MODEL` | configurable | Model id string, kept out of code |
| `AI_TIMEOUT_SECONDS` | `3.5` | Hard cap per Gemini call |
| `BREAKER_FAILURE_THRESHOLD` | `3` | Consecutive failures before opening |
| `BREAKER_OPEN_SECONDS` | `60` | How long the breaker stays open |
| `OSRM_BASE_URL` | `https://router.project-osrm.org` | Swappable for a self-hosted instance |
| `OSRM_TIMEOUT_SECONDS` | `2.0` | Hard cap per route call |
| `QC_PENDING_TIMEOUT_SECONDS` | `30` | Sweeper threshold |
| `MAX_UPLOAD_MB` | `5` | Image size cap |
| `RATE_LIMIT_PER_MIN` | `60` | Per-IP limit (details in file 05) |
| `RESET_ENABLED` | `true` | Allows `POST /system/reset-demo`. Set it to `false` for any non-demo deployment. |
| `FORCE_AI_FALLBACK` | `false` | **Test switch.** Skip Gemini, use the cache only. |
| `FORCE_OSRM_FALLBACK` | `false` | **Test switch.** Skip OSRM, use the local router. |
| `LOG_LEVEL` | `INFO` | |

The two `FORCE_*` switches let you **prove** the fallbacks work before the demo. Flip them,
run `scripts/golden_path.py`, and the demo must still pass.

### 8.2 Business constants (`RULES`, from PRD section 6)

```python
# config.py (shape only)
RULES = Rules(
    purity_threshold=95.0,
    prices={  # INR per kg
        "CITRUS_PEEL":    Price(buyer=20, kitchen_payout=15, disposal_fee_saved=4),
        "COFFEE_GROUNDS": Price(buyer=12, kitchen_payout=8,  disposal_fee_saved=4),
        "USED_OIL":       Price(buyer=50, kitchen_payout=40, disposal_fee_saved=5),
    },
    waste_ratios_kg_per_item={  # BOM defaults
        "espresso_coffee": ("COFFEE_GROUNDS", 0.018),
        "fresh_orange_juice": ("CITRUS_PEEL", 0.160),
        "fried_item": ("USED_OIL", 0.025),
    },
    diversion_factor_kgco2_per_kg=...,   # illustrative
    transport_factor_kgco2_per_km=...,   # illustrative
    oil_kg_per_litre=0.92,
)
```

---

## 9. Error Handling Convention

### 9.1 Success responses
Returned **unwrapped**: the JSON body is the resource itself, with no `{data: ...}` envelope.

### 9.2 Error body (always this shape, for every status ≥ 400)

```json
{
  "error": {
    "code": "INSUFFICIENT_SUPPLY",
    "message": "Only 35.0 kg available",
    "details": { "available_kg": 35.0, "shortfall_kg": 15.0 },
    "request_id": "b3f1c2e0-..."
  }
}
```

FastAPI's default 422 and HTTPException bodies are **overridden** so Flutter has exactly one error
parser. Four handlers are required: `AppError`, `RequestValidationError → VALIDATION_ERROR`,
Starlette `HTTPException`, and a catch-all `Exception → INTERNAL_ERROR` (log the traceback, return
no internals).

### 9.3 Error code registry

| Code | HTTP | When |
|---|---|---|
| `VALIDATION_ERROR` | 422 | Body, query or path failed validation. `details.fields[]`. |
| `IDEMPOTENCY_KEY_REQUIRED` | 400 | Missing header on POS sync |
| `IDEMPOTENCY_KEY_REUSED` | 422 | Same key, different payload |
| `INVALID_QR_SIGNATURE` | 403 | Bad or missing `sig`. Leaks nothing. |
| `KITCHEN_NOT_FOUND` / `BIN_NOT_FOUND` / `BUYER_NOT_FOUND` / `ORDER_NOT_FOUND` | 404 | |
| `ILLEGAL_STATE_TRANSITION` | 409 | The move isn't in the transition table. `details: {from, to}`. |
| `INSUFFICIENT_SUPPLY` | 409 | `details: {available_kg, shortfall_kg}` |
| `UNSUPPORTED_IMAGE_TYPE` | 415 | Not JPEG, PNG or WebP (magic-byte check) |
| `IMAGE_TOO_LARGE` | 413 | Over `MAX_UPLOAD_MB` |
| `AI_UNAVAILABLE` | 503 | Gemini failed **and** no cache hit. `details.retry_after`. |
| `RATE_LIMITED` | 429 | |
| `RESET_DISABLED` | 403 | `RESET_ENABLED=false` |
| `INTERNAL_ERROR` | 500 | Unexpected |

Codes are `UPPER_SNAKE`, defined once in `core/errors.py` as an enum. **Never** invent an
inline string. Files 06-09 may add codes, but they must be added to this table.

---

## 10. Resilience Patterns

| Pattern | Where | Spec |
|---|---|---|
| **Hard timeout** | Gemini, OSRM | `asyncio.wait_for` around every external call. The SDK's own timeout is not trusted. |
| **Circuit breaker** | Gemini only | States `CLOSED → OPEN → HALF_OPEN`. Opens after 3 consecutive failures, stays open 60 s, then allows one trial call. A success closes it, a failure re-opens it. Hand-written (about 30 lines), with the state exposed in `/system/health`. |
| **Retry** | Gemini | At most **1** retry, and only if elapsed time < ~1.5 s. Never retry on a 4xx other than 429. Never retry OSRM (fall back instead). |
| **Fallback chain (AI)** | verify | live Gemini → seeded manifest by `image_hash` → DB cache of previous live results → `503 AI_UNAVAILABLE`. **Never fabricate a verdict.** |
| **Fallback chain (route)** | orders | OSRM `/trip` → local nearest-neighbor with straight-line geometry. Response carries `source`. |
| **Idempotency** | POS sync, verify, pickup | See 10.1 |
| **Sweeper** | `QC_PENDING` | Background task every 10 s. Finds bins stuck > 30 s and calls `transition(→ FILLING, actor=SYSTEM)`, which writes the audit row. |
| **Advisory lock** | reset | `pg_advisory_xact_lock(<const>)`. Reset and order creation both take it, so they serialize. |
| **Warm-up** | startup | On boot, run migrations, run the idempotent seed if empty, then `SELECT 1`. `/system/health` reports `warming_up` until done. |
| **Graceful degradation flags** | health | `/system/health` shows `{db, ai: closed/open/forced_fallback, routing: osrm/fallback}` |

### 10.1 Idempotency design

- Client sends `Idempotency-Key` (a UUID) on `POST /pos/sync`.
- Server stores `(key, endpoint, request_hash, status_code, response_json, created_at)` in the same
  transaction as the business change.
- **Same key and same payload hash:** return the stored response with `replayed: true`.
- **Same key and different payload:** 422 `IDEMPOTENCY_KEY_REUSED`.
- Verify and pickup need no header. They derive natural keys instead:
  verify is keyed by `(bin_id, image_hash)` and pickup is idempotent by state (already `IN_TRANSIT` → 200 with `already_confirmed: true`).
- Keys are wiped on reset.

---

## 11. Realtime Infrastructure

| Item | Spec |
|---|---|
| Endpoints | `/api/v1/ws/events` (domain events) and `/api/v1/system/logs/stream` (terminal lines) |
| Hub | In-memory set of connections per channel. `broadcast(event)` sends to all and silently drops dead sockets. |
| Message format | Exactly as file 02, section 12: `{event, ts, data}` |
| Heartbeat | Server sends `{"event":"PING"}` every 20 s. Client replies or the server drops it after 2 missed beats. This prevents proxies from killing idle sockets. |
| On connect | Events channel: send `{"event":"HELLO","data":{"server_time":...}}`. Logs channel: replay the last 200 buffered lines. |
| Back-pressure | A client that can't keep up (send timeout 1 s) is dropped. It never blocks other clients. |
| Delivery | At-most-once. The client must refetch via REST on reconnect. |
| No auth | Read-only broadcast of demo data (see file 05). |

---

## 12. Observability & Telemetry

`telemetry.emit(component, message, duration_ms=None, level="INFO")` does three things:
(1) writes a structured JSON log line, (2) appends to the 200-line ring buffer, and (3) broadcasts it on
the logs channel.

Standard component tags (so the terminal looks consistent):
`HMAC-AUTH`, `POS-BOM`, `GEMINI-VISION`, `AI-CACHE`, `BREAKER`, `POSTGRES-TX`, `POOLING`,
`OSRM`, `ROUTE-FALLBACK`, `LEDGER`, `WALLET`, `SWEEPER`, `SYSTEM`.

Example lines:
```
[12:01:03] HMAC-AUTH    QR signature verified for bin 7f3a… (2 ms)
[12:01:05] GEMINI-VISION purity=98.4 grade=COSMETIC_A source=LIVE (1840 ms)
[12:01:20] POSTGRES-TX  locked 4 bins (50.04 kg) FOR UPDATE SKIP LOCKED (14 ms)
```

Every request logs `request_id`, `method`, `path`, `status`, `duration_ms`. Never log the API key,
the HMAC secret, `sig` values or image bytes.

---

## 13. Frontend Contract (what Flutter can rely on)

| Topic | Contract |
|---|---|
| **Base URL** | `--dart-define=API_BASE_URL=https://host` at build time. All REST under `/api/v1`. |
| **WebSocket URL** | Same host, `wss://host/api/v1/ws/events` and `wss://host/api/v1/system/logs/stream` |
| **Content type** | JSON everywhere, except the verify endpoint (multipart) |
| **IDs** | UUID strings |
| **Timestamps** | ISO-8601 UTC with `Z` |
| **Quantities** | kg as a JSON number, rounded to 2 dp |
| **Money** | INR as a JSON number, rounded to 2 dp (stored as `NUMERIC(12,2)`) |
| **Enums** | `UPPER_SNAKE` strings, exactly as defined in file 04 |
| **Errors** | The single shape in section 9.2. Branch on `error.code`, never on message text. |
| **Idempotency** | Send `Idempotency-Key: <uuid>` on `POST /pos/sync`. Generate it once per button press and reuse it on a retry. |
| **Image upload** | `multipart/form-data`, field `image` (bytes), or the form field `sample_id`. Max 5 MB. On web use `image_picker`'s bytes (`XFile.readAsBytes()`), not file paths. |
| **QR URL** | The backend returns `qr_url` for each bin: `{PUBLIC_FRONTEND_URL}/scan/{bin_id}?sig=…`. Flutter renders it with `qr_flutter` and never builds it itself. |
| **Deep links** | Use `go_router` with `usePathUrlStrategy()`. Host rewrites every path to `index.html` (Vercel: `rewrites`; Netlify: `_redirects`; Firebase: `rewrites`). |
| **Scan page** | Reads `bin_id` and `sig` from the URL, then calls `GET /scan/{bin_id}?sig=`. Renders UI purely from the returned `action`. |
| **Realtime fallback** | On socket close: reconnect with backoff (1 s, 2 s, 4 s, max 10 s). While disconnected, poll `/pool/summary` and `/kitchens/{id}/bins` every 3 s. After reconnecting, refetch once. |
| **Cold start** | If `/system/health` returns `warming_up` or the first request exceeds 5 s, show a "Waking the server…" state, not an error. |
| **CORS** | The backend allows the headers `Content-Type, Idempotency-Key` and exposes `X-Request-ID`. |
| **Dart client** | Optional: generate from `/openapi.json` with `openapi-generator` (`dart-dio`). **Hand-write the multipart verify call** (generators handle web multipart poorly). Operation ids are stable (section 14). |

---

## 14. API Documentation (OpenAPI)

- Swagger at `/docs`, ReDoc at `/redoc`, schema at `/openapi.json`.
- **Tags** per module: `Kitchens`, `Bins & Scan`, `POS`, `Pool`, `Orders`, `Ledger & Wallet`, `System`.
- **Stable operation ids:** set `generate_unique_id_function = lambda route: route.name`, and name every
  route function clearly (`create_order`, `get_pool_summary`). This gives clean Dart method names.
- Every endpoint has `summary`, `description`, at least one request and response **example**
  (via `json_schema_extra`), and documents its error codes under `responses=`.
- The `/docs` page must work with **zero setup**. Seeded kitchen and bin IDs are listed in the README so a judge can try
  endpoints directly.

---

## 15. Deployment Plan

### 15.1 Local (judges and teammates)
```bash
cp .env.example .env          # set QR_HMAC_SECRET and GEMINI_API_KEY
docker compose up --build     # api + postgres; migrations and seed run automatically
# open http://localhost:8000/docs
```

### 15.2 Hosted demo

| Piece | Host | Notes |
|---|---|---|
| API | Render / Railway / Fly.io (Docker) | **1 instance, 1 worker.** The platform must allow WebSockets. |
| DB | Neon or Supabase Postgres | See 15.3 |
| Flutter Web | Vercel / Netlify / Firebase Hosting | HTTPS (needed for camera) and an SPA rewrite rule |

### 15.3 Database connection gotchas
- With **asyncpg**, use `?ssl=require` (not `sslmode=`).
- Prefer the **direct (non-pooled)** connection string. If you must use a transaction-mode pooler
  (pgbouncer), set `statement_cache_size=0` in the engine's `connect_args`.
- `pg_advisory_xact_lock` is safe with poolers, but session-level advisory locks are not, so use only the `xact` variant.
- Free-tier DBs sleep. Keep the first query cheap (`SELECT 1`) during warm-up.

### 15.4 Startup sequence (Docker entrypoint)
1. `alembic upgrade head`
2. `python -m scripts.seed --if-empty` (idempotent)
3. `uvicorn app.main:app --host 0.0.0.0 --port $PORT --workers 1`
4. Lifespan hook: load the sample manifest into memory, start the sweeper, mark health `ready`.

### 15.5 Keeping the demo alive
- Free API hosts sleep after idle time. Ping `/system/health` every 5 minutes with a free uptime monitor,
  and hit it manually 2 minutes before judging opens.
- Run `scripts/golden_path.py https://<live-url>` right before submission, and again after any redeploy.

---

## 16. Verification Tooling

| Tool | Purpose |
|---|---|
| `tests/` (pytest) | Unit tests for BOM math, state machine, pooling, HMAC. Integration tests for each flow in file 02. |
| `scripts/golden_path.py <base_url>` | Runs the 10-step trace from file 02 section 14 over real HTTP and prints PASS/FAIL per step. Works against local and hosted. |
| `scripts/concurrency_test.py` | Fires 2 simultaneous `POST /orders` for the same bins. Expects exactly one 201 and one 409. |
| `FORCE_AI_FALLBACK` / `FORCE_OSRM_FALLBACK` | Re-run the golden path with each switch set. It must still pass. |

Put the `golden_path.py` output in the README. It is a strong "this really works" signal for judges
who never open the app.

---

## 17. Requirements This File Places on Later Files

**For `04_DATABASE_SCHEMA.md`:**
- `bin.version` (optimistic concurrency), `bin.qc_started_at`, `bin.qc_prev_state`
- `bin.order_id` and `bin.locked_weight_kg` (the payout uses the weight at lock time)
- `idempotency_keys` table with `request_hash`, `response_json`
- `ai_verdict_cache` table (live results only, wiped on reset)
- Audit rows with `prev_hash` and `hash`, chained per bin
- Deterministic UUIDs for seeded kitchens, buyers and bins (stable across resets)
- Indexes: `(state, category)` for the pool query, plus geo columns `lat, lng`
- No stored QR signature column (computed, see 4.7)

**For `05_SECURITY.md`:** CORS origin list, WS origin check, rate-limit mechanism, image magic-byte
validation, secret handling, the `RESET_ENABLED` guard.

**For `06`-`09`:** use the error-code registry (section 9.3), the `unit_of_work` pattern (section 7)
and the telemetry tags (section 12). Open question carried to `07`: what happens when a sample image
for the wrong category is uploaded to a bin (proposed: reject with a 409 `CATEGORY_MISMATCH`).

---

## 18. Acceptance Checklist
- [ ] App refuses to start without `QR_HMAC_SECRET`
- [ ] `docker compose up` gives a working API with seeded data and no manual steps
- [ ] All errors, including 404, 405, 422 and 500, use the section 9.2 shape
- [ ] No handler imports `requests` or makes a sync DB call
- [ ] No Gemini or OSRM call happens inside `unit_of_work`
- [ ] Events fire only after commit (verified by a test that forces a rollback and expects no event)
- [ ] Nothing outside `state_machine.py` assigns `bin.state`
- [ ] Both `FORCE_*` switches work, and the golden path passes under each
- [ ] `/docs` shows tags, examples and stable operation ids
- [ ] WS reconnect works, and a REST refetch restores the correct UI state
- [ ] Health endpoint reports DB, AI breaker and routing source

---

## 19. Prompt Hint (for Antigravity / Cursor)
> "Read `01`, `02` and `03`. Scaffold the folder structure in section 5 exactly, with empty modules
> and the `core/` utilities fully implemented: `unit_of_work`, `AppError` plus all four handlers,
> `CircuitBreaker`, the WS hub with heartbeat, `telemetry.emit`, and HMAC sign/verify. Use
> SQLAlchemy 2.0 async with `expire_on_commit=False`. Run Uvicorn with one worker. Do not implement
> feature logic yet. Add the `/system/health` endpoint and a passing smoke test."