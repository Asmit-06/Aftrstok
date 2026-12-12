# 02 · Application Flow

**Project:** LoopKitchen  
**Depends on:** `01_PRD.md`  
**Feeds into:** 03 (architecture), 04 (schema), 06-09 (feature specs)

---

## 1. Purpose & Scope

This document defines **how data and control move through the backend** for the full journey:

POS sync → QR scan → AI check → verified supply → buyer order → pooling → route → driver pickup → payout.

It defines:
- Who triggers what (actors and entry points)
- The two state machines (Bin and Order) and every legal transition
- One sequence diagram per flow
- The realtime events emitted at each step
- What happens when something fails

It does NOT define table columns (file 04), security details (file 05), or per-feature internals (files 06-09).

---

## 2. Actors & Entry Points

There is no login. Access control comes from (a) HMAC-signed QR links for anything touching a specific bin, and (b) open demo endpoints for dashboard and buyer actions (see file 05).

| Actor | Where they act | Backend entry points |
|---|---|---|
| **Kitchen Manager** | Dashboard (laptop) | `POST /pos/sync`, `GET /kitchens/{id}/bins`, `GET /kitchens/{id}/wallet` |
| **Kitchen Manager / Judge** | Scan page (phone or on-screen simulator) | `GET /scan/{bin_id}?sig=`, `POST /scan/{bin_id}/verify` |
| **Bulk Buyer** | Buyer dashboard | `GET /pool/summary`, `POST /orders`, `GET /orders/{id}`, `GET /orders/{id}/route` |
| **Driver** | Same scan page, state-aware | `GET /scan/{bin_id}?sig=`, `POST /scan/{bin_id}/pickup` |
| **Judge (ops)** | Navbar and terminal | `POST /system/reset-demo`, `GET /system/health`, WS `/system/logs/stream` |
| **Frontend (all)** | Any screen | WS `/ws/events` (realtime), REST polling as fallback |

---

## 3. System-Level Flow: How Mode 2 Depends on Mode 1

```mermaid
flowchart LR
    subgraph M1["MODE 1: Kitchen Supply"]
        A[POS Sync] --> B[Bin: FILLING<br/>predicted kg]
        B --> C[QR Scan + Photo]
        C --> D{AI Purity Check}
        D -- "≥95% and clean" --> E[Bin: VERIFIED_PURE]
        D -- "dirty" --> F[Bin: CONTAMINATED_LOCKED]
        F -- "fix and rescan" --> C
    end
    subgraph POOL["LIVE SUPPLY POOL (a query, not a table)"]
        E --> P["All bins WHERE state = VERIFIED_PURE<br/>grouped by category"]
    end
    subgraph M2["MODE 2: Bulk Buyer"]
        P --> G[GET /pool/summary]
        G --> H[POST /orders: kg + category]
        H --> I{Enough supply?}
        I -- No --> J[409 INSUFFICIENT_SUPPLY<br/>nothing locked]
        I -- Yes --> K[Lock bins atomically<br/>Bin: LOCKED_IN_POOL]
        K --> L[Compute route]
    end
    L --> M[Driver scans same QR<br/>Bin: IN_TRANSIT]
    M --> N[All stops done:<br/>Order COMPLETED<br/>wallet payout + ledger]
    N --> O[Bins reset to EMPTY_SANITIZED]
```

**Key design decision:** The pool is derived, never stored. It is always `SELECT ... WHERE state = 'VERIFIED_PURE'`. This removes a whole class of sync bugs, because there is no second counter that can drift out of step with the bins.

---

## 4. State Machines

### 4.1 Bin State Machine

```mermaid
stateDiagram-v2
    [*] --> EMPTY_SANITIZED : seeded / reset after delivery
    EMPTY_SANITIZED --> FILLING : POS sync adds weight
    FILLING --> FILLING : POS sync adds more weight
    FILLING --> QC_PENDING : verify requested (processing lock)
    CONTAMINATED_LOCKED --> QC_PENDING : re-verify requested
    QC_PENDING --> VERIFIED_PURE : AI approves
    QC_PENDING --> CONTAMINATED_LOCKED : AI rejects
    QC_PENDING --> FILLING : processing timeout (30 s)
    VERIFIED_PURE --> LOCKED_IN_POOL : buyer order locks bin
    LOCKED_IN_POOL --> IN_TRANSIT : driver confirms pickup
    IN_TRANSIT --> EMPTY_SANITIZED : order completes (delivery simulated)
```

