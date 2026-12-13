<div align="center">

<img src="docs/assets/banner.png" alt="Aftrstok banner" width="820">

<h1>Aftrstok</h1>

*Turn inedible commercial kitchen waste into verified, bulk-grade industrial raw material.*

[![Python](https://img.shields.io/badge/Python-3.11%2B-3776AB?style=for-the-badge&logo=python&logoColor=white)](https://www.python.org/)
[![FastAPI](https://img.shields.io/badge/FastAPI-0.115.6-009688?style=for-the-badge&logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-15%2B-4169E1?style=for-the-badge&logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Flutter](https://img.shields.io/badge/Flutter-Web-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev/)
[![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?style=for-the-badge&logo=docker&logoColor=white)](https://www.docker.com/)
[![Gemini](https://img.shields.io/badge/Gemini-2.5%20Flash-8E75B2?style=for-the-badge&logo=googlegemini&logoColor=white)](https://ai.google.dev/)
[![Tests](https://img.shields.io/badge/Tests-pytest--asyncio-0A9EDC?style=for-the-badge&logo=pytest&logoColor=white)](#testing)

[Live Demo](#quickstart) · [API Docs (`/docs`)](http://localhost:8000/docs) · [Architecture](#architecture) · [Golden Path](#the-golden-path)

</div>

<!-- TODO: add docs/assets/demo.gif (900px) once recorded locally -->

<details>
<summary><strong>Table of contents</strong></summary>

- [The Problem / Why Aftrstok](#the-problem--why-aftrstok)
- [Features](#features)
- [Architecture](#architecture)
- [The Golden Path](#the-golden-path)
- [Bin Lifecycle](#bin-lifecycle)
- [Data Model](#data-model)
- [Screenshots](#screenshots)
- [Tech Stack](#tech-stack)
- [Quickstart](#quickstart)
- [Configuration](#configuration)
- [API Reference](#api-reference)
- [Resilience & Engineering Notes](#resilience--engineering-notes)
- [Project Structure](#project-structure)
- [Testing](#testing)
- [Roadmap & Scope](#roadmap--scope)
- [Team & License](#team--license)

</details>

---

## 🔍 The Problem / Why Aftrstok

Commercial kitchens pay hauling fees to discard citrus peel, spent coffee grounds, and used cooking oil—materials that cosmetics, mushroom-farming, and biodiesel buyers actively purchase. Industrial buyers refuse to source from individual cafes because lots are small, unverified, and frequently contaminated with plastics or mixed waste, while chefs reject any workflow that adds manual data entry. Aftrstok connects both sides through a two-mode pipeline where **Mode 2 (Bulk Buyer)** structurally depends on **Mode 1 (Kitchen Supply)**: only bins that pass an AI vision purity check enter the live buyer pool.

> [!TIP]
> **Five-layer architecture:** Zero-effort POS BOM sync → HMAC-signed QR + Gemini Vision purity gatekeeper → `FOR UPDATE SKIP LOCKED` spatial pooling → OSRM milk-run routing → SHA-256 hash-chained audit ledger & derived wallet payouts.

| Dimension | Today | With Aftrstok |
|---|---|---|
| **Supply tracking** | Manual logs or guesswork | Idempotent POS webhook applies BOM waste ratios automatically |
| **Quality trust** | Unverified mixed bags | HMAC-signed QR scan + Gemini vision purity check (`≥ 95%`, zero contaminants) |
| **Lot size** | Too small for B2B buyers | Atomic spatial pooling (`FOR UPDATE SKIP LOCKED`) aggregates whole bins across nearby kitchens |
| **Collection** | Ad-hoc pickups | Single OSRM `/trip` milk-run route (with local nearest-neighbor fallback) and CO₂ estimate |
| **Proof & payout** | Paper receipts | Per-bin SHA-256 hash-chained audit ledger drives derived wallet payouts and sample ESG reports |

---

## ⚙️ Features

### P0 — Shipped Core

| ID | Feature | What it does | The hard part |
|---|---|---|---|
| **F1** | **Bin Digital Twin** | Models each smart bin across 7 states with strict invariants | Single `transition()` function + `version` guard + DB `CHECK` constraints prevent illegal moves |
| **F2** | **HMAC-Signed QR** | One QR URL per bin serves kitchen verify and driver pickup | Deterministic `HMAC-SHA256` checked via `compare_digest` *before* any DB query (prevents UUID probing) |
| **F3** | **POS Sync (BOM Engine)** | Converts sold menu items into predicted bin weights (`kg`) | `Idempotency-Key` stored in the same transaction; replays return verbatim response, mismatches return `422` |
| **F4** | **AI Purity Gatekeeper** | Evaluates bin photos via Gemini structured JSON output | Runs *outside* DB transactions (`QC_PENDING` lock), bounded by `3.5 s` timeout, circuit breaker, and hash cache |
| **F5** | **Live Supply Pool** | Aggregates verified supply by category | Computed via `SELECT ... WHERE state = 'VERIFIED_PURE'`—no counter table to drift |
| **F6** | **Atomic Bulk Orders** | Pools whole nearby bins for a buyer's `required_kg` | `SELECT ... FOR UPDATE SKIP LOCKED` ensures concurrent buyers never double-claim a bin |
| **F7** | **Milk-Run Routing** | Builds ordered pickup stops, GeoJSON geometry, and CO₂ estimate | Computed *post-commit* via OSRM `/trip` (`2.0 s` timeout) with local nearest-neighbor fallback |
| **F8** | **Driver Pickup & Payout** | Confirms bin collection and completes order on final stop | Idempotent pickup + `UNIQUE (order_id, bin_id, type)` prevents double payouts |
| **F9** | **Realtime WebSockets** | Pushes domain events (`/ws/events`) and logs (`/system/logs/stream`) | Events are buffered per-request and flushed *only after* `COMMIT` |
| **F10** | **One-Click Demo Reset** | Restores 12 kitchens, 3 buyers, and 16 bins in `< 1 s` | Acquires `pg_advisory_xact_lock` so resets serialize cleanly behind in-flight writes |

### P1 — Differentiators

| ID | Feature | What it does | The hard part |
|---|---|---|---|
| **F11** | **Hash-Chained Audit Ledger** | Appends an immutable SHA-256 linked row on every bin transition | Canonical JSON serialization + `seq` assigned under the bin row lock; verifiable via `/ledger/verify` |
| **F12** | **Sample ESG Report Data** | Serves verified kg diverted, payouts, and per-bin ledger proofs | Derived strictly from `order_stops` and `audit_log` so completed/reset bins retain history |
| **F13** | **Live Telemetry Stream** | Streams redacted backend component logs (`POSTGRES-TX`, `BREAKER`, etc.) | 200-line in-memory ring buffer replayed on connect; `?sig=` and secrets stripped before emit |
| **F14** | **Polished OpenAPI `/docs`** | Full request/response schemas and examples | Custom exception handlers normalize all `>= 400` errors to one `{error: {code, message, details, request_id}}` shape |

---

## 🏗️ Architecture

```mermaid
flowchart TB
    subgraph Clients["Clients (Flutter Web / Phone Browser)"]
        DASH["Dashboard: Mode 1 & Mode 2"]
        SCAN["Scan Page: /scan/:binId"]
        TERM["Telemetry Terminal"]
    end

    subgraph API["FastAPI Process (1 Uvicorn Worker)"]
        MW["Middleware: Request-ID, CORS, Rate Limit, Error Handler"]
        RT["Routers: Thin Validation"]
        SV["Services: Business Logic"]
        SM["Bin State Machine: transition()"]
        HUB["WS Hub: In-Memory"]
        SWP["Sweeper Task: QC_PENDING Timeout"]
        RES["Resilience: Timeout, Breaker, Cache, Idempotency"]
    end

    subgraph Ext["External Services (With Fallbacks)"]
        GEM["Gemini 2.5 Flash Vision"]
        OSRM["OSRM Public /trip"]
    end

    DB[("PostgreSQL 15+")]

    DASH -- "REST" --> MW
    SCAN -- "REST Multipart" --> MW
    DASH <-- "WS /ws/events" --> HUB
    TERM <-- "WS /system/logs/stream" --> HUB
    MW --> RT --> SV --> SM --> DB
    SV --> RES
    RES -. "3.5s timeout + breaker" .-> GEM
    RES -. "2.0s timeout" .-> OSRM
    SV --> HUB
    SWP --> SM
```

### Key Architectural Decisions

| Decision | Why | Consequence |
|---|---|---|
| **Single Uvicorn worker (`--workers 1`)** | The WebSocket connection hub, 200-line telemetry ring buffer, sliding-window rate limiter, and Gemini circuit breaker live in memory. | Do not scale horizontally across multiple worker processes without externalizing state to Redis. |
| **No external call inside a DB transaction** | Slow Gemini or OSRM calls must never hold PostgreSQL row locks. | Verification splits into `tx1` (`QC_PENDING` lock) → external AI call → `tx2` (verdict commit); routing runs after order `COMMIT`. |
| **Post-commit event emission** | Clients must never receive WebSocket updates for transactions that roll back. | `unit_of_work` collects events on `RequestContext` and flushes them to `hub` only after `COMMIT` succeeds. |
| **Pool & wallet are derived queries** | Eliminates counter drift between bins, orders, and payouts. | Supply is queried from `VERIFIED_PURE` bins; wallet balance sums `PAYOUT` rows in `wallet_transactions`. |
| **Single `transition()` writer** | Guarantees no endpoint can bypass state rules or skip audit logging. | Every bin state mutation goes through `bins/state_machine.py` with optimistic `version` checking. |

---

## 🚀 The Golden Path

```mermaid
sequenceDiagram
    autonumber
    participant K as Kitchen
    participant API as FastAPI
    participant GEM as Gemini Vision
    participant DB as PostgreSQL
    participant B as Buyer
    participant D as Driver

    K->>API: POST /api/v1/pos/sync (Idempotency-Key)
    API->>DB: Apply BOM ratios, state -> FILLING
    K->>API: GET /api/v1/scan/{bin_id}?sig=...
    API-->>K: action = UPLOAD_PHOTO
    K->>API: POST /api/v1/scan/{bin_id}/verify (photo or sample_id)
    API->>DB: Lock bin, state -> QC_PENDING (commit)
    API->>GEM: Analyze image (3.5s timeout, circuit breaker)
    GEM-->>API: {detected_category, purity_score, contaminants, fix_hint}
    API->>DB: state -> VERIFIED_PURE + audit_log (commit)
    B->>API: POST /api/v1/orders {buyer_id, category, required_kg}
    API->>DB: FOR UPDATE SKIP LOCKED -> LOCKED_IN_POOL (commit)
    API->>API: OSRM /trip route (post-commit, 2.0s timeout)
    API-->>B: 201 Created {order, breakdown, route, totals}
    D->>API: POST /api/v1/scan/{bin_id}/pickup?sig=...
    API->>DB: Final stop -> Order COMPLETED, Bins -> EMPTY_SANITIZED, Wallet PAYOUT
```

1. **Shortage check** — `POST /api/v1/orders` for `50 kg` of `CITRUS_PEEL` returns `409 INSUFFICIENT_SUPPLY` (`available_kg: 35.0`, `shortfall_kg: 15.0`). Nothing is locked.
2. **POS sync** — `POST /api/v1/pos/sync` with `94` `fresh_orange_juice` items adds `15.04 kg` (`94 × 0.160`) to Kitchen #01's citrus bin, moving it to `FILLING`.
3. **QR scan** — `GET /api/v1/scan/{bin_id}?sig=...` verifies the HMAC signature and returns `action: "UPLOAD_PHOTO"`.
4. **Contaminated rejection** — `POST /api/v1/scan/{bin_id}/verify?sig=...` with `sample_id=citrus_contaminated` transitions the bin to `CONTAMINATED_LOCKED` with `contaminants: ["plastic_wrapper"]` and a `fix_hint`.
5. **Clean approval** — Re-verifying with `sample_id=citrus_clean` moves the bin to `VERIFIED_PURE`; `GET /api/v1/pool/summary` now shows `50.04 kg` available.
6. **Bulk order & route** — `POST /api/v1/orders` for `50 kg` locks 4 bins atomically (`201 Created`), snapshots pricing (`₹1,000.80` buyer total, `₹750.60` kitchen payout, `₹250.20` margin), and attaches the milk-run route.
7. **Driver pickup** — `GET /api/v1/scan/{bin_id}?sig=...` now returns `action: "CONFIRM_PICKUP"`.
8. **Completion & payout** — `POST /api/v1/scan/{bin_id}/pickup?sig=...` across all 4 stops transitions the order to `COMPLETED`, resets bins to `EMPTY_SANITIZED`, and credits kitchen wallets.
9. **Audit verification** — `GET /api/v1/kitchens/{id}/wallet` reflects the payout and disposal savings; `GET /api/v1/bins/{bin_id}/ledger/verify` returns `valid: true`.
10. **Demo reset** — `POST /api/v1/system/reset-demo` restores the seed state under an advisory lock in `< 1 s`.

---

## 🔄 Bin Lifecycle

Only `transition()` in `app/modules/bins/state_machine.py` can mutate `bins.state`. Every transition increments `bins.version` and appends a SHA-256 hash-chained row to `audit_log` in the same transaction.

```mermaid
stateDiagram-v2
    [*] --> EMPTY_SANITIZED : "seeded or reset"
    EMPTY_SANITIZED --> FILLING : "POS_WEBHOOK: POS sync"
    FILLING --> FILLING : "POS_WEBHOOK: POS sync"
    FILLING --> QC_PENDING : "KITCHEN_SCAN: verify"
    CONTAMINATED_LOCKED --> QC_PENDING : "KITCHEN_SCAN: re-verify"
    QC_PENDING --> VERIFIED_PURE : "AI_GATEKEEPER: purity >= 95 & clean"
    QC_PENDING --> CONTAMINATED_LOCKED : "AI_GATEKEEPER: purity < 95 or dirty"
    QC_PENDING --> FILLING : "SYSTEM: timeout or mismatch (if prev=FILLING)"
    QC_PENDING --> CONTAMINATED_LOCKED : "SYSTEM: timeout or mismatch (if prev=CONTAMINATED_LOCKED)"
    VERIFIED_PURE --> LOCKED_IN_POOL : "BUYER_ORDER: order locks bin"
    LOCKED_IN_POOL --> IN_TRANSIT : "DRIVER_SCAN: pickup confirmed"
    IN_TRANSIT --> EMPTY_SANITIZED : "SYSTEM: order completed"
```

---

## 🗄️ Data Model

```mermaid
erDiagram
    KITCHENS ||--o{ BINS : "owns (1 per category)"
    KITCHENS ||--o{ WALLET_TRANSACTIONS : "earns"
    BUYERS ||--o{ ORDERS : "places"
    ORDERS ||--|{ ORDER_STOPS : "collects via"
    ORDERS ||--o| ORDER_ROUTES : "has one"
    BINS ||--o{ ORDER_STOPS : "appears in"
    BINS ||--o{ AUDIT_LOG : "hash chain per bin"
    ORDERS |o--o{ BINS : "currently locks"
    ORDERS |o--o{ WALLET_TRANSACTIONS : "pays out"

    KITCHENS {
        uuid id PK
        varchar slug UK
        float lat
        float lng
    }
    BINS {
        uuid id PK
        uuid kitchen_id FK
        varchar category
        varchar state
        numeric weight_kg
        uuid order_id FK
        int version
    }
    BUYERS {
        uuid id PK
        varchar slug UK
        varchar industry
    }
    ORDERS {
        uuid id PK
        uuid buyer_id FK
        varchar category
        numeric pooled_kg
        varchar status
    }
    ORDER_STOPS {
        uuid id PK
        uuid order_id FK
        uuid bin_id FK
        int sequence_no
    }
    ORDER_ROUTES {
        uuid order_id PK,FK
        varchar source
        numeric distance_km
    }
    WALLET_TRANSACTIONS {
        uuid id PK
        uuid kitchen_id FK
        uuid order_id FK
        uuid bin_id FK
        varchar type
    }
    AUDIT_LOG {
        bigint id PK
        uuid bin_id FK
        int seq
        char prev_hash
        char hash
    }
    IDEMPOTENCY_KEYS {
        varchar key PK
        varchar endpoint PK
        char request_hash
    }
    AI_VERDICT_CACHE {
        char image_hash PK
        varchar detected_category
        numeric purity_score
    }
```

---

## 📸 Screenshots

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/assets/screen-kitchen.png" alt="Aftrstok Kitchen dashboard" width="420"><br>
      <sub><b>Kitchen Dashboard</b> — POS sync, bin cards, and signed QR codes.</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/assets/screen-buyer.png" alt="Aftrstok Buyer supply pool and order ticket" width="420"><br>
      <sub><b>Buyer Supply Pool</b> — Live verified kg and bulk order ticket.</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/assets/screen-scan.png" alt="Aftrstok Phone QR scan with AI verdict" width="260"><br>
      <sub><b>QR Scan Page</b> — State-aware upload and Gemini purity verdict.</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/assets/screen-route-telemetry.png" alt="Aftrstok Route map and telemetry terminal" width="420"><br>
      <sub><b>Route & Telemetry</b> — OSRM milk-run stops and live backend log stream.</sub>
    </td>
  </tr>
</table>

<details>
<summary><strong>More screenshots (Swagger, Rejection State, Wallet/ESG, Concurrency)</strong></summary>

<br>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/assets/screen-swagger.png" alt="Aftrstok Swagger OpenAPI docs" width="420"><br>
      <sub><b>Swagger UI (<code>/docs</code>)</b> — Interactive OpenAPI 3.1 surface.</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/assets/screen-rejected.png" alt="Aftrstok Contaminated bin rejection state" width="260"><br>
      <sub><b>Contaminated Rejection</b> — Named contaminants and human-readable fix hint.</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/assets/screen-wallet-esg.png" alt="Aftrstok Kitchen wallet and sample ESG report" width="420"><br>
      <sub><b>Wallet & Sample ESG</b> — Derived earnings, disposal savings, and ledger proof.</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/assets/screen-concurrency.png" alt="Aftrstok Concurrency test output" width="420"><br>
      <sub><b>Concurrency Test</b> — Simultaneous 30 kg orders: one <code>201</code>, one <code>409</code>.</sub>
    </td>
  </tr>
</table>

</details>

---

## 🛠️ Tech Stack

| Layer | Choice | Why | Rejected Alternative |
|---|---|---|---|
| **Language** | Python 3.11+ | Strong typing with Pydantic v2, async ecosystem | — |
| **Web Framework** | FastAPI `0.115.6` | Native OpenAPI/Swagger, WebSockets, Pydantic v2 | Flask (no async or native OpenAPI) |
| **ASGI Server** | Uvicorn `0.34.0` (1 worker) | Keeps in-memory WS hub and circuit breaker coherent | Gunicorn multi-worker |
| **ORM & Driver** | SQLAlchemy `2.0.36` (async) + `asyncpg` `0.30.0` | `FOR UPDATE SKIP LOCKED`, explicit `unit_of_work` | Sync ORM (blocks event loop) |
| **Migrations** | Alembic `1.14.0` | Repeatable schema migrations | `Base.metadata.create_all()` |
| **Database** | PostgreSQL 15+ (`postgres:16-alpine` in Compose) | Row locks, advisory locks, `JSONB`, `CHECK` constraints | SQLite (no real row locking) |
| **Validation** | Pydantic `2.10.4` + `pydantic-settings` `2.7.1` | Single schema layer for API, config, and AI output | — |
| **AI Vision** | Gemini `2.5-flash` via `google-genai` `1.5.0` | Fast, vision-capable, native structured JSON output | — |
| **HTTP & Images** | `httpx` `0.28.1` + Pillow `11.1.0` | Async OSRM calls; magic-byte check + JPEG re-encoding | `requests` (blocking) |
| **Routing** | OSRM `/trip` + local nearest-neighbor fallback | Free, no API key required | Google Maps API (billing/key) |
| **Frontend** | Flutter Web (`go_router`, `web_socket_channel`, `qr_flutter`, `pdf`) | Cross-platform dashboard + mobile scan page | — |
| **Testing & Lint** | `pytest` `8.3.4`, `pytest-asyncio` `0.25.2`, `ruff` `0.9.1` | Async integration tests + fast single-tool linting | — |

---

## ⚡ Quickstart

### Option 1: Docker Compose (Recommended)

`Dockerfile` automatically runs `alembic upgrade head`, seeds the database if empty (`python -m scripts.seed --if-empty`), and starts Uvicorn with `--workers 1`.

```bash
cp .env.example .env
docker compose up --build
```

Open Swagger UI at `http://localhost:8000/docs`.

### Option 2: Manual Backend Setup

Requires Python 3.11+ and a running PostgreSQL 15+ instance.

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

cp .env.example .env
# Edit .env if your PostgreSQL credentials differ from DATABASE_URL

alembic upgrade head
python -m scripts.seed
uvicorn app.main:app --reload --workers 1
```

### Option 3: Flutter Web Frontend

Requires Flutter 3.24+ (`Dart >= 3.3.0 < 4.0.0`).

```bash
cd loopkitchen-frontend/flutter
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8000
```

> [!NOTE]
> You can optionally pass `--dart-define=DEMO_KITCHEN_ID=<uuid>` and `--dart-define=DEMO_BUYER_ID=<uuid>` from your seed output to pre-select a workspace.

### Verify It Works

```bash
# 1. Check API, DB, AI, and routing readiness
curl -s http://localhost:8000/api/v1/system/health | python -m json.tool

# 2. Run the full 10-step golden path end-to-end
python -m scripts.golden_path http://127.0.0.1:8000
```

---

## 🔧 Configuration

All settings live in `app/config.py` and `.env.example`. **The app still runs without `GEMINI_API_KEY`**: when unset (or when `FORCE_AI_FALLBACK=true`), `verify` falls back to the 4 allow-listed demo samples loaded into memory at startup (`app/assets/samples/manifest.json`) and any previously cached DB verdicts.

| Variable | Default (`.env.example`) | Required | What it controls |
|---|---|---|---|
| `QR_HMAC_SECRET` | `replace-with-at-least-32-random-characters-for-local-dev` | **Yes** (32+ chars) | HMAC-SHA256 secret for signing QR URLs; app refuses startup if `< 32` chars |
| `DATABASE_URL` | `postgresql+asyncpg://postgres:postgres@localhost:5432/loopkitchen` | Yes | Async PostgreSQL connection string |
| `APP_ENV` | `dev` (`demo` in `config.py`) | No | `dev`, `demo`, `prod`, or `test`; controls CORS strictness and test rate-limit bypass |
| `PUBLIC_FRONTEND_URL` | `http://localhost:3000` | No | Base URL used when building `qr_url` links |
| `ALLOWED_ORIGINS` | `http://localhost:3000,http://localhost:8080` | No | Comma-separated CORS and WebSocket `Origin` allow-list |
| `GEMINI_API_KEY` | *(empty)* | No | Gemini API key; empty runs in fallback-cache-only mode |
| `GEMINI_MODEL` | `gemini-2.5-flash` | No | Gemini model ID passed to `google-genai` |
| `AI_TIMEOUT_SECONDS` | `3.5` | No | Hard `asyncio.wait_for` cap per Gemini call |
| `BREAKER_FAILURE_THRESHOLD` | `3` | No | Consecutive Gemini failures before opening the circuit breaker |
| `BREAKER_OPEN_SECONDS` | `60` | No | Cooldown duration before the breaker enters `half_open` |
| `OSRM_BASE_URL` | `https://router.project-osrm.org` | No | OSRM routing server base URL |
| `OSRM_TIMEOUT_SECONDS` | `2.0` | No | Hard timeout before falling back to local nearest-neighbor routing |
| `QC_PENDING_TIMEOUT_SECONDS` | `30` | No | Sweeper threshold for reverting stuck `QC_PENDING` bins |
| `MAX_UPLOAD_MB` | `5` | No | Streaming upload byte cap (`5 MB`) |
| `RATE_LIMIT_PER_MIN` | `300` | No | Default per-IP, per-route read rate limit per minute |
| `RESET_ENABLED` | `true` | No | Enables `POST /api/v1/system/reset-demo` |
| `FORCE_AI_FALLBACK` | `false` | No | Test switch to skip live Gemini calls and use cache/manifest only |
| `FORCE_OSRM_FALLBACK` | `false` | No | Test switch to skip OSRM and use local nearest-neighbor routing |
| `LOG_LEVEL` | `INFO` | No | Python logging verbosity |

---

## 📡 API Reference

All REST and WebSocket endpoints are mounted under `/api/v1`. Full interactive schemas are served at [`/docs`](http://localhost:8000/docs).

| Group | Method | Path | Purpose | Notable Response / Error |
|---|---|---|---|---|
| **Kitchens** | `GET` | `/api/v1/kitchens/{kitchen_id}/bins` | List kitchen summary and bins with signed `qr_url` | `404 KITCHEN_NOT_FOUND` |
| **POS** | `POST` | `/api/v1/pos/sync` | Convert sold items into predicted bin weights via BOM | `400 IDEMPOTENCY_KEY_REQUIRED`, `422 IDEMPOTENCY_KEY_REUSED` |
| **Scan & Verify** | `GET` | `/api/v1/scan/{bin_id}?sig=` | Validate HMAC and return state-driven UI `action` | `403 INVALID_QR_SIGNATURE` (checked before DB) |
| **Scan & Verify** | `POST` | `/api/v1/scan/{bin_id}/verify?sig=` | Run AI purity check on `image` upload or `sample_id` | `413 IMAGE_TOO_LARGE`, `415 UNSUPPORTED_IMAGE_TYPE`, `503 AI_UNAVAILABLE` |
| **Scan & Verify** | `POST` | `/api/v1/scan/{bin_id}/pickup?sig=` | Confirm driver pickup; completes order on final stop | `200` (idempotent), `409 ILLEGAL_STATE_TRANSITION` |
| **Pool** | `GET` | `/api/v1/pool/summary` | Live `VERIFIED_PURE` supply grouped by category | `200` with `available_kg`, `bin_count`, `kitchen_count` |
| **Orders** | `POST` | `/api/v1/orders` | Pool whole bins atomically and compute route | `201 Created`, `409 INSUFFICIENT_SUPPLY` |
| **Orders** | `GET` | `/api/v1/orders/{order_id}` | Order header, pricing totals, stops, and route summary | `404 ORDER_NOT_FOUND` |
| **Orders** | `GET` | `/api/v1/orders/{order_id}/route` | Ordered pickup stops, GeoJSON `LineString`, CO₂ estimate | `404 ORDER_NOT_FOUND` |
| **Wallet & Ledger** | `GET` | `/api/v1/kitchens/{kitchen_id}/wallet` | Derived balance, total earned, savings, recent txns | `404 KITCHEN_NOT_FOUND` |
| **Wallet & Ledger** | `GET` | `/api/v1/kitchens/{kitchen_id}/esg-report` | Sample ESG report data and per-bin ledger proofs | `404 KITCHEN_NOT_FOUND` |
| **Wallet & Ledger** | `GET` | `/api/v1/bins/{bin_id}/ledger/verify` | Recompute and verify a bin's SHA-256 audit chain | `200 {valid: true/false}` |
| **System** | `GET` | `/api/v1/system/health` | Report DB, AI breaker, and routing readiness | `200 {status: "ready" \| "warming_up"}` |
| **System** | `POST` | `/api/v1/system/reset-demo` | Wipe transactional data and restore seed dataset | `403 RESET_DISABLED`, `429 RATE_LIMITED` |
| **WebSocket** | `WS` | `/api/v1/ws/events` | Stream post-commit domain events (`HELLO`, `PING`) | `1008` invalid Origin, `1013` connection cap |
| **WebSocket** | `WS` | `/api/v1/system/logs/stream` | Replay last 200 telemetry lines and stream live logs | Read-only (ignores client frames except `PONG`) |

### Example Request & Error Contract

```bash
curl -s -X POST http://localhost:8000/api/v1/orders \
  -H "Content-Type: application/json" \
  -d '{"buyer_id":"1b307bc6-4056-5c66-a14f-5dc1691f4d09","category":"CITRUS_PEEL","required_kg":50.0}'
```

When verified supply is below `required_kg`, every error follows the uniform envelope (`app/core/errors.py`):

```json
{
  "error": {
    "code": "INSUFFICIENT_SUPPLY",
    "message": "Only 35.0 kg available",
    "details": {
      "available_kg": 35.0,
      "shortfall_kg": 15.0
    },
    "request_id": "b3f1c2e0-8f4a-4b1e-9d2a-1c3e5f7a9b01"
  }
}
```

---

## 🛡️ Resilience & Engineering Notes

- **AI Timeout & Circuit Breaker** (`app/core/resilience.py`, `app/modules/purity/gemini_client.py`): Every Gemini call is wrapped in `asyncio.wait_for` (`AI_TIMEOUT_SECONDS=3.5`), with at most 1 retry if elapsed time is under `1.5 s` (only on timeouts, `429`, or `5xx`). Three consecutive failures (`BREAKER_FAILURE_THRESHOLD=3`) open the breaker for `60 s` (`BREAKER_OPEN_SECONDS=60`) before allowing a single `half_open` probe.
- **Cached AI Fallback** (`app/modules/purity/service.py`): On timeout, open breaker, or missing `GEMINI_API_KEY`, verification checks the in-memory `app/assets/samples/manifest.json` by SHA-256 `image_hash`, then `ai_verdict_cache` in PostgreSQL. If neither hits, the bin reverts to `qc_prev_state` and the API returns `503 AI_UNAVAILABLE` with `retry_after`—never a fabricated verdict.
- **QC_PENDING Sweeper** (`app/modules/system/sweeper.py`): Runs every `10.0 s` in the FastAPI lifespan. Any bin stuck in `QC_PENDING` past `QC_PENDING_TIMEOUT_SECONDS=30` is locked `FOR UPDATE SKIP LOCKED` and reverted to `qc_prev_state` (`FILLING` or `CONTAMINATED_LOCKED`) under `Actor.SYSTEM`.
- **Image Upload Pipeline** (`app/core/security.py`): Streams uploads in `64 KB` chunks up to `MAX_UPLOAD_MB=5` (`413`), checks magic bytes for JPEG/PNG/WebP (`415`), sets `Image.MAX_IMAGE_PIXELS = 16_000_000`, downscales to `1024×1024`, and re-encodes to JPEG in memory (stripping EXIF) before calling Gemini.
- **Idempotency** (`app/core/idempotency.py`): `POST /api/v1/pos/sync` requires `Idempotency-Key` (`400` if missing, `422` if reused with a different payload hash) and stores the snapshot inside the same transaction. `verify` is naturally idempotent by `(bin_id, image_hash)`, and `pickup` is idempotent by bin state (`already_confirmed: true`).
- **Concurrency & Pooling** (`app/modules/orders/pooling.py`): `POST /api/v1/orders` acquires `pg_advisory_xact_lock` (shared with `reset-demo`) and locks candidate `VERIFIED_PURE` bins with `SELECT ... FOR UPDATE SKIP LOCKED`, ranking by Haversine distance to the buyer factory with heavier weight as tiebreaker.
- **Rate Limiting & Request-ID** (`app/core/security.py`): In-memory sliding-window limiter enforces `10/min/IP` (`verify`), `20/min/IP` (`write`), `3/min/IP` (`reset`), and `RATE_LIMIT_PER_MIN=300` (`default` per route template). `SecurityAndLoggingMiddleware` attaches `X-Request-ID`, `Referrer-Policy: no-referrer`, `X-Content-Type-Options: nosniff`, and redacts `?sig=` before logging.

---

## 📁 Project Structure

```text
loopkitchen/
├── app/
│   ├── main.py                  # FastAPI app factory, lifespan, middleware, and router mounting
│   ├── config.py                # pydantic-settings env config and RULES business constants
│   ├── assets/samples/          # Allow-listed demo images and manifest.json hash verdicts
│   ├── core/                    # DB unit_of_work, HMAC/image security, rate limiter, WS hub, breaker
│   ├── models/                  # SQLAlchemy 2.0 async models and canonical enums
│   ├── modules/                 # Domain modules: kitchens, bins, pos, purity, pool, orders, routing, ledger, wallet, system
│   └── ws/                      # Read-only WebSocket endpoints (/ws/events, /system/logs/stream)
├── alembic/                     # Database migrations (0001_initial.py)
├── docs/assets/                 # Repository visual assets (banner.png and UI screenshots)
├── loopkitchen-frontend/
│   └── flutter/                 # Flutter Web client (go_router, WebSockets, QR, PDF ESG report)
├── md_files/                    # PRD, app flow, architecture, DB schema, security, and feature specs
├── scripts/                     # seed.py, golden_path.py, concurrency_test.py
├── tests/                       # Phase 0–5 pytest-asyncio integration and contract tests
├── Dockerfile                   # Python 3.11-slim container running migrations, seed, and 1-worker Uvicorn
├── docker-compose.yml           # Local PostgreSQL 16 + FastAPI stack
├── alembic.ini                  # Alembic configuration
├── pytest.ini                   # pytest-asyncio loop scope configuration
└── requirements.txt             # Pinned Python dependencies
```

---

## 🧪 Testing

```bash
# Run the full test suite (requires PostgreSQL running or configured DATABASE_URL)
pytest

# Lint and format check
ruff check .

# Concurrency verification against a running server (fires two simultaneous 30 kg orders on a 35 kg pool)
python -m scripts.concurrency_test http://127.0.0.1:8000
```

| Test File | Coverage |
|---|---|
| `tests/test_phase0_core.py` | Config validation, `RULES` constants, error envelope, HMAC helpers, security headers |
| `tests/test_phase0_1_postgres.py` | PostgreSQL schema invariants, `CHECK` constraints, advisory locks, seed idempotency |
| `tests/test_phase1_state_machine_and_qr.py` | Bin state machine transitions, version guard, QR signature verification, scan action matrix |
| `tests/test_phase2_pos_and_purity.py` | BOM waste calculation, `Idempotency-Key` replay/conflict, upload pipeline, AI fallback |
| `tests/test_phase3_pool_orders_routing.py` | Pool summary, `FOR UPDATE SKIP LOCKED` ordering, `409 INSUFFICIENT_SUPPLY`, OSRM/local routing |
| `tests/test_phase4_ledger_wallet_ops_ws.py` | Hash-chained audit verification, wallet payouts, ESG data, demo reset, WebSocket streams |
| `tests/test_phase5_openapi.py` | OpenAPI schema generation and stable operation IDs |
| `tests/test_phase5_verify_work.py` | End-to-end verification checks across modes |

- **Concurrency test** (`scripts/concurrency_test.py`): fires two simultaneous `30 kg` citrus orders against a `35 kg` seed pool to verify `FOR UPDATE SKIP LOCKED` (one `201`, one `409`).

---

## 🗺️ Roadmap & Scope

### Explicit Non-Goals & Simulated Parts (Hackathon Scope)

- **Simulated in this demo:** POS sales webhooks (`Petpooja (simulated)`), wallet payouts (ledger numbers only, no real money movement), physical bin weights (derived from BOM ratios), driver delivery completion (simulated on final pickup scan), illustrative BOM waste ratios and CO₂ factors, and **sample** ESG reports (not official regulatory certificates).
- **Out of scope:** User login/password accounts, real Petpooja/Zomato integrations, IoT scale hardware, live driver GPS tracking, multi-city admin panels, and email/SMS notifications.

### P2 Backlog

- [ ] Stale bread / spent grain waste category
- [ ] Partial-fulfilment bulk orders
- [ ] Multi-buyer concurrent-order stress script
- [ ] Pre-built Dart client generated from `/openapi.json`



<div align="center">
  <sub>Aftrstok · Verified Circular Kitchen Supply</sub>
</div>



---

## 👥 Core Contributors

A huge shoutout to the engineers and builders who brought **AFTRSToK** to life:

<div align="center">

<table>
<tr>
<td align="center" width="180">
<a href="https://github.com/Asmit-06">
<img src="https://github.com/Asmit-06.png" width="100" height="100" alt="Asmit-06"/>
<br/><b>Asmit Chhotaray</b>
</a>
<br/>💻 Contributor
</td>

<td align="center" width="180">
<a href="https://github.com/AmitxCode07">
<img src="https://github.com/AmitxCode07.png" width="100" height="100" alt="AmitxCode07"/>
<br/><b>Amit Kumar Jena</b>
</a>
<br/>💻 Contributor
</td>

<td align="center" width="180">
<a href="https://github.com/ritupragnyabal">
<img src="https://github.com/ritupragnyabal.png" width="100" height="100" alt="ritupragnyabal"/>
<br/><b>Ritupragnya Bal</b>
</a>
<br/>💻 Contributor
</td>

<td align="center" width="180">
<a href="https://github.com/SWAPnajitMohapatra1307">
<img src="https://github.com/SWAPnajitMohapatra1307.png" width="100" height="100" alt="SWAPnajitMohapatra1307"/>
<br/><b>Swapnajit Mohapatra</b>
</a>
<br/>💻 Contributor
</td>

<td align="center" width="180">
<a href="https://github.com/shashankmeaw">
<img src="https://github.com/shashankmeaw.png" width="100" height="100" alt="shashankmeaw"/>
<br/><b>Shashank Parmar</b>
</a>
<br/>💻 Contributor
</td>
</tr>
</table>

</div>

<br/>

| Contributor | GitHub Handle | Profile Link |
|:---|:---|:---|
| **Asmit Chhotaray** | `@Asmit-06` | [github.com/Asmit-06](https://github.com/Asmit-06) |
| **Amit Kuamr Jena** | `@AmitxCode07` | [github.com/AmitxCode07](https://github.com/AmitxCode07) |
| **Ritupragnya Bal** | `@ritupragnyabal` | [github.com/ritupragnyabal](https://github.com/ritupragnyabal) |
| **Swapnajit Mohapatra** | `@SWAPnajitMohapatra1307` | [github.com/SWAPnajitMohapatra1307](https://github.com/SWAPnajitMohapatra1307) |
| **Shashank Parmar** | `@shashankmeaw` | [github.com/shashankmeaw](https://github.com/shashankmeaw) |

---
