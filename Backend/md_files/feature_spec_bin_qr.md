# 06 · Feature Spec: QR Scan & Bin State Machine
**Project:** LoopKitchen  
**Depends on:** `01_PRD.md`, `02_APP_FLOW.md`, `03_ARCHITECTURE_AND_TECH_STACK.md`, `04_DATABASE_SCHEMA.md`, `05_SECURITY.md`  
**Feeds into:** `07_FEATURE_POS_SYNC_AND_AI_PURITY.md`, `08_FEATURE_POOLING_AND_ROUTING.md`, `09_FEATURE_LEDGER_WALLET_AND_DEMO_OPS.md`

---

## 1. Purpose & Scope

This document specifies the **digital twin core** of LoopKitchen:
- The central **Bin State Machine** (`transition()` and `reset_to_empty()`) that all other modules must use to mutate bin state
- Kitchen bin listing with dynamically signed QR URLs (`GET /api/v1/kitchens/{kitchen_id}/bins`)
- The state-aware QR scan entry point (`GET /api/v1/scan/{bin_id}?sig=`)
- Driver pickup confirmation (`POST /api/v1/scan/{bin_id}/pickup?sig=`), including idempotency and out-of-sequence tracking

It does **not** define POS sync or AI verification internals (file 07), pooling/routing (file 08), or wallet/ledger/reset internals (file 09).

---

## 2. Module Files & Responsibilities

| File | Responsibility |
|---|---|
| `app/modules/bins/state_machine.py` | Transition table (as data), `transition()`, `reset_to_empty()`. **Only file in the codebase allowed to mutate `bins.state`.** |
| `app/modules/bins/service.py` | Scan decision logic, driver pickup orchestration, emitting `SCAN_OPENED` / `BIN_STATE_CHANGED` / `PICKUP_CONFIRMED`. |
| `app/modules/bins/router.py` | Thin FastAPI routes for `/scan/{bin_id}` and `/scan/{bin_id}/pickup`, protected by `require_valid_qr_sig`. |
| `app/modules/bins/schemas.py` | Pydantic v2 response models (`BinOut`, `ScanResponse`, `PickupResponse`, `ScanAction`). |
| `app/modules/kitchens/router.py` | Thin FastAPI route for `GET /kitchens/{kitchen_id}/bins`. |
| `app/modules/kitchens/service.py` | Fetches kitchen + bins, attaches computed `qr_url` via `sign_bin_id()`. |
| `app/modules/kitchens/schemas.py` | `KitchenBinsResponse`, `KitchenSummary`. |

---

## 3. Bin State Machine (`bins/state_machine.py`)

### 3.1 Legal Transition Table (defined as data)

```python
ALLOWED_TRANSITIONS: dict[tuple[BinState, BinState], set[Actor]] = {
    (BinState.EMPTY_SANITIZED, BinState.FILLING):             {Actor.POS_WEBHOOK},
    (BinState.FILLING, BinState.FILLING):                     {Actor.POS_WEBHOOK},
    (BinState.FILLING, BinState.QC_PENDING):                  {Actor.KITCHEN_SCAN},
    (BinState.CONTAMINATED_LOCKED, BinState.QC_PENDING):      {Actor.KITCHEN_SCAN},
    (BinState.QC_PENDING, BinState.VERIFIED_PURE):            {Actor.AI_GATEKEEPER},
    (BinState.QC_PENDING, BinState.CONTAMINATED_LOCKED):      {Actor.AI_GATEKEEPER},
    (BinState.QC_PENDING, BinState.FILLING):                  {Actor.SYSTEM},  # revert when qc_prev_state == FILLING
    (BinState.QC_PENDING, BinState.CONTAMINATED_LOCKED):      {Actor.AI_GATEKEEPER, Actor.SYSTEM},  # revert when qc_prev_state == CONTAMINATED_LOCKED
    (BinState.VERIFIED_PURE, BinState.LOCKED_IN_POOL):        {Actor.BUYER_ORDER},
    (BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT):           {Actor.DRIVER_SCAN},
    (BinState.IN_TRANSIT, BinState.EMPTY_SANITIZED):          {Actor.SYSTEM},
}
```

