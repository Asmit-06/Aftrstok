# 08 · Feature Spec: Live Pool, Spatial Pooling & Route Optimization
**Project:** LoopKitchen  
**Depends on:** `01_PRD.md`, `02_APP_FLOW.md`, `03_ARCHITECTURE_AND_TECH_STACK.md`, `04_DATABASE_SCHEMA.md`, `05_SECURITY.md`, `06_FEATURE_QR_BIN_STATE_MACHINE.md`  
**Feeds into:** `09_FEATURE_LEDGER_WALLET_AND_DEMO_OPS.md`

---

## 1. Purpose & Scope

This document specifies **Mode 2 (Bulk Buyer)** from live supply discovery to milk-run routing:
- **Live Supply Pool (`GET /api/v1/pool/summary`):** Derived aggregate query over `VERIFIED_PURE` bins (never a stored counter).
- **Bulk Order & ACID Spatial Pooling (`POST /api/v1/orders`):** Concurrency-safe bin locking (`FOR UPDATE SKIP LOCKED`), Haversine distance ranking, whole-bin selection, price snapshotting, and engine telemetry.
- **Route Optimization (`routing/`):** Post-commit OSRM `/trip` routing with a 2 s hard timeout and automatic local nearest-neighbor fallback, plus illustrative CO2 estimates.
- **Order & Route Reads (`GET /api/v1/orders/{order_id}`, `GET /api/v1/orders/{order_id}/route`).**

It does **not** define bin verification (file 07) or driver pickup / wallet payout (files 06 & 09).

---

## 2. Module Files & Responsibilities

| File | Responsibility |
|---|---|
| `app/modules/pool/router.py` | Thin FastAPI route for `GET /pool/summary`. |
| `app/modules/pool/service.py` | Runs the live aggregate query on `bins WHERE state = 'VERIFIED_PURE'`, backfills zero-supply categories. |
| `app/modules/pool/schemas.py` | `PoolCategorySummary`, `PoolSummaryResponse`. |
| `app/modules/orders/pooling.py` | Pure spatial pooling algorithm: Haversine ranking, tiebreaking, whole-bin greedy selection, radius calculation. |
| `app/modules/orders/service.py` | Two-transaction order creation (`tx1` atomic lock + `POOLED`, external routing, `tx2` persist route + `ROUTED`), order & route reads. |
| `app/modules/orders/router.py` | Thin FastAPI routes for `POST /orders`, `GET /orders/{order_id}`, `GET /orders/{order_id}/route`. |
| `app/modules/orders/schemas.py` | `CreateOrderRequest` (`extra="forbid"`), `OrderDetailResponse`, `OrderRouteResponse`, `EngineTelemetry`. |
| `app/modules/routing/osrm_client.py` | Async `httpx` client for OSRM `/trip` with `asyncio.wait_for(..., timeout=2.0)` and coordinate formatting. |
| `app/modules/routing/service.py` | Orchestrates OSRM vs. `LOCAL_FALLBACK` (respecting `FORCE_OSRM_FALLBACK`) and computes CO2 estimates. |
| `app/core/geo.py` | Haversine distance, nearest-neighbor TSP fallback, and single-place axis-order conversion (`lat, lng` ↔ `lng,lat` ↔ GeoJSON `[lng, lat]`). |

---

## 3. Endpoint: `GET /api/v1/pool/summary`

- **Auth:** Open demo (rate limit: `60 / min / IP`)
- **Operation ID:** `get_pool_summary`
- **Tag:** `Pool`

### Behavior
1. Inside `unit_of_work`, run the reference query (`04_DATABASE_SCHEMA.md` §10):
   ```sql
   SELECT category,
          SUM(weight_kg)             AS available_kg,
          COUNT(*)                   AS bin_count,
          COUNT(DISTINCT kitchen_id) AS kitchen_count,
          MAX(updated_at)            AS updated_at
   FROM bins
   WHERE state = 'VERIFIED_PURE'
   GROUP BY category;
   ```
2. Ensure all three `BinCategory` values (`CITRUS_PEEL`, `COFFEE_GROUNDS`, `USED_OIL`) are always present in the response, filling missing categories with `available_kg: 0.0`, `bin_count: 0`, `kitchen_count: 0`, `updated_at: null`.

### Response (`200 OK`)

```json
{
  "categories": [
    {
      "category": "CITRUS_PEEL",
      "available_kg": 35.0,
      "bin_count": 3,
      "kitchen_count": 3,
      "updated_at": "2026-01-01T12:00:00Z"
    },
    {
      "category": "COFFEE_GROUNDS",
      "available_kg": 40.0,
      "bin_count": 5,
      "kitchen_count": 5,
      "updated_at": "2026-01-01T12:00:00Z"
    },
    {
      "category": "USED_OIL",
      "available_kg": 65.5,
      "bin_count": 2,
      "kitchen_count": 2,
      "updated_at": "2026-01-01T12:00:00Z"
    }
  ]
}
```

