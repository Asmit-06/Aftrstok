# 09 · Feature Spec: Hash-Chained Ledger, Wallet, ESG & Demo Ops
**Project:** LoopKitchen  
**Depends on:** `01_PRD.md`, `02_APP_FLOW.md`, `03_ARCHITECTURE_AND_TECH_STACK.md`, `04_DATABASE_SCHEMA.md`, `05_SECURITY.md`, `06_FEATURE_QR_BIN_STATE_MACHINE.md`, `08_FEATURE_POOLING_AND_ROUTING.md`  
**Feeds into:** Deployment config, verification scripts (`scripts/golden_path.py`), and README

---

## 1. Purpose & Scope

This document specifies the **proof, payout, and operational backbone** of LoopKitchen:
- **Hash-Chained Audit Ledger (`ledger/`):** Append-only per-bin SHA-256 chain and chain verification (`GET /api/v1/bins/{bin_id}/ledger/verify`).
- **Derived Wallet & Payouts (`wallet/`):** Order-completion crediting and derived wallet summary (`GET /api/v1/kitchens/{kitchen_id}/wallet`).
- **Sample ESG / Compliance Report Data (`GET /api/v1/kitchens/{kitchen_id}/esg-report`):** Aggregated impact data and ledger proofs for frontend PDF rendering.
- **Demo Ops & Realtime Infrastructure (`system/`, `ws/`):** One-click demo reset (`POST /api/v1/system/reset-demo`), health check (`GET /api/v1/system/health`), the `QC_PENDING` timeout sweeper, WebSocket endpoints (`/ws/events`, `/system/logs/stream`), and the `golden_path.py` verification script.

---

## 2. Module Files & Responsibilities

| File | Responsibility |
|---|---|
| `app/modules/ledger/service.py` | `append_audit()` (called only by `transition()`), `verify_bin_chain()`, canonical JSON & SHA-256 hashing. |
| `app/modules/wallet/service.py` | `credit_order_payouts()` (called on order completion), derived wallet query, ESG report assembly. |
| `app/modules/wallet/router.py` | Thin FastAPI routes for `/kitchens/{id}/wallet`, `/kitchens/{id}/esg-report`, and `/bins/{bin_id}/ledger/verify`. |
| `app/modules/wallet/schemas.py` | `WalletResponse`, `WalletTransactionOut`, `EsgReportResponse`, `LedgerVerifyResponse`. |
| `app/modules/system/seed.py` | `restore_seed_state(session)` shared by startup `--if-empty` seed and `POST /system/reset-demo`. |
| `app/modules/system/sweeper.py` | Background `asyncio` loop (every 10 s) reverting `QC_PENDING` bins stuck `> 30 s` to `qc_prev_state`. |
| `app/modules/system/service.py` | Reset orchestration (with `RESET_ENABLED` and exclusive advisory lock) and health status reporting. |
| `app/modules/system/router.py` | Thin FastAPI routes for `POST /system/reset-demo` and `GET /system/health`. |
| `app/ws/router.py` | WebSocket endpoints `/api/v1/ws/events` and `/api/v1/system/logs/stream` with Origin check, limits, and heartbeat. |
| `scripts/golden_path.py` | End-to-end 10-step HTTP verification script runnable against local or hosted URLs. |

---

## 3. Hash-Chained Audit Ledger (`ledger/`)

### 3.1 Hash Specification (`04_DATABASE_SCHEMA.md` §8)

One independent hash chain **per bin**, linked by `prev_hash`.

```python
GENESIS_PREV_HASH = "0" * 64

def canonical_json(data: dict) -> str:
    return json.dumps(data, sort_keys=True, separators=(",", ":"), ensure_ascii=True)

def compute_audit_hash(
    *,
    prev_hash: str,
    bin_id: UUID,
    seq: int,
    from_state: str | None,
    to_state: str,
    actor: str,
    meta: dict,
    created_at: datetime,
) -> str:
    created_at_iso = created_at.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
    payload = "|".join([
        prev_hash,
        str(bin_id).lower(),
        str(seq),
        from_state or "",
        to_state,
        actor,
        canonical_json(meta),
        created_at_iso,
    ])
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()
```

**Critical rules:**
1. **No floats in `meta`:** All numbers (weights, purity, money) must be stored as strings (e.g. `"weight_kg": "15.04"`). PostgreSQL `JSONB` can re-format numeric values (`1.50` → `1.5`), which would break hash re-computation.
2. **No secrets in `meta`:** Never write `sig`, API keys, or image bytes.
3. **Append-only:** `append_audit()` runs inside `transition()` while the bin row is locked `FOR UPDATE`:
   - Fetch latest `(seq, hash)` for `bin_id` (`ORDER BY seq DESC LIMIT 1`).
   - `seq = (last.seq + 1) if last else 1`; `prev_hash = last.hash if last else GENESIS_PREV_HASH`.
   - Set `created_at = datetime.now(timezone.utc)` in Python, compute `hash`, and `INSERT`.