> **Note on `QC_PENDING` revert:** When `actor == Actor.SYSTEM` reverts a bin from `QC_PENDING` (timeout sweeper or `503 AI_UNAVAILABLE`), `to_state` **must** equal `bin.qc_prev_state` (`FILLING` or `CONTAMINATED_LOCKED`). Entering `QC_PENDING` must **never** wipe previous verdict fields (`purity_score`, `contaminants`, `fix_hint`), so a reverted `CONTAMINATED_LOCKED` bin still displays why it was rejected.

### 3.2 `transition()` Contract

```python
async def transition(
    ctx: RequestContext,
    bin_row: Bin,
    to_state: BinState,
    actor: Actor,
    *,
    meta: dict[str, str] | None = None,
    updates: dict[str, Any] | None = None,
) -> Bin:
```

**Execution steps (must run inside an active `unit_of_work`, with `bin_row` already locked `FOR UPDATE`):**

1. **Validate transition:** Check `(bin_row.state, to_state)` in `ALLOWED_TRANSITIONS` and `actor` in allowed actors.
   - If invalid → raise `AppError(ErrorCode.ILLEGAL_STATE_TRANSITION, 409, details={"from": bin_row.state, "to": to_state})`.
2. **Enforce `QC_PENDING` revert guard:** If `bin_row.state == BinState.QC_PENDING` and `actor == Actor.SYSTEM`, verify `to_state == bin_row.qc_prev_state`.
3. **Prepare column updates:** Merge `updates` with:
   - `state = to_state`
   - `version = bin_row.version + 1`
   - `updated_at = now_utc`
   - If `to_state == BinState.QC_PENDING`: set `qc_started_at = now_utc`, `qc_prev_state = bin_row.state`.
   - If leaving `QC_PENDING`: set `qc_started_at = None`, `qc_prev_state = None`.
4. **Optimistic version-guarded `UPDATE`:**
   ```sql
   UPDATE bins
   SET state = :to_state, version = version + 1, updated_at = :now, ...
   WHERE id = :bin_id AND version = :expected_version
   ```
   - If `rowcount == 0` → raise `AppError(ErrorCode.STALE_STATE, 409, "Bin state was modified concurrently")`.
5. **Append hash-chained audit row:** Call `await ledger_service.append_audit(ctx.session, bin_id=bin_row.id, from_state=old_state, to_state=to_state, actor=actor, meta=sanitized_meta)`.
   - **Number rule:** All numeric values in `meta` (e.g. `weight_kg`, `purity_score`) must be formatted as strings (`"15.04"`), never floats.
   - **Security rule:** Never include `sig` or raw image bytes in `meta`.
6. **Collect domain event:** Queue `BIN_STATE_CHANGED` on `ctx.events` (flushed only after `COMMIT`):
   ```json
   {
     "bin_id": "uuid",
     "from": "FILLING",
     "to": "QC_PENDING",
     "weight_kg": 15.04
   }
   ```
7. Return the updated `bin_row`.

### 3.3 `reset_to_empty()` Helper

When transitioning `IN_TRANSIT → EMPTY_SANITIZED` on order completion, all dependent fields must be cleared in **one** `UPDATE` statement to satisfy PostgreSQL `CHECK` constraints (`ck_bins_empty_has_no_weight`, `ck_bins_order_iff_locked`, `ck_bins_locked_has_locked_weight`, `ck_bins_sellable_has_purity`).

```python
async def reset_to_empty(ctx: RequestContext, bin_row: Bin, order_id: UUID) -> Bin:
    return await transition(
        ctx,
        bin_row,
        BinState.EMPTY_SANITIZED,
        Actor.SYSTEM,
        meta={"order_id": str(order_id), "reason": "order_completed"},
        updates={
            "weight_kg": Decimal("0.00"),
            "purity_score": None,
            "contaminants": [],
            "grade": None,
            "fix_hint": None,
            "verdict_source": None,
            "last_image_hash": None,
            "last_verified_at": None,
            "order_id": None,
            "locked_weight_kg": None,
            "qc_started_at": None,
            "qc_prev_state": None,
        },
    )
```