---

## 4. Endpoint: `POST /api/v1/orders`

- **Auth:** Open demo (rate limit: `20 / min / IP`, bucket: `write`)
- **Operation ID:** `create_order`
- **Tag:** `Orders`

### 4.1 Request Schema & Validation

```json
{
  "buyer_id": "b1c2d3e4-...",
  "category": "CITRUS_PEEL",
  "required_kg": 50.0
}
```

- `buyer_id`: valid UUID. Unknown → `404 BUYER_NOT_FOUND`.
- `category`: `BinCategory` enum.
- `required_kg`: `Decimal`, `gt=0, le=500`, `allow_inf_nan=False`.
- `model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)`.

### 4.2 Spatial Pooling Algorithm (`orders/pooling.py`)

Given candidate `(bin, kitchen)` rows and the buyer's `(lat, lng)`:
1. Compute Haversine distance `dist_km` from each kitchen to the buyer's factory via `core/geo.py`.
2. Sort candidates by `(dist_km ASC, bin.weight_kg DESC, bin.id ASC)` — **closest first, heavier weight as tiebreaker**.
3. Greedily select **whole bins** (never split a bin) until `sum(weight_kg) >= required_kg`.
4. If the total across all candidates is `< required_kg`, return an insufficient-supply result with `available_kg` and `shortfall_kg = (required_kg - available_kg).quantize(Decimal("0.01"))`.
5. Otherwise return the selected bins, `pooled_kg`, `bins_considered = len(candidates)`, `bins_locked = len(selected)`, and `radius_km = max(dist_km of selected)` (rounded to 2 dp).

### 4.3 Two-Transaction Execution Flow

**Transaction 1 (`tx1` — Atomic Lock & `POOLED`):**
1. Record `t0 = perf_counter()`.
2. Acquire shared advisory lock (`unit_of_work` default).
3. Fetch `buyer` by `buyer_id`. If not found → `404 BUYER_NOT_FOUND`.
4. Lock candidate bins in stable ID order (`04_DATABASE_SCHEMA.md` §9.2):
   ```sql
   SELECT b.* FROM bins b
   JOIN kitchens k ON k.id = b.kitchen_id
   WHERE b.state = 'VERIFIED_PURE' AND b.category = :category
   ORDER BY b.id
   FOR UPDATE OF b SKIP LOCKED;
   ```
5. Run `pooling.select_bins(candidates, buyer.lat, buyer.lng, required_kg)`.
6. **If insufficient supply:** Roll back `tx1` (zero rows persisted, zero bins locked) and raise:
   ```python
   AppError(
       ErrorCode.INSUFFICIENT_SUPPLY, 409,
       message=f"Only {available_kg} kg available",
       details={"available_kg": float(available_kg), "shortfall_kg": float(shortfall_kg)},
   )
   ```
7. **Snapshot pricing** from `RULES.prices[category]` (`config.py`):
   - `buyer_price_per_kg`, `kitchen_payout_per_kg`, `disposal_fee_per_kg`
   - `buyer_total_inr = (pooled_kg * buyer_price_per_kg).quantize(Decimal("0.01"))`
   - `kitchen_payout_total_inr = (pooled_kg * kitchen_payout_per_kg).quantize(Decimal("0.01"))`
8. Compute `lock_ms = round((perf_counter() - t0) * 1000)` and build `telemetry = {"bins_considered": ..., "bins_locked": ..., "radius_km": ..., "lock_ms": lock_ms}`.
9. Insert `orders` row with `status = OrderStatus.POOLED`.
10. For each selected bin (already locked in `id` order):
    - Call `transition(ctx, bin, BinState.LOCKED_IN_POOL, Actor.BUYER_ORDER, meta={"order_id": str(order.id), "locked_weight_kg": str(bin.weight_kg)}, updates={"order_id": order.id, "locked_weight_kg": bin.weight_kg})`.
    - Insert `order_stops` row with `order_id`, `bin_id`, `kitchen_id`, `weight_kg = bin.weight_kg`, `sequence_no = None`, `out_of_sequence = False`.
11. Queue `ORDER_CREATED` (`{"order_id": str(order.id), "kg": float(pooled_kg), "bin_count": len(selected)}`) and `POOL_UPDATED` (recomputed remaining pool for `category`).
12. Commit `tx1` → `ctx.events.flush(hub)`.

**External Step (NO DB transaction open):**
13. Call `routing_service.compute_route(selected_stops_with_coords, buyer_coords, pooled_kg)` (§5).
    - Because `tx1` already committed, an OSRM timeout or error can **never** undo the bin lock.