### 3.2 Endpoint: `GET /api/v1/bins/{bin_id}/ledger/verify`

- **Auth:** Open demo (`60 / min / IP`)
- **Operation ID:** `verify_bin_ledger`
- **Tag:** `Ledger & Wallet`

**Behavior:**
1. Verify `bin_id` exists in `bins` (else `404 BIN_NOT_FOUND`).
2. Read all `audit_log` rows for `bin_id` ordered by `seq ASC`.
3. Walk every row:
   - Check `row.prev_hash == expected_prev_hash` (`GENESIS_PREV_HASH` for `seq == 1`, previous `row.hash` otherwise).
   - Recompute `compute_audit_hash(...)` and check equality with `row.hash`.
4. Return `valid: true` (or `valid: false` with `broken_at_seq`).

**Response (`200 OK`):**
```json
{
  "bin_id": "7f3a1b2c-...",
  "valid": true,
  "entry_count": 6,
  "latest_hash": "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08",
  "broken_at_seq": null,
  "note": "Tamper-evident hash chain (not a blockchain; proves integrity against a trusted latest hash)."
}
```

---

## 4. Derived Wallet & Payouts (`wallet/`)

### 4.1 Order-Completion Crediting (`wallet/service.py`)

Called **only** from `POST /scan/{bin_id}/pickup` inside the order-completion `unit_of_work` transaction (file 06 §6):

1. For each `stop` in `order_stops`:
   - `payout_inr = (stop.weight_kg * order.kitchen_payout_per_kg).quantize(Decimal("0.01"))`
   - `saving_inr = (stop.weight_kg * order.disposal_fee_per_kg).quantize(Decimal("0.01"))`
   - Insert `WalletTransaction(kitchen_id=stop.kitchen_id, order_id=order.id, bin_id=stop.bin_id, type=WalletTxnType.PAYOUT, amount_inr=payout_inr, kg=stop.weight_kg)`.
   - Insert `WalletTransaction(kitchen_id=stop.kitchen_id, order_id=order.id, bin_id=stop.bin_id, type=WalletTxnType.DISPOSAL_SAVING, amount_inr=saving_inr, kg=stop.weight_kg)`.
2. Database unique constraint `uq_wallet_order_bin_type (order_id, bin_id, type)` guarantees double-payout is impossible even under application bugs.
3. For each distinct credited `kitchen_id`, compute the updated `balance_inr` and queue `WALLET_UPDATED` (`{"kitchen_id": str(kid), "balance_inr": float(balance)}`).
4. Emit telemetry: `WALLET: credited order <id[:8]> total payout ₹750.60 across 4 bins`.

### 4.2 Endpoint: `GET /api/v1/kitchens/{kitchen_id}/wallet`

- **Auth:** Open demo (`60 / min / IP`)
- **Operation ID:** `get_kitchen_wallet`
- **Tag:** `Ledger & Wallet`

**Behavior:**
1. Verify `kitchen_id` exists (else `404 KITCHEN_NOT_FOUND`).
2. Run the derived balance query (`04_DATABASE_SCHEMA.md` §10):
   - `balance_inr` = `SUM(amount_inr) WHERE type = 'PAYOUT'`
   - `total_earned_inr` = `balance_inr` (no withdrawals in MVP)
   - `disposal_fees_saved_inr` = `SUM(amount_inr) WHERE type = 'DISPOSAL_SAVING'`
   - `kg_diverted_total` = `SUM(kg) WHERE type = 'PAYOUT'`
3. Fetch the last `N = 20` transactions ordered by `created_at DESC`.

**Response (`200 OK`):**
```json
{
  "kitchen_id": "a1b2c3d4-...",
  "balance_inr": 1470.6,
  "total_earned_inr": 1470.6,
  "disposal_fees_saved_inr": 392.16,
  "kg_diverted_total": 98.04,
  "transactions": [
    {
      "id": "...",
      "order_id": "9c8d7e6f-...",
      "bin_id": "7f3a1b2c-...",
      "type": "PAYOUT",
      "amount_inr": 225.6,
      "kg": 15.04,
      "note": null,
      "created_at": "2026-01-01T12:05:00Z"
    }
  ]
}
```

### 4.3 Endpoint: `GET /api/v1/kitchens/{kitchen_id}/esg-report`

- **Auth:** Open demo (`60 / min / IP`)
- **Operation ID:** `get_kitchen_esg_report`
- **Tag:** `Ledger & Wallet`

