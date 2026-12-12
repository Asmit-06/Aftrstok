<div align="center">

# ♻️ AftrStok

### *Turning inedible commercial kitchen waste into verified, bulk-grade industrial raw material.*

[![Python](https://img.shields.io/badge/Python-3.11+-3776AB?style=for-the-badge&logo=python&logoColor=white)](https://www.python.org/)
[![FastAPI](https://img.shields.io/badge/FastAPI-0.115.6-009688?style=for-the-badge&logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?style=for-the-badge&logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Flutter](https://img.shields.io/badge/Flutter_Web-Dart_3.3+-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev/)
[![Gemini](https://img.shields.io/badge/AI_Gatekeeper-Gemini_2.5_Flash-8E75B2?style=for-the-badge&logo=googlegemini&logoColor=white)](https://ai.google.dev/)
[![OSRM](https://img.shields.io/badge/Routing-OSRM_+_Local_Fallback-2F5D3A?style=for-the-badge)](https://project-osrm.org/)

*Zero manual chef data entry · HMAC-signed QR smart bins · AI purity verification · Atomic spatial pooling · Milk-run logistics · SHA-256 hash-chained ledger*

[Same Reality, Different Perspectives](#-one-bin-four-perspectives) · [Architecture](#-system-architecture) · [State Machine](#-smart-bin-digital-twin-state-machine) · [Purity & Ledger](#-ai-purity-gatekeeper--hash-chained-ledger) · [Golden Path](#-the-golden-path-end-to-end-flow) · [Quick Start](#-quick-start) · [API Reference](#-api-reference)

<br/>

<img src="docs/images/WhatsApp Image 2026-12-12 at 1.33.17 PM (2).jpeg" alt="LoopKitchen End-to-End Circular Supply Platform" width="100%" />

</div>

---

## 🌱 The Problem & The Loop

Commercial kitchens pay hauling fees to discard high-value organic by-products—**citrus peels**, **spent coffee grounds**, and **used cooking oil**. Meanwhile, industrial off-takers (cosmetics labs, mushroom farms, biodiesel producers) refuse to buy fragmented, unverified, or plastic-contaminated kitchen scraps.

**LoopKitchen closes the loop with zero extra daily effort:**
1. **Predict without typing:** A POS sales webhook converts menu items sold (e.g., `94 × fresh_orange_juice`) into predicted bin weights (`15.04 kg`) via a Bill-of-Materials (BOM) engine.
2. **Verify at the bin:** Each bin carries an **HMAC-SHA256 signed QR sticker**. Scanning it opens a context-aware flow where Gemini Vision checks waste purity (`≥ 95%`, zero contaminants) before entering the market.
3. **Pool & route in bulk:** Industrial buyers purchase from a live pool of **verified-only** bins. PostgreSQL `FOR UPDATE SKIP LOCKED` atomically locks whole bins closest to the factory and plans a single optimized milk-run route via OSRM.
4. **Prove every gram & rupee:** Every state transition appends to a **SHA-256 hash-chained audit ledger** that drives kitchen payouts, disposal fee savings, and downloadable sample ESG compliance PDFs.

---

## 👀 One Bin, Four Perspectives

> *Inspired by "Same Scene, Different Perspectives": one physical smart bin (`Bin #01`) and one cryptographic QR sticker drive completely different workflows depending on who scans or views it.*

<p align="center">
  <img src="docs/images/WhatsApp Image 2026-12-12 at 1.33.17 PM (1).jpeg" alt="One Bin, Multiple Perspectives — Kitchen Manager, Bulk Buyer, and Driver" width="100%" />
</p>

<details>
<summary><b>Interactive Mermaid Breakdown (including Platform &amp; Judge Perspective)</b></summary>

```mermaid
flowchart TB
    CORE["<b>THE SHARED REALITY</b><br/>━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━<br/>1 Smart Bin Digital Twin · 1 HMAC-Signed QR Code<br/>12 Bengaluru Kitchens · 16 Bins · 3 Industrial Buyers<br/>Immutable SHA-256 Audit Ledger"]

    CORE ==>|"Mode 1: Supply View"| K
    CORE ==>|"Mode 2: Demand View"| B
    CORE ==>|"Field Logistics View"| D
    CORE ==>|"Compliance & Ops View"| O

    subgraph K["🍳 Kitchen Manager's Perspective (/kitchen)"]
        direction TB
        K1["<b>Sees:</b> POS sales auto-filling Bin #01<br/><i>94 juices → 15.04 kg CITRUS_PEEL</i>"]
        K2["<b>Action:</b> Scans QR → uploads photo<br/>Gets exact contaminant fix hints"]
        K3["<b>Wins:</b> ₹15/kg payout + ₹4/kg<br/>disposal fee saved in Wallet"]
        K1 --> K2 --> K3
    end

    subgraph B["🏭 Bulk Buyer's Perspective (/buyer)"]
        direction TB
        B1["<b>Sees:</b> Live verified pool only<br/><i>No contaminated or unverified lots</i>"]
        B2["<b>Action:</b> Orders 50 kg bulk citrus<br/>Gets shortfall diagnostics on 409"]
        B3["<b>Wins:</b> Atomic 4-bin lock (50.04 kg)<br/>+ OSRM milk-run route & CO₂ est."]
        B1 --> B2 --> B3
    end

    subgraph D["🚚 Driver's Perspective (/scan/:binId)"]
        direction TB
        D1["<b>Sees:</b> Ordered pickup stops<br/><i>Scans the EXACT same bin QR</i>"]
        D2["<b>Action:</b> State-aware endpoint<br/>automatically switches to CONFIRM_PICKUP"]
        D3["<b>Wins:</b> 1-tap collection; final stop<br/>completes order & resets bins"]
        D1 --> D2 --> D3
    end

    subgraph O["🛡️ Platform & Judge's Perspective (/impact · /ops)"]
        direction TB
        O1["<b>Sees:</b> Real-time WS event ticker<br/>+ 200-line redacted log stream"]
        O2["<b>Action:</b> Verifies SHA-256 bin chains<br/>& downloads Sample ESG PDF"]
        O3["<b>Wins:</b> 1-click &lt;1s demo reset<br/>+ zero-crash AI/OSRM fallbacks"]
        O1 --> O2 --> O3
    end

    classDef coreStyle fill:#2F5D3A,stroke:#16150F,stroke-width:2px,color:#FCFAF5
    classDef kitchenStyle fill:#F7E6D5,stroke:#A8470D,stroke-width:1.5px,color:#16150F
    classDef buyerStyle fill:#E4EFE6,stroke:#2C7341,stroke-width:1.5px,color:#16150F
    classDef driverStyle fill:#F2EAD2,stroke:#7D6010,stroke-width:1.5px,color:#16150F
    classDef opsStyle fill:#EFEBE1,stroke:#686455,stroke-width:1.5px,color:#16150F

    class CORE coreStyle
    class K1,K2,K3 kitchenStyle
    class B1,B2,B3 buyerStyle
    class D1,D2,D3 driverStyle
    class O1,O2,O3 opsStyle
```

</details>

| Dimension | 🍳 Kitchen (`Mode 1`) | 🏭 Bulk Buyer (`Mode 2`) | 🚚 Driver (`QR Logistics`) | 🛡️ Ops & Compliance |
|---|---|---|---|---|
| **Primary Question** | *"How do I turn today's prep waste into income with zero typing?"* | *"Where can I source 50 kg of pure, cosmetic-grade peel right now?"* | *"Which kitchen do I collect next, and how do I confirm pickup?"* | *"Is every gram tamper-evident and every external API resilient?"* |
| **Frontend Route** | [`/kitchen`](loopkitchen-frontend/flutter/lib/app.dart) | [`/buyer`](loopkitchen-frontend/flutter/lib/app.dart) & `/orders/:id` | [`/scan/:binId?sig=...`](loopkitchen-frontend/flutter/lib/app.dart) | [`/impact`](loopkitchen-frontend/flutter/lib/app.dart) & [`/ops`](loopkitchen-frontend/flutter/lib/app.dart) |
| **Triggering Actor** | `POS_WEBHOOK`, `KITCHEN_SCAN` | `BUYER_ORDER` | `DRIVER_SCAN` | `AI_GATEKEEPER`, `SYSTEM` |
| **Core Guarantee** | Idempotent POS sync + actionable contaminant `fix_hint` | `VERIFIED_PURE` supply only; ACID `SKIP LOCKED` allocation | Same QR shifts from `UPLOAD_PHOTO` → `CONFIRM_PICKUP` | SHA-256 hash chain + `< 1 s` advisory-locked demo reset |

---

## 🏗️ System Architecture

LoopKitchen runs a **stateless single-worker FastAPI backend** paired with a **Flutter Web ("Verified Material") client**, PostgreSQL 16 for ACID state & hash-chained auditing, and resilient external adapters with deterministic fallbacks.

```mermaid
flowchart LR
    subgraph CLIENT["🖥️ Flutter Web Client (Dart 3.3+ · GoRouter)"]
        UI_OV["/ Overview<br/>Live Pool & TickerBand"]
        UI_KI["/kitchen<br/>POS Sync & QR Tiles"]
        UI_BY["/buyer & /orders/:id<br/>Bulk Order & Route Map"]
        UI_SC["/scan/:binId<br/>Mobile Camera / Sample"]
        UI_OP["/impact & /ops<br/>ESG PDF · Health · Logs"]
    end

    subgraph API["⚡ FastAPI Backend (Uvicorn · 1 Worker · /api/v1)"]
        MW["Security & Telemetry Middleware<br/>CORS · Rate Limiter · ?sig= Redaction"]
        HMAC["HMAC-SHA256 QR Auth<br/>Constant-time check pre-DB"]
        POS["POS BOM Engine<br/>Idempotent weight prediction"]
        PURITY["AI Purity Gatekeeper<br/>7-step Pillow + 2-Tx QC_PENDING"]
        POOL["Spatial Pooling & Orders<br/>Haversine + FOR UPDATE SKIP LOCKED"]
        LEDGER["Ledger, Wallet & ESG<br/>SHA-256 chain + Sweeper"]
        WS["In-Memory WS Hub<br/>/ws/events & /system/logs/stream"]
    end

    subgraph DATA["🗄️ PostgreSQL 16 (10 Tables)"]
        DB_CORE[("kitchens · buyers · bins<br/>orders · order_stops · order_routes")]
        DB_PROOF[("audit_log · wallet_transactions<br/>idempotency_keys · ai_verdict_cache")]
    end

    subgraph EXT["🌐 External Providers (With Fail-Safe Fallbacks)"]
        GEM["Gemini 2.5 Flash<br/>3.5s timeout · 1 retry · Circuit Breaker"]
        OSRM["Public OSRM /trip<br/>2.0s timeout · GeoJSON LineString"]
        FALLBACK["Local Deterministic Fallbacks<br/>ai_verdict_cache + 4 Demo Samples<br/>Nearest-Neighbor TSP Route"]
    end

    CLIENT <-->|"REST + X-Request-ID"| MW
    CLIENT <-->|"WebSockets (20s PING)"| WS
    MW --> HMAC & POS & PURITY & POOL & LEDGER
    POS & PURITY & POOL & LEDGER <-->|"SQLAlchemy 2.0 Async + Advisory Lock 7420001"| DATA
    PURITY -->|"Outside DB Tx"| GEM
    GEM -.->|"On timeout / breaker open"| FALLBACK
    POOL -->|"Post-commit Tx1 → Tx2"| OSRM
    OSRM -.->|"On timeout / error"| FALLBACK
    LEDGER -->|"Post-commit broadcast"| WS
```

---

## 🔄 Smart Bin Digital Twin State Machine

Every bin's `state` can **only** be mutated through [`transition()`](backend/app/modules/bins/state_machine.py), which enforces `(from_state, to_state, actor)` rules, optimistic `version` checks under `FOR UPDATE`, hash-chained `audit_log` writes, and post-commit WebSocket broadcasts.

```mermaid
stateDiagram-v2
    [*] --> EMPTY_SANITIZED: Seed / Order Completed

    EMPTY_SANITIZED --> FILLING: POS_WEBHOOK (adds BOM kg)
    FILLING --> FILLING: POS_WEBHOOK (accumulates kg)

    FILLING --> QC_PENDING: KITCHEN_SCAN (verify started)
    CONTAMINATED_LOCKED --> QC_PENDING: KITCHEN_SCAN (rescan started)

    QC_PENDING --> VERIFIED_PURE: AI_GATEKEEPER (purity ≥ 95% & clean)
    QC_PENDING --> CONTAMINATED_LOCKED: AI_GATEKEEPER / SYSTEM (rejected)
    QC_PENDING --> FILLING: SYSTEM (30s timeout sweeper revert)

    VERIFIED_PURE --> LOCKED_IN_POOL: BUYER_ORDER (FOR UPDATE SKIP LOCKED)
    LOCKED_IN_POOL --> IN_TRANSIT: DRIVER_SCAN (QR pickup confirmed)
    IN_TRANSIT --> EMPTY_SANITIZED: SYSTEM (final stop → reset_to_empty)
```

> [!IMPORTANT]
> **Two-Transaction Purity Check:** During `POST /api/v1/scan/{bin_id}/verify`, Transaction 1 moves the bin to `QC_PENDING` (storing `qc_prev_state`) and **commits immediately** so PostgreSQL row locks are never held during the external Gemini Vision network call. If the process crashes mid-flight, the background `sweeper.py` task automatically reverts bins stuck in `QC_PENDING > 30s`.

---

## 🛡️ AI Purity Gatekeeper & Hash-Chained Ledger

<p align="center">
  <img src="docs/images/WhatsApp Image 2026-12-12 at 1.33.17 PM.jpeg" alt="AI Purity Gatekeeper and SHA-256 Hash-Chained Ledger Pipeline" width="100%" />
</p>

### Built-in Demo Sample Inputs ([`manifest.json`](backend/app/assets/samples/manifest.json))

These allow-listed JPEGs live in memory across database resets so the Golden Path works reliably both with live Gemini Vision and in offline `FORCE_AI_FALLBACK=true` mode:

| Sample Image | `sample_id` | Detected Category | Purity Score | Verdict & Grade |
|---|---|---|---|---|
| <img src="backend/app/assets/samples/citrus_clean.jpg" width="72" alt="citrus_clean" /> | `citrus_clean` | `CITRUS_PEEL` | `98.40%` | `VERIFIED_PURE` · `COSMETIC_GRADE_A` |
| <img src="backend/app/assets/samples/citrus_contaminated.jpg" width="72" alt="citrus_contaminated" /> | `citrus_contaminated` | `CITRUS_PEEL` | `81.00%` | `CONTAMINATED_LOCKED` · `["plastic_wrapper"]` |
| <img src="backend/app/assets/samples/coffee_clean.jpg" width="72" alt="coffee_clean" /> | `coffee_clean` | `COFFEE_GROUNDS` | `97.60%` | `VERIFIED_PURE` · `AGRI_GRADE_A` |
| <img src="backend/app/assets/samples/oil_clean.jpg" width="72" alt="oil_clean" /> | `oil_clean` | `USED_OIL` | `98.90%` | `VERIFIED_PURE` · `BIODIESEL_GRADE_A` |

---

## 🎬 The Golden Path (End-to-End Flow)

Verified end-to-end by [`backend/scripts/golden_path.py`](backend/scripts/golden_path.py) across **3 operational modes** (Live, `FORCE_AI_FALLBACK=true`, `FORCE_OSRM_FALLBACK=true`):

```mermaid
sequenceDiagram
    autonumber
    actor Buyer as 🏭 GreenPeel Naturals
    actor Kitchen as 🍳 FreshPressery Cafe (K01)
    actor Driver as 🚚 Pickup Driver
    participant API as ⚡ FastAPI + PostgreSQL
    participant AI as 🧠 Gemini / Cache
    participant Route as 🗺️ OSRM / Local TSP

    Note over Buyer,API: Seed pool has 35.00 kg CITRUS_PEEL (Bins #04, #05, #06)
    Buyer->>API: POST /orders (CITRUS_PEEL, 50 kg)
    API-->>Buyer: 409 INSUFFICIENT_SUPPLY (available=35.0, shortfall=15.0)

    Kitchen->>API: POST /pos/sync (94 × fresh_orange_juice, Idempotency-Key)
    API-->>Kitchen: 200 OK → Bin #01 FILLING (15.04 kg)

    Kitchen->>API: GET /scan/{bin01}?sig=...
    API-->>Kitchen: action = UPLOAD_PHOTO

    Kitchen->>API: POST /scan/{bin01}/verify (citrus_contaminated)
    API->>AI: Analyze sanitized JPEG (outside DB lock)
    AI-->>API: 81.00%, ["plastic_wrapper"]
    API-->>Kitchen: CONTAMINATED_LOCKED + fix_hint

    Kitchen->>API: POST /scan/{bin01}/verify (citrus_clean)
    API->>AI: Analyze clean JPEG
    AI-->>API: 98.40%, grade = COSMETIC_GRADE_A
    API-->>Kitchen: VERIFIED_PURE (Live pool now = 50.04 kg)

    Buyer->>API: POST /orders (CITRUS_PEEL, 50 kg)
    Note right of API: Tx1: FOR UPDATE SKIP LOCKED locks 4 bins
    API->>Route: Request milk-run trip (4 kitchens → Peenya)
    Route-->>API: GeoJSON LineString + distance + CO₂ est.
    Note right of API: Tx2: Persist OrderRoute & OrderStops → ROUTED
    API-->>Buyer: 201 Created (50.04 kg, ₹1,000.80 buyer total)

    Driver->>API: GET /scan/{bin01}?sig=...
    API-->>Driver: action = CONFIRM_PICKUP

    loop For each of the 4 stops (in route sequence)
        Driver->>API: POST /scan/{bin_id}/pickup?sig=...
        API-->>Driver: IN_TRANSIT (final stop → COMPLETED + payouts + bin reset)
    end

    Kitchen->>API: GET /kitchens/{k01}/wallet & /bins/{bin01}/ledger/verify
    API-->>Kitchen: Balance ₹1,470.60 · Savings ₹392.16 · Ledger valid=true

    Buyer->>API: POST /system/reset-demo
    API-->>Buyer: 200 OK (< 1,000 ms) · Pool restored to 35.00 kg
```

---

## 📊 Business Rules, Pricing & Seed Universe

All economic constants live in a single source of truth: [`RULES`](backend/app/config.py#L43-L75) in `backend/app/config.py`.

### Material Categories, Pricing & BOM Ratios

| Category | Grade Tag | POS Trigger (`item_code`) | BOM Yield / Item | Buyer Price | Kitchen Payout | Platform Margin | Disposal Saved |
|---|---|---|---|---|---|---|---|
| `CITRUS_PEEL` | `COSMETIC_GRADE_A` | `fresh_orange_juice` | `0.160 kg` | `₹20.00 / kg` | `₹15.00 / kg` | `₹5.00 / kg` | `₹4.00 / kg` |
| `COFFEE_GROUNDS` | `AGRI_GRADE_A` | `espresso_coffee` | `0.018 kg` | `₹12.00 / kg` | `₹8.00 / kg` | `₹4.00 / kg` | `₹4.00 / kg` |
| `USED_OIL` | `BIODIESEL_GRADE_A` | `fried_item` | `0.025 kg` | `₹50.00 / kg` | `₹40.00 / kg` | `₹10.00 / kg` | `₹5.00 / kg` |

- **Purity Threshold:** `purity_score >= 95.00` **and** `contaminants == []` → `VERIFIED_PURE`; otherwise `CONTAMINATED_LOCKED`.
- **Whole-Bin Pooling Rule:** Bins are never split. Candidates are ranked by Haversine distance to the buyer's factory (`weight_kg DESC` tiebreaker) until `pooled_kg >= required_kg`.
- **Illustrative CO₂ Formula:** `net_co2_saved_kg = (pooled_kg × 1.20) − (route_distance_km × 0.25)`.

### Seeded Bengaluru Demo Network ([`seed.py`](backend/app/modules/system/seed.py))
- **12 Kitchens** across Koramangala, Indiranagar, HSR Layout, Jayanagar, MG Road, Malleshwaram, BTM Layout, Bellandur, Whitefield, Basavanagudi, Hebbal, and Electronic City (with deterministic UUIDv5 IDs).
- **3 Industrial Buyers:** `GreenPeel Naturals` (`COSMETICS`, Peenya), `BioFuel Bengaluru` (`BIODIESEL`, Hosur Road), and `Myco Farms` (`MUSHROOM_FARM`, Yelahanka).
- **16 Smart Bins (`Bin #01` – `Bin #16`)** pre-seeded across `EMPTY_SANITIZED`, `FILLING`, `VERIFIED_PURE` (`35.00 kg` citrus, `40.00 kg` coffee, `65.50 kg` oil), and `CONTAMINATED_LOCKED` (`Bin #16`), plus 16 genesis `audit_log` entries and historical wallet ledger rows for `FreshPressery Cafe`.

---

## 🔍 Simulated vs. Real Engineering (Honesty Matrix)

Per the project's transparency rules, LoopKitchen clearly separates **real production-grade backend/frontend engineering** from **hackathon-simulated external integrations**:

| Component | Status | What Actually Happens |
|---|---|---|
| **Spatial Pooling & ACID Concurrency** | ✅ **Real** | PostgreSQL `FOR UPDATE SKIP LOCKED` guarantees concurrent bulk orders cannot double-book the same bin (`201` vs `409 INSUFFICIENT_SUPPLY`). |
| **QR Cryptographic Signing** | ✅ **Real** | Deterministic `v1` HMAC-SHA256 signatures checked in constant time before any DB lookup (`403 INVALID_QR_SIGNATURE`). |
| **Image Security & AI Purity Check** | ✅ **Real + Fallback** | 7-step Pillow pipeline (streaming size cap, magic bytes, EXIF strip, `1024×1024` JPEG re-encode) + Gemini Vision with circuit breaker & image-hash cache. |
| **Milk-Run Route Optimization** | ✅ **Real + Fallback** | Live OSRM `/trip` API returning GeoJSON `LineString` geometry, with automatic nearest-neighbor TSP local fallback. |
| **Hash-Chained Audit Ledger** | ✅ **Real** | Per-bin `seq`-ordered SHA-256 chain (`prev_hash` → `hash`) verified via `/api/v1/bins/{bin_id}/ledger/verify`. |
| **Live WebSockets & Flutter ESG PDF** | ✅ **Real** | Post-commit event fan-out (`/ws/events`), redacted log streaming (`/system/logs/stream`), and client-side PDF generation via `pdf` + `printing`. |
| **POS Integration** | 🎭 **Simulated** | Exposes a real idempotent webhook (`POST /api/v1/pos/sync`), driven by UI/demo payloads rather than live Petpooja/Zomato credentials. |
| **Smart Bin Weights & IoT** | 🎭 **Simulated** | Physical QR stickers + digital twin state machine; weights are derived from POS BOM ratios rather than load-cell hardware. |
| **Payments & Driver GPS** | 🎭 **Simulated** | Wallet balances and payouts are immutable ledger entries (no UPI/bank gateway); driver pickup is confirmed via QR scan without live GPS telemetry. |
| **ESG Compliance Report & CO₂** | 🎭 **Sample / Estimated** | Labeled `SAMPLE` in both JSON and PDF output; CO₂ savings use illustrative config factors (`1.20` diversion / `0.25` transport), not audited certifications. |

---

## 🗄️ Database Schema (10 PostgreSQL Tables)

Managed via Alembic ([`0001_initial.py`](backend/alembic/versions/0001_initial.py)) with `VARCHAR` + `CHECK` enum constraints and partial indexes:

```mermaid
erDiagram
    KITCHENS ||--o{ BINS : "owns"
    KITCHENS ||--o{ WALLET_TRANSACTIONS : "earns_and_saves"
    BUYERS ||--o{ ORDERS : "places"
    ORDERS ||--o{ BINS : "locks"
    ORDERS ||--o{ ORDER_STOPS : "collects_in_sequence"
    ORDERS ||--|| ORDER_ROUTES : "has_route"
    BINS ||--o{ AUDIT_LOG : "hash_chained_history"
    BINS ||--o{ ORDER_STOPS : "assigned_to_stop"

    IDEMPOTENCY_KEYS {
        string key PK
        string payload_hash
        jsonb response_body
    }
    AI_VERDICT_CACHE {
        string image_hash PK
        string detected_category
        numeric purity_score
    }
```

---

## 🚀 Quick Start

### 1. Backend (Docker Compose — 3 Commands)

From [`loopkitchen/backend/`](backend/):

```bash
# 1. Create your environment file (ensure QR_HMAC_SECRET has >= 32 characters)
cp .env.example .env

# 2. Start PostgreSQL 16 + FastAPI (auto-runs Alembic migrations & seeds if empty)
docker compose up --build
```

The API is live at `http://localhost:8000` and interactive OpenAPI/Swagger docs at `http://localhost:8000/docs`.

<details>
<summary><b>Alternative: Local Python (without Docker for API)</b></summary>

```bash
cd backend
python -m venv .venv
# Windows: .venv\Scripts\activate  |  macOS/Linux: source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env

# Ensure PostgreSQL 15+ is running and DATABASE_URL in .env matches
alembic upgrade head
python -m scripts.seed
uvicorn app.main:app --host 0.0.0.0 --port 8000 --workers 1
```

> [!NOTE]
> Always run Uvicorn with `--workers 1`: the WebSocket connection registry, rate limiter, AI circuit breaker, and 200-line telemetry ring buffer live in process memory.

</details>

### 2. Frontend (Flutter Web)

From [`loopkitchen/loopkitchen-frontend/flutter/`](loopkitchen-frontend/flutter/):

```bash
flutter pub get
flutter run -d chrome \
  --dart-define=API_BASE_URL=http://localhost:8000
```

Optionally pass `--dart-define=DEMO_KITCHEN_ID=<uuid>` and `--dart-define=DEMO_BUYER_ID=<uuid>` (printed or deterministic from `seed.py`), or configure all three directly inside the app's **Demo Operations (`/ops`)** setup checklist.

### 3. Verify Everything (Golden Path, Concurrency & Pytest)

Run from [`loopkitchen/backend/`](backend/) against a running API:

```bash
# Full 10-step Golden Path (409 shortfall -> POS sync -> contaminated/clean AI -> 201 order -> 4 pickups -> wallet/ledger -> <1s reset)
python -m scripts.golden_path http://127.0.0.1:8000

# Concurrent double-booking check (fires 2 simultaneous 30 kg orders on a 35 kg pool -> asserts one 201 and one 409)
python -m scripts.concurrency_test http://127.0.0.1:8000

# Unit & integration test suite
pytest
```

---

## 📡 API Reference

All HTTP routes are mounted under `/api/v1` with a uniform error envelope (`{"error": {"code", "message", "details", "request_id"}}`).

| Domain | Method & Path | Key Behavior |
|---|---|---|
| **Kitchens** | `GET /api/v1/kitchens/{kitchen_id}/bins` | Lists kitchen bins sorted by label with HMAC-signed `qr_url` links |
| **POS** | `POST /api/v1/pos/sync` | Applies BOM ratios to sales; enforces `Idempotency-Key` header |
| **Scan & QR** | `GET /api/v1/scan/{bin_id}?sig=...` | Validates HMAC pre-DB; returns state-driven `action` (`UPLOAD_PHOTO`, `CONFIRM_PICKUP`, `WAIT`, etc.) |
| **AI Verify** | `POST /api/v1/scan/{bin_id}/verify?sig=...` | Accepts multipart `image` (JPEG/PNG/WebP) or demo `sample_id`; runs 2-Tx `QC_PENDING` flow |
| **Driver** | `POST /api/v1/scan/{bin_id}/pickup?sig=...` | Confirms pickup (`LOCKED_IN_POOL → IN_TRANSIT`); completes order, credits payouts & resets bins on final stop |
| **Pool** | `GET /api/v1/pool/summary` | Live `VERIFIED_PURE` kg, bin counts, and kitchen counts across all 3 categories |
| **Orders** | `POST /api/v1/orders` | Spatial pooling (`FOR UPDATE SKIP LOCKED`), price snapshot, and OSRM/fallback routing |
| **Orders** | `GET /api/v1/orders/{order_id}` | Order totals, `engine_telemetry`, and per-stop payout breakdown |
| **Orders** | `GET /api/v1/orders/{order_id}/route` | Ordered pickup stops, GeoJSON `LineString`, distance, duration, and estimated CO₂ |
| **Wallet** | `GET /api/v1/kitchens/{kitchen_id}/wallet` | Derived balance, total earnings, disposal fees saved, and transaction history |
| **ESG** | `GET /api/v1/kitchens/{kitchen_id}/esg-report` | `SAMPLE` ESG compliance payload with per-bin SHA-256 ledger proof hashes |
| **Audit** | `GET /api/v1/bins/{bin_id}/ledger/verify` | Walks and cryptographically verifies the bin's entire SHA-256 `audit_log` chain |
| **System** | `GET /api/v1/system/health` | Reports API readiness (`warming_up` / `ready`), DB, AI breaker state, routing, and `reset_enabled` |
| **System** | `POST /api/v1/system/reset-demo` | Exclusive advisory-locked restore of all seed kitchens, buyers, bins, and genesis chains (`< 1 s`) |
| **Realtime** | `WS /api/v1/ws/events` | Pushes `POS_SYNCED`, `BIN_STATE_CHANGED`, `QC_COMPLETED`, `POOL_UPDATED`, `ORDER_*`, `WALLET_UPDATED`, `DEMO_RESET` |
| **Telemetry** | `WS /api/v1/system/logs/stream` | Streams live backend telemetry (200-line ring buffer) with secret & `?sig=` redaction |

---

## 📁 Repository Structure

```text
loopkitchen/
├── docs/
│   └── images/                            # Rendered hero, perspective & purity pipeline PNGs
├── backend/
│   ├── alembic/
│   │   └── versions/0001_initial.py       # 10-table PostgreSQL schema + CHECK constraints
│   ├── app/
│   │   ├── assets/samples/                # Allow-listed demo JPEGs + manifest.json
│   │   ├── core/                          # DB advisory locks, errors, geo, HMAC/image security, WS hub, breaker
│   │   ├── models/                        # SQLAlchemy 2.0 async models & enums
│   │   ├── modules/
│   │   │   ├── bins/                      # State machine, QR scan & pickup service
│   │   │   ├── kitchens/                  # Kitchen bin listing & signed QR URL builder
│   │   │   ├── ledger/                    # SHA-256 hash-chained audit log writer & verifier
│   │   │   ├── orders/                    # Greedy spatial pooling & order lifecycle
│   │   │   ├── pool/                      # Live VERIFIED_PURE supply summary
│   │   │   ├── pos/                       # BOM waste calculation & idempotent POS sync
│   │   │   ├── purity/                    # Gemini Vision client, cache & fallback chain
│   │   │   ├── routing/                   # OSRM /trip client + local TSP fallback
│   │   │   ├── system/                    # Seed universe, health, reset-demo & QC sweeper
│   │   │   └── wallet/                    # Derived wallet balances & sample ESG report
│   │   ├── ws/                            # WebSocket event & telemetry log routers
│   │   ├── config.py                      # Settings & single-source-of-truth RULES
│   │   └── main.py                        # FastAPI app factory, CORS & lifespan hooks
│   ├── md_files/                          # PRD, app flow, architecture, DB, security & feature specs
│   ├── scripts/                           # seed.py, golden_path.py, concurrency_test.py
│   ├── tests/                             # Phase 0–5 pytest suite (state machine, BOM, pool, ledger, OpenAPI)
│   ├── docker-compose.yml
│   └── Dockerfile
└── loopkitchen-frontend/
    └── flutter/
        ├── lib/
        │   ├── core/                      # API client, AppState (WS + polling), error copy, formatting, tokens
        │   ├── widgets/                   # ActivityFeed, ErrorNotice, RealRoutePainter schematic, TickerBand
        │   ├── app.dart                   # GoRouter 7-screen "Verified Material" shell & pages
        │   └── main.dart
        ├── test/widget_test.dart
        ├── REDESIGN.md                    # WCAG AA token & typography spec
        └── UX_CHANGES.md                  # Screen-by-screen UX & API alignment notes
```

---

## 👥 Core Contributors

A huge shoutout to the engineers and builders who brought **AFTRSTOK** to life:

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

<td align="center " width="180">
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
| **Amit Kumar Jena** | `@AmitxCode07` | [github.com/AmitxCode07](https://github.com/AmitxCode07) |
| **Ritupragnya Bal** | `@ritupragnyabal` | [github.com/ritupragnyabal](https://github.com/ritupragnyabal) |
| **Swapnajit Mohapatra** | `@SWAPnajitMohapatra1307` | [github.com/SWAPnajitMohapatra1307](https://github.com/SWAPnajitMohapatra1307) |
| **Shashank Parmar** | `@shashankmeaw` | [github.com/shashankmeaw](https://github.com/shashankmeaw) |

---