**Transaction 2 (`tx2` — Persist Route & `ROUTED`):**
14. Inside a new `unit_of_work`:
    - Insert `order_routes` row (`source`, `distance_km`, `duration_min`, `geometry`, `diversion_co2_kg`, `transport_co2_kg`, `co2_saved_kg_estimated`).
    - Update `order_stops.sequence_no` (`1..N`) according to the route's stop sequence.
    - Update `orders.status = OrderStatus.ROUTED`, `orders.routed_at = now_utc`.
    - Queue `ORDER_ROUTED` (`{"order_id": str(order.id), "distance_km": float(route.distance_km), "source": route.source}`).
15. Commit `tx2` → `ctx.events.flush(hub)`.
16. Return `201 Created`.

### 4.4 Response (`201 Created`)

```json
{
  "order": {
    "id": "9c8d7e6f-...",
    "buyer_id": "b1c2d3e4-...",
    "category": "CITRUS_PEEL",
    "required_kg": 50.0,
    "pooled_kg": 50.04,
    "bin_count": 4,
    "status": "ROUTED",
    "created_at": "2026-01-01T12:01:20Z",
    "routed_at": "2026-01-01T12:01:21Z"
  },
  "totals": {
    "buyer_price_per_kg": 20.0,
    "kitchen_payout_per_kg": 15.0,
    "buyer_total_inr": 1000.8,
    "kitchen_payout_total_inr": 750.6,
    "platform_margin_inr": 250.2
  },
  "breakdown": [
    {
      "stop_no": 1,
      "bin_id": "7f3a1b2c-...",
      "kitchen_id": "a1b2c3d4-...",
      "kitchen_name": "FreshPressery Cafe",
      "weight_kg": 15.04,
      "payout_inr": 225.6
    }
  ],
  "route": {
    "source": "OSRM",
    "distance_km": 24.3,
    "duration_min": 48.5,
    "co2_saved_kg_estimated": 54.12,
    "geometry": { "type": "LineString", "coordinates": [[77.6245, 12.9352], [77.5197, 13.0285]] }
  },
  "engine_telemetry": {
    "bins_considered": 4,
    "bins_locked": 4,
    "radius_km": 15.42,
    "lock_ms": 14
  }
}
```

---

## 5. Route Optimization & Fallback (`routing/`)

### 5.1 Axis-Order Rule (`core/geo.py`)
- **DB & LoopKitchen API:** `(lat, lng)`
- **OSRM URL:** `f"{lng:.6f},{lat:.6f}"` (formatted from DB floats, never from raw user strings — `05_SECURITY.md` §12)
- **GeoJSON `LineString`:** `[lng, lat]`

### 5.2 OSRM `/trip` Call (`routing/osrm_client.py`)
- Skipped immediately if `settings.FORCE_OSRM_FALLBACK` is `true`.
- Waypoints: all pooled kitchen coordinates followed by the buyer's factory as the final destination (`source=first&destination=last&roundtrip=false&geometries=geojson&overview=full`).
- Hard timeout: `asyncio.wait_for(..., timeout=settings.OSRM_TIMEOUT_SECONDS)` (`2.0 s`).
- **Never retry OSRM.** Any timeout, HTTP error, or malformed response falls back immediately to `LOCAL_FALLBACK`.

### 5.3 Local Nearest-Neighbor Fallback (`core/geo.py`)
- Start at the kitchen furthest from the buyer's factory (so the milk run finishes heading toward the factory), greedily visit the nearest unvisited kitchen by Haversine distance, and end at the buyer's factory.
- Build straight-line GeoJSON `LineString` (`[[lng, lat], ...]`).
- Estimate `distance_km` as `sum(Haversine segments) * 1.25` (road-winding factor) and `duration_min` at an illustrative `25 km/h` urban average.
- Mark `source = RouteSource.LOCAL_FALLBACK`.

### 5.4 Illustrative CO2 Calculation
- `diversion_co2_kg = (pooled_kg * RULES.diversion_factor_kgco2_per_kg).quantize(Decimal("0.01"))`
- `transport_co2_kg = (distance_km * RULES.transport_factor_kgco2_per_km).quantize(Decimal("0.01"))`
- `co2_saved_kg_estimated = (diversion_co2_kg - transport_co2_kg).quantize(Decimal("0.01"))`
- Always exposed with the `_estimated` suffix (`01_PRD.md` §6.5).

---

## 6. Read Endpoints

### 6.1 `GET /api/v1/orders/{order_id}`
- **Auth:** Open demo (`60 / min / IP`), **Operation ID:** `get_order`, **Tag:** `Orders`
- Returns the order header, pricing totals, `engine_telemetry`, `breakdown[]` (including `picked_up_at` and `out_of_sequence` per stop), and route summary.
- Unknown `order_id` → `404 ORDER_NOT_FOUND`.