#### Transition Table (the only legal moves)

| From | To | Trigger | Actor tag (audit) | Guard |
|---|---|---|---|---|
| `EMPTY_SANITIZED` | `FILLING` | POS sync | `POS_WEBHOOK` | `predicted kg > 0` |
| `FILLING` | `FILLING` | POS sync (new batch) | `POS_WEBHOOK` | new idempotency key |
| `FILLING` | `QC_PENDING` | verify request | `KITCHEN_SCAN` | valid signature, `weight > 0` |
| `CONTAMINATED_LOCKED` | `QC_PENDING` | verify request | `KITCHEN_SCAN` | valid signature |
| `QC_PENDING` | `VERIFIED_PURE` | AI result | `AI_GATEKEEPER` | `purity ≥ 95` and no contaminants |
| `QC_PENDING` | `CONTAMINATED_LOCKED` | AI result | `AI_GATEKEEPER` | `purity < 95` or any contaminant |
| `QC_PENDING` | `FILLING` | timeout sweeper | `SYSTEM` | stuck > 30 s |
| `VERIFIED_PURE` | `LOCKED_IN_POOL` | order creation | `BUYER_ORDER` | inside the pooling transaction |
| `LOCKED_IN_POOL` | `IN_TRANSIT` | pickup confirm | `DRIVER_SCAN` | valid signature |
| `IN_TRANSIT` | `EMPTY_SANITIZED` | order completion | `SYSTEM` | all bins in the order are `IN_TRANSIT` |

Any other transition is rejected with `409 ILLEGAL_STATE_TRANSITION`.

**POS sync rule for non-accepting bins:**  
POS sync only adds weight to bins in `EMPTY_SANITIZED` or `FILLING`. If the bin is in any other state (already verified, locked, and so on), adding waste would invalidate its verification. That bin is skipped, and the response lists it under `skipped` with reason `BIN_NOT_ACCEPTING`.

### 4.2 Order State Machine

```mermaid
stateDiagram-v2
    [*] --> POOLED : bins locked (transaction committed)
    POOLED --> ROUTED : route computed (OSRM or fallback)
    ROUTED --> IN_TRANSIT : first pickup confirmed
    IN_TRANSIT --> COMPLETED : last pickup confirmed
    COMPLETED --> [*]
```

| From | To | Trigger |
|---|---|---|
| *(none)* | `POOLED` | `POST /orders` succeeds |
| `POOLED` | `ROUTED` | route stored (normally within the same request) |
| `ROUTED` | `IN_TRANSIT` | first bin pickup |
| `IN_TRANSIT` | `COMPLETED` | all bins in the order picked up |

There is no `FAILED` state in the happy design. An order that can't be satisfied is never created (`409` is returned and nothing is persisted). This is deliberate, so there is nothing to clean up.

---

## 5. Flow A: POS Sync (Mode 1 Supply Creation)

**Trigger:** The Kitchen dashboard "Sync POS" button, or an external webhook call.

```mermaid
sequenceDiagram
    autonumber
    participant UI as Dashboard
    participant API as FastAPI
    participant BOM as BOM Engine
    participant DB as PostgreSQL
    participant WS as Event Bus

    UI->>API: POST /pos/sync<br/>Idempotency-Key + {kitchen_id, items[]}
    API->>DB: Lookup idempotency key
    alt key already processed
        DB-->>API: stored response
        API-->>UI: 200 same response (replayed=true)
    else new key
        API->>BOM: items[] → kg per category (ratio config)
        BOM-->>API: {CITRUS_PEEL: 15.04, COFFEE_GROUNDS: 3.6}
        API->>DB: BEGIN
        API->>DB: SELECT bins for kitchen FOR UPDATE
        loop each category
            API->>DB: add weight, state → FILLING (if accepting)
            API->>DB: write audit entry (POS_WEBHOOK)
        end
        API->>DB: store idempotency key + response
        API->>DB: COMMIT
        API->>WS: emit POS_SYNCED + BIN_STATE_CHANGED (per bin)
        API-->>UI: 200 {bins_updated[], skipped[], replayed=false}
    end
```