---

## 4. Endpoint: `GET /api/v1/kitchens/{kitchen_id}/bins`

- **Auth:** Open demo (rate limit: `60 / min / IP`)
- **Operation ID:** `get_kitchen_bins`
- **Tag:** `Kitchens`

### Behavior
1. Look up kitchen by `kitchen_id`. If not found → `404 KITCHEN_NOT_FOUND`.
2. Fetch all bins for `kitchen_id`, ordered by `label ASC`.
3. For each bin, compute `qr_url = f"{settings.PUBLIC_FRONTEND_URL}/scan/{bin.id}?sig={sign_bin_id(bin.id, settings.QR_HMAC_SECRET)}"`.
4. Return kitchen summary + bins list.

### Response (`200 OK`)

```json
{
  "kitchen": {
    "id": "a1b2c3d4-...",
    "slug": "freshpressery-cafe",
    "name": "FreshPressery Cafe",
    "area": "Koramangala",
    "pos_provider": "Petpooja (simulated)"
  },
  "bins": [
    {
      "id": "7f3a1b2c-...",
      "label": "Bin #01",
      "category": "CITRUS_PEEL",
      "state": "FILLING",
      "weight_kg": 15.04,
      "purity_score": null,
      "contaminants": [],
      "grade": null,
      "fix_hint": null,
      "verdict_source": null,
      "order_id": null,
      "qr_url": "[https://loopkitchen.vercel.app/scan/7f3a1b2c-...?sig=AbCdEf](https://loopkitchen.vercel.app/scan/7f3a1b2c-...?sig=AbCdEf)...",
      "updated_at": "2026-01-01T12:00:00Z"
    }
  ]
}
```

---

## 5. Endpoint: `GET /api/v1/scan/{bin_id}?sig=...`

- **Auth:** `Depends(require_valid_qr_sig)` — **verified before any DB query**. Invalid/missing `sig` returns `403 INVALID_QR_SIGNATURE` (even if `bin_id` does not exist).
- **Rate limit:** `60 / min / IP`
- **Operation ID:** `scan_bin`
- **Tag:** `Bins & Scan`

### Behavior
1. `require_valid_qr_sig` validates HMAC in constant time and logs `HMAC-AUTH: verified for bin <first 8 chars>`.
2. Inside `unit_of_work`, read `bin` joined with `kitchen`. If not found → `404 BIN_NOT_FOUND`.
3. If `bin.state == LOCKED_IN_POOL` (or `IN_TRANSIT`), also fetch its active `order_stop` (`order_id == bin.order_id AND bin_id == bin.id`) to include `order_id` and `stop_no` (`sequence_no`).
4. Map `bin.state` to `(action, message, context)` using the decision table below.
5. Emit WebSocket event `SCAN_OPENED` (`{"bin_id": str(bin.id), "kitchen_id": str(bin.kitchen_id)}`) — **never include `sig`**.

### Scan Decision Table

| `bin.state` | `action` | `message` | Extra `context` fields |
|---|---|---|---|
| `EMPTY_SANITIZED` | `NONE` | `"Bin is empty. Waiting for today's POS sync."` | `{}` |
| `FILLING` | `UPLOAD_PHOTO` | `"Ready for purity check. Upload a photo of the bin."` | `{"predicted_kg": 15.04}` |
| `QC_PENDING` | `WAIT` | `"Verification in progress..."` | `{}` |
| `CONTAMINATED_LOCKED` | `UPLOAD_PHOTO` | `"Contamination detected. Fix and rescan."` | `{"purity_score": 82.0, "contaminants": ["plastic_wrapper"], "fix_hint": "Remove the plastic wrapper and rescan"}` |
| `VERIFIED_PURE` | `VIEW_STATUS` | `"Verified, 15.04 kg, listed in the buyer pool."` | `{"weight_kg": 15.04, "purity_score": 98.4, "grade": "COSMETIC_GRADE_A"}` |
| `LOCKED_IN_POOL` | `CONFIRM_PICKUP` | `"Assigned to buyer order. Confirm pickup when loaded."` | `{"order_id": "...", "stop_no": 2, "weight_kg": 15.04, "kitchen_name": "FreshPressery Cafe"}` |
| `IN_TRANSIT` | `NONE` | `"Already collected."` | `{"order_id": "..."}` |