**Behavior:**
1. Verify `kitchen_id` exists (else `404 KITCHEN_NOT_FOUND`).
2. Aggregate the kitchen's wallet totals (`kg_diverted_total`, `total_earned_inr`, `disposal_fees_saved_inr`) and compute `co2_diverted_kg_estimated = (kg_diverted_total * RULES.diversion_factor_kgco2_per_kg).quantize(Decimal("0.01"))`.
3. For each bin owned by the kitchen, run `ledger_service.verify_bin_chain()` to include `entry_count`, `latest_hash`, and `valid`.
4. Return structured JSON for the Flutter frontend to render as a PDF. Must include `"document_label": "SAMPLE"` and `"disclaimer"` explicitly stating it is a sample report and not an official FSSAI or government certificate (`01_PRD.md` §6.6).

---

## 5. Demo Ops & Background Tasks (`system/`)

### 5.1 Endpoint: `POST /api/v1/system/reset-demo`

- **Auth:** Open demo, guarded by `settings.RESET_ENABLED`
- **Rate limit:** `3 / min / IP` (bucket: `reset`)
- **Operation ID:** `reset_demo`
- **Tag:** `System`

**Behavior (`04_DATABASE_SCHEMA.md` §12 & `05_SECURITY.md` §11):**
1. If `not settings.RESET_ENABLED` → return `403 RESET_DISABLED` immediately.
2. Open a single transaction:
   - `SET LOCAL lock_timeout = '5s'`
   - `SELECT pg_advisory_xact_lock(:ADVISORY_KEY)` (**exclusive** — waits for all in-flight shared writers to finish).
   - Call `restore_seed_state(session)`:
     1. `DELETE FROM wallet_transactions, order_stops, order_routes, audit_log, idempotency_keys, ai_verdict_cache` (never `TRUNCATE`).
     2. Upsert the 12 kitchens, 3 buyers, and 16 bins (`INSERT ... ON CONFLICT (id) DO UPDATE`) to seed values, resetting `order_id = NULL`, `version = 1`, and clearing non-seed QC/verdict columns.
     3. `DELETE FROM orders`.
     4. Re-insert the 16 genesis `audit_log` rows and K01's 2 seed wallet history rows.
   - Commit.
3. **After commit:** Broadcast `DEMO_RESET` (`{"event": "DEMO_RESET", "ts": ..., "data": {}}`) to `/ws/events` and emit telemetry `SYSTEM: demo reset completed (X ms)`.
4. Target latency: `< 1 s`. The in-memory demo AI manifest is never wiped.

### 5.2 Endpoint: `GET /api/v1/system/health`

- **Auth:** Open (`60 / min / IP`)
- **Operation ID:** `get_system_health`
- **Tag:** `System`

**Response (`200 OK`):**
```json
{
  "status": "ready",
  "db": "ok",
  "ai": "closed",
  "routing": "osrm",
  "reset_enabled": true
}
```
- `status`: `"warming_up"` during startup lifespan until migrations, `--if-empty` seed, manifest load, and `SELECT 1` finish; then `"ready"`.
- `ai`: `"forced_fallback"` if `FORCE_AI_FALLBACK=true` or `GEMINI_API_KEY` empty; otherwise breaker state (`"closed"`, `"open"`, `"half_open"`).
- `routing`: `"fallback"` if `FORCE_OSRM_FALLBACK=true`, else `"osrm"`.

### 5.3 `QC_PENDING` Timeout Sweeper (`system/sweeper.py`)

- Started in FastAPI lifespan; cancelled cleanly on shutdown.
- Runs every **10 seconds**.
- Inside its own `unit_of_work` (acquires shared advisory lock):
  ```sql
  SELECT id FROM bins
  WHERE state = 'QC_PENDING'
    AND qc_started_at < now() - make_interval(secs => :timeout)
  ORDER BY id
  FOR UPDATE SKIP LOCKED;
  ```
- For each stuck bin, calls `transition(ctx, bin, bin.qc_prev_state, Actor.SYSTEM, meta={"reason": "qc_timeout"})` and emits telemetry `SWEEPER: reverted stuck bin <id[:8]> to <qc_prev_state>`.

---

## 6. Realtime WebSockets & Redaction (`ws/router.py`)

| Endpoint | Purpose | On connect |
|---|---|---|
| `WS /api/v1/ws/events` | Domain events (11 event types from `02_APP_FLOW.md` §12) | Sends `{"event": "HELLO", "ts": ..., "data": {"server_time": ...}}` |
| `WS /api/v1/system/logs/stream` | Human-readable telemetry terminal lines | Replays last 200 buffered lines |