### Rules
- `Idempotency-Key` is required. Without it, the response is `400 IDEMPOTENCY_KEY_REQUIRED`.
- Unknown menu items go into `ignored_items[]` and never fail the call.
- Unknown `kitchen_id` returns `404 KITCHEN_NOT_FOUND`.
- Weights are rounded to 2 decimals after summing, not per item.
- Demo payload: 94 fresh orange juices produces `15.04 kg` of citrus peel (`94 × 0.160`).

---

## 6. Flow B: Scan & Verify (Mode 1 Trust Layer)

The same QR is scanned twice in a bin's life, by the kitchen and then by the driver. The `GET /scan` response depends entirely on bin state. See the decision table in Section 9.

### 6.1 Kitchen Scan, Upload, and AI Check

```mermaid
sequenceDiagram
    autonumber
    participant Ph as Phone / Simulator
    participant API as FastAPI
    participant SEC as HMAC Verifier
    participant DB as PostgreSQL
    participant AI as Gemini Vision
    participant WS as Event Bus
    participant Dash as Dashboard (laptop)

    Ph->>API: GET /scan/{bin_id}?sig=...
    API->>SEC: verify signature
    SEC-->>API: valid
    API->>WS: emit SCAN_OPENED
    WS-->>Dash: "Mobile connected to Bin #01"
    API->>DB: read bin state
    API-->>Ph: {state: FILLING, action: UPLOAD_PHOTO, predicted_kg: 15.04}
    Ph->>API: POST /scan/{bin_id}/verify (multipart image OR sample_id)
    API->>SEC: verify signature
    API->>API: validate image (type, size ≤ 5 MB)
    API->>API: image_hash = SHA-256(bytes)
    API->>DB: BEGIN, lock bin row, state → QC_PENDING, COMMIT
    API->>WS: emit BIN_STATE_CHANGED (QC_PENDING)
    API->>AI: analyze (timeout 3.5 s, circuit breaker)
    alt AI answers in time and JSON is valid
        AI-->>API: {purity, contaminants[], grade}
    else timeout / error / invalid JSON / breaker open
        API->>API: fallback → cache by image_hash (demo samples)
        Note over API: result marked source = "FALLBACK_CACHE"
    end
    API->>API: apply threshold (≥95 and no contaminants)
    API->>DB: BEGIN
    API->>DB: state → VERIFIED_PURE or CONTAMINATED_LOCKED<br/>save purity, contaminants, grade, image_hash
    API->>DB: write audit entry (AI_GATEKEEPER)
    API->>DB: COMMIT
    API->>WS: emit QC_COMPLETED + BIN_STATE_CHANGED + POOL_UPDATED
    API-->>Ph: 200 {approved, purity, contaminants[], fix_hint, source}
    WS-->>Dash: bin card turns green or red
```

### Rules
- Verify is idempotent per `(bin_id, image_hash)`. Re-sending the same image to a bin that already holds a result for that hash returns the stored result with no second AI call.
- The AI call happens outside any open DB transaction, so a slow AI never holds a row lock.
- The `QC_PENDING` state is the lock.
- If the process crashes mid-verify, the 30 s sweeper reverts `QC_PENDING` to `FILLING`.
- Fallback with no cache hit (a custom image while the AI is down): return `503 AI_UNAVAILABLE` with `retry_after`, and revert the bin to its previous state.
- Never invent a verdict.
- `POOL_UPDATED` is emitted only when the pool total actually changed (on approval).

### 6.2 Rejected-then-Fixed Loop

```text
FILLING ──verify(dirty photo)──▶ CONTAMINATED_LOCKED
   ▲                                   │
   │                                   │ response includes:
   │                                   │  contaminants: ["plastic_wrapper"]
   │                                   │  fix_hint: "Remove plastic and rescan"
   │                                   ▼
   └──────── (never) ────────── verify(clean photo) ──▶ QC_PENDING ──▶ VERIFIED_PURE
```