### Response (`200 OK`)

```json
{
  "bin": {
    "id": "7f3a1b2c-...",
    "label": "Bin #01",
    "category": "CITRUS_PEEL",
    "kitchen_id": "a1b2c3d4-...",
    "kitchen_name": "FreshPressery Cafe",
    "weight_kg": 15.04
  },
  "state": "FILLING",
  "action": "UPLOAD_PHOTO",
  "message": "Ready for purity check. Upload a photo of the bin.",
  "context": {
    "predicted_kg": 15.04
  }
}
```

---

## 6. Endpoint: `POST /api/v1/scan/{bin_id}/pickup?sig=...`

- **Auth:** `Depends(require_valid_qr_sig)` (verified before DB access).
- **Rate limit:** `60 / min / IP`
- **Operation ID:** `confirm_bin_pickup`
- **Tag:** `Bins & Scan`

### Behavior (single `unit_of_work` transaction)

1. Acquire shared advisory lock `pg_advisory_xact_lock_shared(ADVISORY_KEY)` (per `unit_of_work` lock ordering).
2. Lock `bin` row `FOR UPDATE`. If not found → `404 BIN_NOT_FOUND`.
3. **Idempotency check:** If `bin.state == BinState.IN_TRANSIT`:
   - Fetch the associated order and remaining stop count (`COUNT(*) FROM order_stops WHERE order_id = :oid AND picked_up_at IS NULL`).
   - Return `200 OK` with `already_confirmed: true`, no state mutation, no double payout, no duplicate event.
4. **State guard:** If `bin.state != BinState.LOCKED_IN_POOL`:
   - Raise `409 ILLEGAL_STATE_TRANSITION` (`details: {"from": bin.state, "to": "IN_TRANSIT"}`).
5. Lock the `order` row (`orders.id == bin.order_id`) `FOR UPDATE`, and lock all `order_stops` for that order.
6. **Out-of-sequence check (advisory only):**
   - Find the lowest `sequence_no` among uncollected stops (`picked_up_at IS NULL`).
   - If this stop's `sequence_no` is greater than that minimum, set `stop.out_of_sequence = True` and log a `WARN` telemetry line. **Do not reject the pickup.**
7. Mark `stop.picked_up_at = now_utc`.
8. Call `transition(ctx, bin, BinState.IN_TRANSIT, Actor.DRIVER_SCAN, meta={"order_id": str(order.id), "stop_no": str(stop.sequence_no or 0)})`.
9. **Order state progression:**
   - If `order.status == OrderStatus.ROUTED` (first pickup): set `order.status = OrderStatus.IN_TRANSIT`.
   - Count remaining uncollected stops (`remaining_stops`).
   - Queue `PICKUP_CONFIRMED` event: `{"order_id": str(order.id), "bin_id": str(bin.id), "remaining": remaining_stops}`.
10. **Final pickup (Order Completion):** If `remaining_stops == 0`:
    - Lock all bins in this order (ordered by `bins.id ASC` to respect lock ordering).
    - Call `wallet_service.credit_order_payouts(ctx, order, order_stops)` (defined in file 09) — credits `PAYOUT` and `DISPOSAL_SAVING` using `stop.weight_kg` (which is the snapshot of `locked_weight_kg`) and `order.kitchen_payout_per_kg` / `order.disposal_fee_per_kg`.
    - Set `order.status = OrderStatus.COMPLETED`, `order.completed_at = now_utc`.
    - For every bin in the order, call `reset_to_empty(ctx, b, order.id)`.
    - Queue `ORDER_COMPLETED` (`{"order_id": str(order.id)}`) and `WALLET_UPDATED` (per credited kitchen).
11. Commit transaction → `ctx.events.flush(hub)`.