**Security & stability rules (`03_ARCHITECTURE_AND_TECH_STACK.md` §11 & `05_SECURITY.md` §8.2, §10):**
- **Origin check:** If `Origin` header is present and `APP_ENV != "dev"`, it must be in `ALLOWED_ORIGINS` (else close `1008`). Missing `Origin` is allowed for CLI scripts.
- **Connection caps:** Max **10** concurrent connections per IP, **100** total (else close `1013`).
- **Read-only:** Ignore client payloads except `PONG` frames (max 256 bytes).
- **Heartbeat:** Send `{"event": "PING"}` every 20 s; drop after 2 missed beats. Send timeout `1 s` per client so slow clients never block broadcasts.
- **Redaction:** `/system/logs/stream` must **never** emit `sig`, full QR URLs, IP addresses, headers, SQL, tracebacks, or env vars.

---

## 7. Verification Script (`scripts/golden_path.py`)

Runs the exact 10-step golden path (`02_APP_FLOW.md` §14) over real HTTP against any `<base_url>` and asserts:
1. `POST /orders` (50 kg citrus) → `409 INSUFFICIENT_SUPPLY` (`available_kg == 35.0`, `shortfall_kg == 15.0`).
2. `POST /pos/sync` (94 `fresh_orange_juice` on K01) → `200`, Bin #01 `FILLING`, `15.04 kg`.
3. `GET /scan/{bin01}?sig=` → `action == "UPLOAD_PHOTO"`.
4. `POST /scan/{bin01}/verify` (`sample_id=citrus_contaminated`) → `CONTAMINATED_LOCKED`.
5. `POST /scan/{bin01}/verify` (`sample_id=citrus_clean`) → `VERIFIED_PURE`; `GET /pool/summary` shows `50.04 kg`.
6. `POST /orders` (50 kg citrus) → `201`, 4 bins locked, `buyer_total_inr == 1000.80`, `kitchen_payout_total_inr == 750.60`, `platform_margin_inr == 250.20`, valid route returned.
7. `GET /scan/{bin01}?sig=` → `action == "CONFIRM_PICKUP"`.
8. `POST /scan/{bin}/pickup?sig=` on all 4 bins → final pickup returns `order_status == "COMPLETED"`.
9. `GET /kitchens/{k01}/wallet` → `balance_inr == 1470.60`, `disposal_fees_saved_inr == 392.16`; `GET /bins/{bin01}/ledger/verify` → `valid == true`.
10. `POST /system/reset-demo` → `200` in `< 1 s`; `GET /pool/summary` restored to `35.00 kg`.

---

## 8. Acceptance Checklist

- [ ] `GET /bins/{bin_id}/ledger/verify` returns `valid: true` on all 16 seeded bins and after a full golden-path run
- [ ] Tampering with a single `audit_log.meta` field in Postgres causes `ledger/verify` to return `valid: false` with the exact `broken_at_seq`
- [ ] Wallet balance is derived by query (no stored balance column) and matches `₹1470.60` / `₹392.16` after the golden path
- [ ] `GET /kitchens/{id}/esg-report` includes `document_label: "SAMPLE"` and per-bin chain proofs
- [ ] `POST /system/reset-demo` completes in `< 1 s`, preserves all 16 bin UUIDs and QR signatures, and emits `DEMO_RESET`
- [ ] `POST /system/reset-demo` returns `403 RESET_DISABLED` when `RESET_ENABLED=false` and `429` on the 4th call within 1 minute
- [ ] `QC_PENDING` sweeper reverts a bin stuck `> 30 s` back to its `qc_prev_state` (`FILLING` or `CONTAMINATED_LOCKED`)
- [ ] `GET /system/health` accurately reports `warming_up` → `ready`, DB status, AI breaker state, and routing source
- [ ] `scripts/golden_path.py` passes 3 times in a row, and also passes with `FORCE_AI_FALLBACK=true` and `FORCE_OSRM_FALLBACK=true`

---

## 9. Prompt Hint (for Antigravity / Cursor)

> "Read `04_DATABASE_SCHEMA.md`, `05_SECURITY.md`, and `09_FEATURE_LEDGER_WALLET_AND_DEMO_OPS.md`. Implement `app/modules/ledger/service.py` (exact hash-chain spec with string-only numbers in `meta` and `verify_bin_chain`), `app/modules/wallet/` (derived wallet query, `credit_order_payouts`, and `SAMPLE` ESG report), `app/modules/system/` (`restore_seed_state`, guarded `POST /system/reset-demo` with exclusive advisory lock and 5 s lock timeout, `GET /system/health`, and the 10 s `QC_PENDING` sweeper), `app/ws/router.py` (Origin check, connection caps, 20 s PING, 200-line log replay), and `scripts/golden_path.py`. Verify that `golden_path.py` passes 3 times in a row."
````[cite: 1, 2, 3, 4, 5]