The bin goes from `CONTAMINATED_LOCKED` straight into `QC_PENDING` again on re-verify. It does not pass through `FILLING`.

---

## 7. Flow C: Buyer Order & Pooling (Mode 2)

### 7.1 Read the Live Pool

`GET /pool/summary` returns, per category: `available_kg`, `bin_count`, `kitchen_count`, `updated_at`. This is a single aggregate query on `state = VERIFIED_PURE`.

### 7.2 Place a Bulk Order

```mermaid
sequenceDiagram
    autonumber
    participant B as Buyer UI
    participant API as FastAPI
    participant POOL as Pooling Engine
    participant DB as PostgreSQL
    participant R as Route Service
    participant OSRM as OSRM (public)
    participant WS as Event Bus

    B->>API: POST /orders<br/>{buyer_id, category, required_kg}
    API->>DB: BEGIN
    API->>DB: SELECT bins WHERE VERIFIED_PURE AND category<br/>FOR UPDATE SKIP LOCKED
    API->>POOL: rank by Haversine distance to buyer<br/>(tiebreak: heavier first)
    POOL->>POOL: take whole bins until Σkg ≥ required_kg
    alt Σ available < required_kg
        API->>DB: ROLLBACK
        API-->>B: 409 INSUFFICIENT_SUPPLY<br/>{available_kg, shortfall_kg}
    else enough
        API->>DB: INSERT order (POOLED)
        API->>DB: UPDATE bins → LOCKED_IN_POOL (order_id, version+1)
        API->>DB: audit entries (BUYER_ORDER)
        API->>DB: COMMIT
        API->>WS: emit ORDER_CREATED + POOL_UPDATED
        API->>R: build route (kitchens + buyer factory)
        R->>OSRM: /trip (timeout 2 s)
        alt OSRM ok
            OSRM-->>R: sequence + geometry + km + minutes
        else timeout / error
            R->>R: nearest-neighbor fallback<br/>straight-line geometry
            Note over R: route.source = "LOCAL_FALLBACK"
        end
        R-->>API: route
        API->>DB: save route, order → ROUTED
        API->>WS: emit ORDER_ROUTED
        API-->>B: 201 {order, breakdown[], route, totals}
    end
```

### Rules
- One transaction, all or nothing. No bin is ever left half-locked.
- `FOR UPDATE SKIP LOCKED` means two simultaneous buyers never wait on each other. The loser sees fewer bins and, if they fall short, gets a clean `409 INSUFFICIENT_SUPPLY`. The winner proceeds.
- Whole bins only (no splitting). Pooled weight may slightly exceed the request (for example `50.04 kg` for a `50 kg` order). The buyer is charged for the actual pooled kg.
- The route is computed after the commit. The database never waits on OSRM, and a routing failure can never undo a successful lock.
- The response includes `engine_telemetry: {bins_considered, bins_locked, radius_km, lock_ms}`. The frontend shows this as the `"pooled 6 bins in 14 ms"` line.

### 7.3 Get the Route

`GET /orders/{id}/route` returns `stops[]` (sequence, kitchen, bin, kg, lat/lng), `geometry` (GeoJSON LineString), `distance_km`, `duration_min`, `co2_saved_kg_estimated`, and `source` (`OSRM` or `LOCAL_FALLBACK`).

---

## 8. Flow D: Driver Pickup & Order Completion

```mermaid
sequenceDiagram
    autonumber
    participant Dr as Driver (phone / simulator)
    participant API as FastAPI
    participant DB as PostgreSQL
    participant L as Ledger + Wallet
    participant WS as Event Bus

    Dr->>API: GET /scan/{bin_id}?sig=...
    API->>DB: read bin (state = LOCKED_IN_POOL)
    API-->>Dr: {action: CONFIRM_PICKUP, order_id, stop_no, kg, kitchen}
    Dr->>API: POST /scan/{bin_id}/pickup?sig=...
    API->>DB: BEGIN
    API->>DB: lock bin + its order rows
    API->>DB: bin → IN_TRANSIT, audit (DRIVER_SCAN)
    opt first pickup of this order
        API->>DB: order → IN_TRANSIT
    end
    alt this was the last LOCKED_IN_POOL bin of the order
        API->>L: for each bin: credit kitchen wallet (kg × payout rate)<br/>+ disposal-fee-saved
        API->>DB: order → COMPLETED
        API->>DB: bins → EMPTY_SANITIZED (weight, purity cleared)
        API->>DB: ledger entries
    end
    API->>DB: COMMIT
    API->>WS: PICKUP_CONFIRMED (+ ORDER_COMPLETED + WALLET_UPDATED if final)
    API-->>Dr: 200 {picked_up, remaining_stops, order_status}
```