### Response (`200 OK`)

```json
{
  "bin_id": "7f3a1b2c-...",
  "order_id": "9c8d7e6f-...",
  "picked_up": true,
  "already_confirmed": false,
  "out_of_sequence": false,
  "remaining_stops": 3,
  "order_status": "IN_TRANSIT"
}
```

---

## 7. Realtime Events & Telemetry

### WebSocket Events (`/api/v1/ws/events`)
| Event | Emitted by | Payload keys |
|---|---|---|
| `SCAN_OPENED` | `GET /scan/{bin_id}` | `bin_id`, `kitchen_id` |
| `BIN_STATE_CHANGED` | `transition()` | `bin_id`, `from`, `to`, `weight_kg` |
| `PICKUP_CONFIRMED` | `POST /scan/{bin_id}/pickup` | `order_id`, `bin_id`, `remaining` |
| `ORDER_COMPLETED` | `POST /scan/{bin_id}/pickup` (final stop) | `order_id` |

### Telemetry Tags (`/api/v1/system/logs/stream`)
- `HMAC-AUTH`: `"QR signature verified for bin 7f3a1b2c"` (on every `/scan/*`)
- `POSTGRES-TX`: `"bin 7f3a1b2c LOCKED_IN_POOL → IN_TRANSIT (remaining=3)"`

---

## 8. Error Codes & Edge Cases

| Scenario | HTTP | Error Code |
|---|---|---|
| Missing or invalid `sig` on `/scan/*` | 403 | `INVALID_QR_SIGNATURE` |
| Unknown `kitchen_id` or `bin_id` (after valid sig) | 404 | `KITCHEN_NOT_FOUND` / `BIN_NOT_FOUND` |
| Transition not in `ALLOWED_TRANSITIONS` | 409 | `ILLEGAL_STATE_TRANSITION` |
| Concurrent modification caught by version guard | 409 | `STALE_STATE` |
| Second `POST /scan/{bin_id}/pickup` on `IN_TRANSIT` bin | 200 | *(idempotent: `already_confirmed: true`)* |

---

## 9. Acceptance Checklist

- [ ] No file outside `bins/state_machine.py` assigns `bin.state` directly
- [ ] Every legal transition in `02_APP_FLOW.md` §4.1 succeeds and increments `bins.version`
- [ ] Every illegal transition raises `409 ILLEGAL_STATE_TRANSITION` with `{from, to}`
- [ ] `transition()` writes a hash-chained `audit_log` row in the same transaction
- [ ] `reset_to_empty()` clears all fields in a single `UPDATE` without violating DB `CHECK` constraints
- [ ] `GET /scan/{bin_id}?sig=bad` returns `403 INVALID_QR_SIGNATURE` for both real and random UUIDs
- [ ] `GET /scan/{bin_id}` returns the exact `action` from the Section 5 decision table for all 7 states
- [ ] `POST /scan/{bin_id}/pickup` is idempotent on `IN_TRANSIT` and never double-pays
- [ ] Out-of-sequence driver pickup succeeds and sets `order_stops.out_of_sequence = true`
- [ ] Final pickup completes the order, triggers payouts, and resets all order bins to `EMPTY_SANITIZED` atomically
- [ ] `SCAN_OPENED`, `BIN_STATE_CHANGED`, and `PICKUP_CONFIRMED` never contain `sig`

---

## 10. Prompt Hint (for Antigravity / Cursor)

> "Read `04_DATABASE_SCHEMA.md`, `05_SECURITY.md`, and `06_FEATURE_QR_BIN_STATE_MACHINE.md`. Implement `app/modules/bins/state_machine.py` with `ALLOWED_TRANSITIONS`, `transition()` (with optimistic `version` guard and `audit_log` append), and `reset_to_empty()`. Then implement `GET /api/v1/kitchens/{id}/bins`, `GET /api/v1/scan/{bin_id}`, and `POST /api/v1/scan/{bin_id}/pickup` using `require_valid_qr_sig`. Add unit tests for every legal and illegal transition and integration tests for the scan decision table and idempotent pickup."