### 6.2 `GET /api/v1/orders/{order_id}/route`
- **Auth:** Open demo (`60 / min / IP`), **Operation ID:** `get_order_route`, **Tag:** `Orders`
- Returns `stops[]` (ordered by `sequence_no ASC`: `sequence_no`, `kitchen_id`, `kitchen_name`, `bin_id`, `weight_kg`, `lat`, `lng`, `picked_up_at`), `geometry` (GeoJSON `LineString`), `distance_km`, `duration_min`, `co2_saved_kg_estimated`, and `source` (`OSRM` or `LOCAL_FALLBACK`).
- Unknown `order_id` → `404 ORDER_NOT_FOUND`.

---

## 7. Realtime Events & Telemetry

### WebSocket Events (`/api/v1/ws/events`)
| Event | Emitted when | Payload keys |
|---|---|---|
| `ORDER_CREATED` | `tx1` commits | `order_id`, `kg`, `bin_count` |
| `POOL_UPDATED` | `tx1` commits | `category`, `available_kg` |
| `BIN_STATE_CHANGED` | Each locked bin in `tx1` | `bin_id`, `from`, `to`, `weight_kg` |
| `ORDER_ROUTED` | `tx2` commits | `order_id`, `distance_km`, `source` |

### Telemetry Tags (`/api/v1/system/logs/stream`)
- `POSTGRES-TX`: `"locked 4 bins (50.04 kg) FOR UPDATE SKIP LOCKED (14 ms)"`
- `POOLING`: `"order 9c8d7e6f pooled 4/4 bins within 15.42 km"`
- `OSRM`: `"routed 4 stops, 24.3 km, 48.5 min (410 ms)"`
- `ROUTE-FALLBACK`: `"OSRM timeout; used LOCAL_FALLBACK (26.1 km, 3 ms)"`

---

## 8. Error Codes & Edge Cases

| Scenario | HTTP | Error Code |
|---|---|---|
| Unknown `buyer_id` or `order_id` | 404 | `BUYER_NOT_FOUND` / `ORDER_NOT_FOUND` |
| `required_kg <= 0`, `> 500`, `NaN`, or extra JSON fields | 422 | `VALIDATION_ERROR` |
| Total `VERIFIED_PURE` supply `< required_kg` | 409 | `INSUFFICIENT_SUPPLY` (`details: {available_kg, shortfall_kg}`) |
| Two buyers race for the same bins simultaneously | 201 + 409 | Winner commits; loser's `SKIP LOCKED` sees remaining pool and gets `409 INSUFFICIENT_SUPPLY` |

---

## 9. Acceptance Checklist

- [ ] `GET /pool/summary` returns `35.0 / 40.0 / 65.5 kg` on fresh seed and always lists all 3 categories
- [ ] `POST /orders` for `50 kg` citrus on fresh seed returns `409 INSUFFICIENT_SUPPLY` (`available_kg: 35.0`, `shortfall_kg: 15.0`) and persists nothing
- [ ] After Bin #01 (`15.04 kg`) is verified, `POST /orders` for `50 kg` citrus returns `201`, locks 4 bins (`50.04 kg`), charges `₹1000.80`, and sets kitchen payouts to `₹750.60`
- [ ] OSRM is called **outside** any DB transaction; `FORCE_OSRM_FALLBACK=true` returns `source: LOCAL_FALLBACK` with valid GeoJSON `[lng, lat]`
- [ ] `scripts/concurrency_test.py` (2 simultaneous `POST /orders` for the same bins) produces exactly one `201` and one `409`
- [ ] `GET /orders/{id}/route` returns stops ordered by `sequence_no ASC` with `co2_saved_kg_estimated`
- [ ] `ORDER_CREATED`, `POOL_UPDATED`, and `ORDER_ROUTED` fire only after their respective commits

---

## 10. Prompt Hint (for Antigravity / Cursor)

> "Read `04_DATABASE_SCHEMA.md`, `06_FEATURE_QR_BIN_STATE_MACHINE.md`, and `08_FEATURE_POOLING_AND_ROUTING.md`. Implement `app/core/geo.py` (Haversine, nearest-neighbor TSP, axis-order helpers), `app/modules/pool/` (`GET /api/v1/pool/summary`), `app/modules/routing/` (OSRM `/trip` with 2 s timeout and `LOCAL_FALLBACK`), and `app/modules/orders/` (`POST /api/v1/orders` with `FOR UPDATE SKIP LOCKED`, price snapshotting, and post-commit routing; plus `GET /orders/{id}` and `GET /orders/{id}/route`). Add `scripts/concurrency_test.py` and tests for `FORCE_OSRM_FALLBACK` and `409 INSUFFICIENT_SUPPLY`."