### Rules
- Pickup is idempotent. A second confirm on a bin already `IN_TRANSIT` returns `200` with `already_confirmed=true`. It is not an error and it never double-pays.
- Payout happens only on order completion, inside the same transaction. A payout can never exist for an uncompleted order.
- Stop order is advisory. The backend does not force the driver to follow the route sequence. An out-of-order pickup is logged with a flag, but still accepted.
- Payout uses the verified weight stored at lock time, not a recomputed value.
- Delivery to the buyer is simulated. Completion means "collected and delivered", and the README states this.

---

## 9. Scan Endpoint Decision Table

`GET /scan/{bin_id}?sig=` is the single entry point behind every QR code. It always returns `{bin, state, action, message}`.

| Bin state | `action` returned | Who it's for | What the UI shows |
|---|---|---|---|
| `EMPTY_SANITIZED` | `NONE` | Kitchen | "Bin is empty. Waiting for today's POS sync." |
| `FILLING` | `UPLOAD_PHOTO` | Kitchen | Camera / sample-image picker, predicted kg |
| `QC_PENDING` | `WAIT` | Kitchen | "Verification in progress..." (poll or WS) |
| `CONTAMINATED_LOCKED` | `UPLOAD_PHOTO` | Kitchen | Red alert with last contaminants and fix hint, plus uploader |
| `VERIFIED_PURE` | `VIEW_STATUS` | Kitchen | "Verified, X kg, listed in the buyer pool." No actions. |
| `LOCKED_IN_POOL` | `CONFIRM_PICKUP` | Driver | Order, stop number, kg, kitchen name, confirm button |
| `IN_TRANSIT` | `NONE` | Driver | "Already collected." |

Invalid or missing signature returns `403 INVALID_QR_SIGNATURE`, with no bin information leaked.

---

## 10. Flow E: Wallet, Ledger, ESG

- **Wallet:** `GET /kitchens/{id}/wallet` returns `balance_inr`, `total_earned_inr`, `disposal_fees_saved_inr`, `kg_diverted_total`, and the last *N* transactions. Credited only at order completion.
- **Ledger:** Every state change (Section 4.1) appends one hash-chained audit row. Chain is per bin. See file 09.
- **ESG data:** `GET /kitchens/{id}/esg-report` returns totals, per-bin ledger proofs, and the chain verification result. The frontend renders the PDF. The document is labelled `SAMPLE`.
- **Chain check:** `GET /bins/{bin_id}/ledger/verify` recomputes the hashes and returns `valid: true/false`.

---

## 11. Flow F: Demo Reset

`POST /system/reset-demo`:

1. Take a global advisory lock, so a reset can't collide with an in-flight order.
2. Truncate transactional tables (orders, routes, audit, wallet transactions, idempotency keys, AI cache entries from live calls).
3. Re-insert the seed dataset, with the same bin IDs and QR signatures, so printed or on-screen QR codes stay valid.
4. Emit `DEMO_RESET`. Every connected client refetches its data.

The target is under `1 s`, and it must be repeatable. The pre-seeded AI cache for the demo samples is never wiped.

---

## 12. Realtime Event Flow

One WebSocket, `/ws/events`. Every message has the shape:

```json
{
  "event": "BIN_STATE_CHANGED",
  "ts": "2025-01-01T12:00:00Z",
  "data": {}
}
```

| Event | Emitted when | Mode shown | `data` (key fields) |
|---|---|---|---|
| `SCAN_OPENED` | a valid QR is scanned | Kitchen | `bin_id`, `kitchen_id` |
| `POS_SYNCED` | POS sync commits | Kitchen | `kitchen_id`, `kg_by_category` |
| `BIN_STATE_CHANGED` | any bin transition | Both | `bin_id`, `from`, `to`, `weight_kg` |
| `QC_COMPLETED` | AI verdict stored | Kitchen | `bin_id`, `approved`, `purity`, `contaminants`, `source` |
| `POOL_UPDATED` | pool total changes | Buyer | `category`, `available_kg` |
| `ORDER_CREATED` | order committed | Buyer | `order_id`, `kg`, `bin_count` |
| `ORDER_ROUTED` | route saved | Buyer | `order_id`, `distance_km`, `source` |
| `PICKUP_CONFIRMED` | driver confirms | Both | `order_id`, `bin_id`, `remaining` |
| `ORDER_COMPLETED` | last pickup done | Both | `order_id` |
| `WALLET_UPDATED` | payout credited | Kitchen | `kitchen_id`, `balance_inr` |
| `DEMO_RESET` | reset finished | Both | *(none)* |

A second WebSocket, `/system/logs/stream`, carries human-readable telemetry lines for the terminal bar: `{ts, level, component, message, duration_ms?}`.

**Client fallback:** If the socket drops, the frontend polls `GET /pool/summary` and `GET /kitchens/{id}/bins` every 3 s until it reconnects. The REST endpoints are the source of truth. WebSocket events only make the UI feel instant.

---

## 13. Failure & Fallback Flows

| # | Failure | Detection | Behavior | User sees |
|---|---|---|---|---|
| 1 | Gemini timeout / 429 / 5xx | 3.5 s timeout or HTTP error | Retry once only if time remains, then check the hash cache | Normal result (`source: FALLBACK_CACHE`), or `503 AI_UNAVAILABLE` for an unknown image |
| 2 | Gemini returns malformed JSON | Pydantic validation fails | Treated like a failure, same path as #1 | Same as #1 |
| 3 | Gemini fails 3 times in a row | Circuit breaker opens for 60 s | Skip the AI call, go straight to the cache | Instant result |
| 4 | OSRM timeout or down | 2 s timeout | Nearest-neighbor route, straight lines | Route appears, labelled "approximate" |
| 5 | Two buyers want the same bins | `SKIP LOCKED` | First commits, second re-evaluates the remaining pool | One `201`, one `409` |
| 6 | Duplicate POS sync | Same `Idempotency-Key` | Return the stored response | Same numbers, no double count |
| 7 | Duplicate verify (double-tap) | `(bin_id, image_hash)` match | Return the stored result | Same verdict |
| 8 | Tampered or old QR | HMAC mismatch | `403`, nothing leaked | "Invalid QR code" |
| 9 | Driver scans a bin in the wrong state | State guard | `action: NONE` plus a message | "Nothing to do for this bin" |
| 10 | Crash during `QC_PENDING` | Sweeper (30 s) | Revert to `FILLING` | Can retry |
| 11 | DB cold start (free tier) | Slow first query | `/system/health` returns `warming_up` | Frontend shows a loading state |
| 12 | WebSocket drops | Client detects the close | Auto-reconnect plus REST polling | Slight delay, no breakage |
| 13 | Reset during an active demo | Advisory lock | Reset waits for in-flight transactions, then proceeds | Brief spinner |

Standard error body (the full convention is in file 03):

```json
{
  "error": {
    "code": "INSUFFICIENT_SUPPLY",
    "message": "Only 35.0 kg available",
    "details": {
      "available_kg": 35.0,
      "shortfall_kg": 15.0
    }
  }
}
```

---

## 14. Golden Path Trace (with concrete numbers)

**Seed assumption:** 3 kitchens hold verified citrus bins of 12, 11, and 12 kg (35 kg total). The demo kitchen, "FreshPressery Cafe", has an empty citrus bin. All names and numbers are illustrative seed data.

| # | Action | Endpoint | Result | Pool (citrus) |
|---|---|---|---|---|
| 1 | Buyer orders 50 kg | `POST /orders` | `409`, available `35.0`, shortfall `15.0` | `35.00` |
| 2 | Sync POS (94 orange juices) | `POST /pos/sync` | citrus bin `FILLING`, `15.04 kg` | `35.00` |
| 3 | Open the QR | `GET /scan/{id}` | `UPLOAD_PHOTO` | `35.00` |
| 4 | Verify with the contaminated sample | `POST /scan/{id}/verify` | rejected: `plastic_wrapper` → `CONTAMINATED_LOCKED` | `35.00` |
| 5 | Verify with the clean sample | `POST /scan/{id}/verify` | approved, `purity ≥ 95` → `VERIFIED_PURE` | `50.04` |
| 6 | Buyer orders 50 kg | `POST /orders` | `201`, 4 bins locked, route returned | `0.00` |
| 7 | Scan the same QR | `GET /scan/{id}` | `CONFIRM_PICKUP` | `0.00` |
| 8 | Confirm pickup at all 4 stops | `POST /scan/{id}/pickup` ×4 | the last one completes the order | `0.00` |
| 9 | Wallet | `GET /kitchens/{id}/wallet` | `+₹225.60` (`15.04 × ₹15`) plus fees saved | `0.00` |
| 10 | Reset | `POST /system/reset-demo` | seed restored | `35.00` |

Buyer is charged `50.04 kg × ₹20 = ₹1000.80`.

---

## 15. Endpoint Inventory (derived from this flow)

| Method | Path | Flow | Spec file |
|---|---|---|---|
| `POST` | `/pos/sync` | A | 07 |
| `GET` | `/kitchens/{id}/bins` | A, B | 06 |
| `GET` | `/kitchens/{id}/wallet` | E | 09 |
| `GET` | `/kitchens/{id}/esg-report` | E | 09 |
| `GET` | `/scan/{bin_id}` | B, D | 06 |
| `POST` | `/scan/{bin_id}/verify` | B | 07 |
| `POST` | `/scan/{bin_id}/pickup` | D | 06 / 09 |
| `GET` | `/bins/{bin_id}/ledger/verify` | E | 09 |
| `GET` | `/pool/summary` | C | 08 |
| `POST` | `/orders` | C | 08 |
| `GET` | `/orders/{id}` | C, D | 08 |
| `GET` | `/orders/{id}/route` | C | 08 |
| `POST` | `/system/reset-demo` | F | 09 |
| `GET` | `/system/health` | all | 09 |
| `WS` | `/ws/events` | realtime | 06 / 09 |
| `WS` | `/system/logs/stream` | telemetry | 09 |

All REST paths are served under the prefix `/api/v1`.

---

## 16. Latency Budget

| Step | Budget |
|---|---|
| Signature check | `< 5 ms` |
| `GET /scan`, `GET /pool/summary`, `GET /bins` | `< 100 ms` |
| `POST /pos/sync` | `< 300 ms` |
| `POST /scan/.../verify` (live AI) | `≤ 4 s` total |
| `POST /scan/.../verify` (cache fallback) | `< 500 ms` |
| Pooling transaction | `< 100 ms` |
| OSRM call (before fallback) | `≤ 2 s` |
| `POST /orders` end to end | `≤ 2.5 s` worst case (OSRM timeout), typically `< 600 ms` |
| Reset | `< 1 s` |

---

## 17. Acceptance Checklist

- [ ] Every transition in 4.1 and 4.2 exists in code, and every other transition is rejected with `409`
- [ ] Pool is computed by query, with no stored pool counter anywhere
- [ ] Each flow in Sections 5-8 has an integration test following its sequence diagram
- [ ] Section 13 failures 1-8 are each reproduced at least once by a test or script
- [ ] `QC_PENDING` is never held across an AI call inside an open DB transaction
- [ ] POS sync, verify, and pickup are all idempotent
- [ ] Payout can only occur inside the order-completion transaction
- [ ] The Section 14 trace passes 3 times in a row, using the exact numbers shown
- [ ] All 11 WebSocket events fire with the documented payload keys

---

## 18. Prompt Hint (for Antigravity / Cursor)

> "Read `01_PRD.md` and `02_APP_FLOW.md`. Implement the bin and order state machines as a single `transition(bin, to_state, actor)` function that enforces the table in 4.1 and writes the audit row. No endpoint may change state directly. Never call Gemini or OSRM while holding a database transaction. Emit WebSocket events only AFTER the transaction commits."