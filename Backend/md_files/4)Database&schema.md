# 04 · Database Schema
**Project:** LoopKitchen
**Depends on:** `01_PRD.md`, `02_APP_FLOW.md`, `03_ARCHITECTURE_AND_TECH_STACK.md`
**Feeds into:** 05 (security), 06-09 (feature specs), and the seed and reset scripts

---

## 1. Purpose & Scope

This document defines:
- Every table, column, type, constraint and index
- The enums (the single source of truth for the string values Flutter sees)
- The invariants the database itself enforces (CHECK constraints)
- The hash-chain specification for the audit log
- The locking and concurrency rules at the data level
- The **seed dataset** (12 kitchens, 3 buyers, 16 bins) and the **reset procedure**, from the database's point of view

It does NOT define endpoint behaviour (06-09) or security rules (05).

**Design principles carried over from earlier files**
- The pool is a **query**, never a table (file 02 §3).
- The QR signature is **computed, never stored** (file 03 §4.7).
- Wallet balances are **derived** by summing transactions, so no counter can drift. This is the same principle as the pool.
- Only `transition()` changes `bins.state`. The DB backs this up with CHECK constraints on the invariants.

---

## 2. Conventions

| Topic | Rule |
|---|---|
| Database | PostgreSQL 15+. **No extensions required** (no PostGIS, no pgcrypto), so it runs on any free tier. |
| Primary keys | `UUID`, generated **in the app**. Seeded rows use deterministic UUIDs (§11.1). Orders, stops and wallet rows use `uuid4`. The audit log uses a `BIGINT` identity, because order matters there. |
| Timestamps | `TIMESTAMPTZ`, always UTC. `created_at` defaults to `now()`, except in `audit_log` where the app sets it (it is part of the hash). |
| Quantities | kg as `NUMERIC(10,2)`. Oil is also stored in kg (PRD §4.1). Python side: `Decimal`, quantized to 2 dp with `ROUND_HALF_UP`. Never `float`. |
| Money | INR as `NUMERIC(12,2)`. Per-kg rates are `NUMERIC(8,2)`. |
| Scores | `NUMERIC(5,2)` (0.00 to 100.00). |
| Coordinates | `DOUBLE PRECISION lat, lng` with range CHECKs. **Axis-order warning:** the DB and our API use `lat, lng`. OSRM URLs use `lng,lat`. GeoJSON uses `[lng, lat]`. Convert in exactly one place (`core/geo.py`). |
| Enums | Stored as **`VARCHAR` + `CHECK (col IN (...))`**, not native Postgres enums. Native enums make Alembic changes painful (`ALTER TYPE` cannot run inside a transaction on older versions). In SQLAlchemy, use `Enum(PyEnum, native_enum=False, create_constraint=True)`. |
| JSON | `JSONB` only for variable-shape data (contaminants, geometry, response snapshots, audit metadata). |
| Naming | tables `snake_case` plural. Constraints are named: `ck_<table>_<rule>`, `uq_<table>_<cols>`, `fk_<table>_<ref>`, `ix_<table>_<cols>`. Set a SQLAlchemy `naming_convention` so Alembic generates the same names. |
| Deletes | No soft deletes. Foreign keys are `ON DELETE RESTRICT` unless stated. |

---

## 3. Entity Relationship Diagram

```mermaid
erDiagram
    KITCHENS ||--o{ BINS : "owns (1 per category)"
    KITCHENS ||--o{ WALLET_TRANSACTIONS : earns
    BUYERS   ||--o{ ORDERS : places
    ORDERS   ||--|{ ORDER_STOPS : "collects via"
    ORDERS   ||--o| ORDER_ROUTES : "has one"
    BINS     ||--o{ ORDER_STOPS : "appears in"
    BINS     ||--o{ AUDIT_LOG : "hash chain per bin"
    ORDERS   |o--o{ BINS : "currently locks"
    ORDERS   |o--o{ WALLET_TRANSACTIONS : "pays out"

    KITCHENS {
        uuid id PK
        text slug UK
        text name
        float lat
        float lng
    }
    BINS {
        uuid id PK
        uuid kitchen_id FK
        text category
        text state
        numeric weight_kg
        numeric purity_score
        uuid order_id FK "nullable"
        int version
    }
    ORDERS {
        uuid id PK
        uuid buyer_id FK
        text category
        numeric pooled_kg
        text status
    }
    ORDER_STOPS {
        uuid id PK
        uuid order_id FK
        uuid bin_id FK
        int sequence_no "nullable"
    }
    AUDIT_LOG {
        bigint id PK
        uuid bin_id FK
        int seq
        text prev_hash
        text hash
    }
```

**Why `order_stops` exists:** `bins.order_id` is cleared when an order completes and the bin resets to
`EMPTY_SANITIZED`. Without `order_stops`, the system would lose "which bins were in this order" and
could not render history or the ESG report. `order_stops` is the permanent record, and `bins.order_id`
is only the *current* lock.

---

## 4. Enums (canonical values)

These strings appear in the API and in Flutter. **Do not rename them.**

| Enum | Values |
|---|---|
| `BinCategory` | `CITRUS_PEEL`, `COFFEE_GROUNDS`, `USED_OIL` |
| `BinState` | `EMPTY_SANITIZED`, `FILLING`, `QC_PENDING`, `VERIFIED_PURE`, `CONTAMINATED_LOCKED`, `LOCKED_IN_POOL`, `IN_TRANSIT` |
| `OrderStatus` | `POOLED`, `ROUTED`, `IN_TRANSIT`, `COMPLETED` |
| `Actor` | `POS_WEBHOOK`, `KITCHEN_SCAN`, `AI_GATEKEEPER`, `BUYER_ORDER`, `DRIVER_SCAN`, `SYSTEM` |
| `WalletTxnType` | `PAYOUT`, `DISPOSAL_SAVING` |
| `RouteSource` | `OSRM`, `LOCAL_FALLBACK` |
| `VerdictSource` | `LIVE`, `FALLBACK_CACHE` |
| `BuyerIndustry` | `COSMETICS`, `BIODIESEL`, `MUSHROOM_FARM` |

Notes:
- `QC_PENDING` is a transient state (file 02 §4.1).
- `VerdictSource.FALLBACK_CACHE` covers both the repo manifest and the DB cache of earlier live results.
- Buyer industry is **informational**. The system does not block a cosmetics buyer from ordering oil (a non-goal).

---

## 5. Tables

### 5.1 `kitchens`

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | UUID | no | | PK. Deterministic for seeds. |
| `slug` | VARCHAR(60) | no | | **Unique.** Used for deterministic UUIDs and README references. |
| `name` | VARCHAR(120) | no | | |
| `area` | VARCHAR(80) | no | | Neighbourhood label for the UI. |
| `lat` | DOUBLE PRECISION | no | | CHECK −90..90 |
| `lng` | DOUBLE PRECISION | no | | CHECK −180..180 |
| `pos_provider` | VARCHAR(60) | no | `'Petpooja (simulated)'` | Display only. Honest labelling. |
| `created_at` | TIMESTAMPTZ | no | `now()` | |

There are **no wallet columns**. The wallet is derived (§5.8).

### 5.2 `buyers`

| Column | Type | Null | Notes |
|---|---|---|---|
| `id` | UUID | no | PK. Deterministic for seeds. |
| `slug` | VARCHAR(60) | no | Unique |
| `company_name` | VARCHAR(120) | no | |
| `industry` | VARCHAR(30) | no | CHECK in `BuyerIndustry` |
| `area` | VARCHAR(80) | no | |
| `lat`, `lng` | DOUBLE PRECISION | no | The factory location. It is the route destination. |
| `created_at` | TIMESTAMPTZ | no | |

### 5.3 `bins` (the digital twin)

One physical bin is one row. **Unique `(kitchen_id, category)`**: each kitchen has at most one bin per
category (a deliberate simplification, so POS sync can target "the citrus bin" without ambiguity).

| Column | Type | Null | Default | Notes |
|---|---|---|---|---|
| `id` | UUID | no | | PK. Appears in the QR URL. Deterministic for seeds. |
| `kitchen_id` | UUID | no | | FK → `kitchens.id` |
| `category` | VARCHAR(20) | no | | CHECK in `BinCategory` |
| `label` | VARCHAR(40) | no | | UI label, e.g. `Bin #04` |
| `state` | VARCHAR(24) | no | `'EMPTY_SANITIZED'` | CHECK in `BinState`. **Mutated only by `transition()`.** |
| `weight_kg` | NUMERIC(10,2) | no | `0` | Predicted (POS) while filling, then treated as verified once approved. CHECK ≥ 0. |
| `purity_score` | NUMERIC(5,2) | yes | | Last AI verdict |
| `contaminants` | JSONB | no | `'[]'` | Array of strings, e.g. `["plastic_wrapper"]` |
| `grade` | VARCHAR(40) | yes | | e.g. `COSMETIC_GRADE_A` (values defined in file 07) |
| `fix_hint` | TEXT | yes | | Human-readable remedy from the last rejection |
| `verdict_source` | VARCHAR(20) | yes | | CHECK in `VerdictSource` |
| `last_image_hash` | CHAR(64) | yes | | SHA-256 hex of the last verified image. Drives verify idempotency. |
| `last_verified_at` | TIMESTAMPTZ | yes | | |
| `qc_started_at` | TIMESTAMPTZ | yes | | Set on entering `QC_PENDING`. The sweeper reads it. |
| `qc_prev_state` | VARCHAR(24) | yes | | State to revert to on timeout or AI unavailability |
| `order_id` | UUID | yes | | FK → `orders.id`. Non-null **iff** state is `LOCKED_IN_POOL` or `IN_TRANSIT`. |
| `locked_weight_kg` | NUMERIC(10,2) | yes | | Snapshot at lock time. **Payout uses this value.** |
| `version` | INTEGER | no | `1` | Incremented by every transition (§9.3) |
| `created_at` | TIMESTAMPTZ | no | `now()` | |
| `updated_at` | TIMESTAMPTZ | no | `now()` | The app sets it on every update. |

There is **no `qr_signature` column** (computed, §1). The QR URL is `{PUBLIC_FRONTEND_URL}/scan/{id}?sig={HMAC(id)}`.

### 5.4 `orders`

| Column | Type | Null | Notes |
|---|---|---|---|
| `id` | UUID | no | PK, `uuid4` |
| `buyer_id` | UUID | no | FK → `buyers.id` |
| `category` | VARCHAR(20) | no | CHECK in `BinCategory` |
| `required_kg` | NUMERIC(10,2) | no | CHECK > 0 |
| `pooled_kg` | NUMERIC(10,2) | no | Actual weight locked. CHECK ≥ `required_kg`. |
| `bin_count` | INTEGER | no | CHECK ≥ 1 |
| `status` | VARCHAR(20) | no | CHECK in `OrderStatus` |
| `buyer_price_per_kg` | NUMERIC(8,2) | no | **Snapshot** of config at creation |
| `kitchen_payout_per_kg` | NUMERIC(8,2) | no | Snapshot |
| `disposal_fee_per_kg` | NUMERIC(8,2) | no | Snapshot |
| `buyer_total_inr` | NUMERIC(12,2) | no | `pooled_kg × buyer_price_per_kg` |
| `kitchen_payout_total_inr` | NUMERIC(12,2) | no | `pooled_kg × kitchen_payout_per_kg`. Margin is derived as the difference. |
| `telemetry` | JSONB | no | `{bins_considered, bins_locked, radius_km, lock_ms}`, returned as `engine_telemetry` |
| `created_at` | TIMESTAMPTZ | no | |
| `routed_at` | TIMESTAMPTZ | yes | |
| `completed_at` | TIMESTAMPTZ | yes | |

Prices are **snapshotted** so editing `config.py` later never rewrites history or changes a payout
that was promised.

### 5.5 `order_stops`

One row per bin in an order. Created in the pooling transaction.

| Column | Type | Null | Notes |
|---|---|---|---|
| `id` | UUID | no | PK |
| `order_id` | UUID | no | FK → `orders.id` `ON DELETE CASCADE` |
| `bin_id` | UUID | no | FK → `bins.id` |
| `kitchen_id` | UUID | no | FK → `kitchens.id` (denormalised for fast route and wallet reads) |
| `weight_kg` | NUMERIC(10,2) | no | Copy of `bins.locked_weight_kg` |
| `sequence_no` | INTEGER | yes | **NULL until the route is computed**, then 1..N. Set once, never swapped. |
| `picked_up_at` | TIMESTAMPTZ | yes | NULL means not collected yet |
| `out_of_sequence` | BOOLEAN | no | default `false`. Set if the driver skipped the advised order (file 02 §8). |

Unique `(order_id, bin_id)` and unique `(order_id, sequence_no)` (NULLs are allowed repeatedly).
"Remaining stops" is `COUNT(*) WHERE picked_up_at IS NULL`.

### 5.6 `order_routes`

| Column | Type | Null | Notes |
|---|---|---|---|
| `order_id` | UUID | no | PK and FK → `orders.id` `ON DELETE CASCADE` (1:1) |
| `source` | VARCHAR(20) | no | CHECK in `RouteSource` |
| `distance_km` | NUMERIC(8,2) | no | |
| `duration_min` | NUMERIC(8,1) | no | |
| `geometry` | JSONB | no | GeoJSON `LineString`, coordinates `[lng, lat]` |
| `diversion_co2_kg` | NUMERIC(10,2) | no | kg diverted × `DIVERSION_FACTOR` |
| `transport_co2_kg` | NUMERIC(10,2) | no | km × `TRANSPORT_FACTOR` |
| `co2_saved_kg_estimated` | NUMERIC(10,2) | no | difference. Always exposed with the word "estimated". |
| `created_at` | TIMESTAMPTZ | no | |

### 5.7 `audit_log` (hash-chained, one chain per bin)

| Column | Type | Null | Notes |
|---|---|---|---|
| `id` | BIGINT identity | no | PK, global insertion order |
| `bin_id` | UUID | no | FK → `bins.id` |
| `seq` | INTEGER | no | 1, 2, 3... **per bin**, assigned under the bin row lock |
| `from_state` | VARCHAR(24) | yes | **NULL only for the genesis entry** (seq = 1) |
| `to_state` | VARCHAR(24) | no | |
| `actor` | VARCHAR(20) | no | CHECK in `Actor` |
| `meta` | JSONB | no | `'{}'` default. See the number rule in §8. |
| `prev_hash` | CHAR(64) | no | Genesis uses 64 zeros |
| `hash` | CHAR(64) | no | SHA-256 hex |
| `created_at` | TIMESTAMPTZ | no | **Set by the app** (part of the hash) |

Unique `(bin_id, seq)`. Rows are **append-only**: the app never issues `UPDATE` or `DELETE` on this
table, except the reset (§12).

### 5.8 `wallet_transactions`

The wallet **has no stored balance**. It is derived (§10).

| Column | Type | Null | Notes |
|---|---|---|---|
| `id` | UUID | no | PK |
| `kitchen_id` | UUID | no | FK → `kitchens.id` |
| `order_id` | UUID | yes | FK → `orders.id`. NULL only for seeded history rows. |
| `bin_id` | UUID | yes | FK → `bins.id`. NULL only for seeded history rows. |
| `type` | VARCHAR(20) | no | CHECK in `WalletTxnType` |
| `amount_inr` | NUMERIC(12,2) | no | CHECK ≥ 0 |
| `kg` | NUMERIC(10,2) | no | Weight this transaction relates to |
| `note` | VARCHAR(120) | yes | e.g. `seed history` |
| `created_at` | TIMESTAMPTZ | no | |

**Unique `(order_id, bin_id, type)`** is the database-level guarantee against double payout. Even
if application logic has a bug, a second payout for the same bin and order violates the constraint
and the transaction rolls back.

Semantics: `PAYOUT` is real wallet money (counts toward the balance). `DISPOSAL_SAVING` is a savings metric
(it does **not** count toward the balance).

### 5.9 `idempotency_keys`

| Column | Type | Null | Notes |
|---|---|---|---|
| `key` | VARCHAR(128) | no | Client-supplied UUID string |
| `endpoint` | VARCHAR(64) | no | e.g. `POST /pos/sync` |
| `request_hash` | CHAR(64) | no | SHA-256 of the canonical request body |
| `status_code` | SMALLINT | no | |
| `response_json` | JSONB | no | Stored response, replayed verbatim with `replayed: true` |
| `created_at` | TIMESTAMPTZ | no | |

PK `(key, endpoint)`. Inserted **in the same transaction** as the business change.

### 5.10 `ai_verdict_cache` (live results only)

Cache key is the image hash alone. The verdict carries `detected_category`, and the category check
against the bin happens **after** the lookup (so one cached image serves any bin).

| Column | Type | Null | Notes |
|---|---|---|---|
| `image_hash` | CHAR(64) | no | PK |
| `detected_category` | VARCHAR(20) | no | A `BinCategory` value, or `UNKNOWN` |
| `purity_score` | NUMERIC(5,2) | no | |
| `contaminants` | JSONB | no | |
| `grade` | VARCHAR(40) | yes | |
| `fix_hint` | TEXT | yes | |
| `model` | VARCHAR(60) | no | Model id used |
| `latency_ms` | INTEGER | no | |
| `created_at` | TIMESTAMPTZ | no | |

The repo manifest of seeded demo verdicts (`assets/samples/manifest.json`) is **not** in this table
(file 03 §4.10). It is loaded in memory at startup, so reset cannot delete it.

---

## 6. Constraints & Indexes

### 6.1 Invariant CHECK constraints (the DB refuses impossible states)

```sql
-- bins
ALTER TABLE bins ADD CONSTRAINT ck_bins_weight_nonneg
  CHECK (weight_kg >= 0);

ALTER TABLE bins ADD CONSTRAINT ck_bins_empty_has_no_weight
  CHECK (state <> 'EMPTY_SANITIZED' OR weight_kg = 0);

ALTER TABLE bins ADD CONSTRAINT ck_bins_order_iff_locked
  CHECK ((state IN ('LOCKED_IN_POOL','IN_TRANSIT')) = (order_id IS NOT NULL));

ALTER TABLE bins ADD CONSTRAINT ck_bins_locked_has_locked_weight
  CHECK (state NOT IN ('LOCKED_IN_POOL','IN_TRANSIT') OR locked_weight_kg IS NOT NULL);

ALTER TABLE bins ADD CONSTRAINT ck_bins_sellable_has_purity
  CHECK (state NOT IN ('VERIFIED_PURE','LOCKED_IN_POOL','IN_TRANSIT') OR purity_score IS NOT NULL);

ALTER TABLE bins ADD CONSTRAINT ck_bins_qc_has_timer
  CHECK (state <> 'QC_PENDING' OR (qc_started_at IS NOT NULL AND qc_prev_state IS NOT NULL));

ALTER TABLE bins ADD CONSTRAINT uq_bins_kitchen_category UNIQUE (kitchen_id, category);

-- orders
ALTER TABLE orders ADD CONSTRAINT ck_orders_required_positive CHECK (required_kg > 0);
ALTER TABLE orders ADD CONSTRAINT ck_orders_pooled_covers_required CHECK (pooled_kg >= required_kg);
ALTER TABLE orders ADD CONSTRAINT ck_orders_bins_positive CHECK (bin_count >= 1);

-- wallet
ALTER TABLE wallet_transactions ADD CONSTRAINT ck_wallet_amount_nonneg CHECK (amount_inr >= 0);
ALTER TABLE wallet_transactions ADD CONSTRAINT uq_wallet_order_bin_type UNIQUE (order_id, bin_id, type);

-- geo
ALTER TABLE kitchens ADD CONSTRAINT ck_kitchens_lat CHECK (lat BETWEEN -90 AND 90);
ALTER TABLE kitchens ADD CONSTRAINT ck_kitchens_lng CHECK (lng BETWEEN -180 AND 180);
-- same pair of checks on buyers
```

**Consequence for `transition()`:** when a bin goes `IN_TRANSIT → EMPTY_SANITIZED`, ONE `UPDATE`
statement must set `weight_kg=0, purity_score=NULL, contaminants='[]', grade=NULL, fix_hint=NULL,
verdict_source=NULL, last_image_hash=NULL, last_verified_at=NULL, order_id=NULL,
locked_weight_kg=NULL, qc_started_at=NULL, qc_prev_state=NULL`. Split across several statements, it
would trip a constraint. Use a single `reset_to_empty()` helper inside `state_machine.py`.

The purity threshold (95) is intentionally **not** a DB constraint. It is a business rule in
`config.py` (PRD §4, constants rule).

### 6.2 Indexes

| Table | Index | Purpose |
|---|---|---|
| `bins` | `ix_bins_state_category (state, category)` | Pool summary and general state filters |
| `bins` | `ix_bins_pool (category, kitchen_id) WHERE state = 'VERIFIED_PURE'` (partial) | The hottest query |
| `bins` | `ix_bins_qc_sweep (qc_started_at) WHERE state = 'QC_PENDING'` (partial) | Sweeper, near-empty index |
| `bins` | `ix_bins_order (order_id) WHERE order_id IS NOT NULL` (partial) | Pickup: "bins in this order" |
| `orders` | `ix_orders_buyer_created (buyer_id, created_at DESC)` | Buyer history |
| `orders` | `ix_orders_status (status)` | |
| `order_stops` | `uq_order_stops_order_bin`, `uq_order_stops_order_seq`, `ix_order_stops_bin (bin_id)` | Integrity and lookup |
| `audit_log` | `uq_audit_bin_seq (bin_id, seq)` | Chain lookup and integrity |
| `wallet_transactions` | `ix_wallet_kitchen_created (kitchen_id, created_at DESC)` | Wallet history |

Honest note: with about 16 bins the planner will ignore most indexes. They exist for correctness
(unique constraints) and to show scale-awareness, and the README should not claim a performance benefit.

---

## 7. State Machine: What the Schema Does and Doesn't Enforce

| Concern | Enforced by |
|---|---|
| Which transitions are legal | **App**: the table in `bins/state_machine.py` (file 06). No trigger. |
| Which state combinations are impossible | **DB**: the CHECK constraints in §6.1 |
| No lost updates between two writers | **DB**: row locks, plus the `version` guard (§9.3) |
| Every change is audited | **App**: `transition()` writes the audit row in the same transaction |

`transition()` revert rule (a **refinement of file 02 §4.1**): the sweeper timeout and the
"AI unavailable" path both revert `QC_PENDING` to **`qc_prev_state`** (which is `FILLING` or
`CONTAMINATED_LOCKED`), not always to `FILLING`. Entering `QC_PENDING` must **not** wipe the previous
verdict fields, so a reverted `CONTAMINATED_LOCKED` bin still shows why it was rejected.

---

## 8. Audit Hash-Chain Specification

One chain **per bin**, linked by `prev_hash`.

### 8.1 Hash input

```
payload = "|".join([
    prev_hash,                       # 64 hex chars; 64 × "0" for seq = 1
    str(bin_id),                     # lowercase hyphenated UUID
    str(seq),
    from_state or "",                # "" for the genesis entry
    to_state,
    actor,
    canonical_json(meta),
    created_at_iso,                  # UTC, fixed format: YYYY-MM-DDTHH:MM:SS.ffffffZ
])
hash = sha256(payload.encode("utf-8")).hexdigest()
```

`canonical_json(x) = json.dumps(x, sort_keys=True, separators=(",", ":"), ensure_ascii=True)`

### 8.2 The number rule (the classic chain-breaking bug)

**`meta` must contain no floats.** Weights, purity and money are written as **strings**
(`"weight_kg": "15.04"`). Postgres JSONB can re-serialise numbers (`1.50` can come back as `1.5`),
and then re-hashing at verify time produces a different digest even though nothing was tampered with.
Strings round-trip exactly.

### 8.3 Append procedure (inside `transition()`, with the bin row already locked)

1. `last = SELECT seq, hash FROM audit_log WHERE bin_id = :id ORDER BY seq DESC LIMIT 1`
2. `seq = last.seq + 1` (or `1`), `prev_hash = last.hash` (or 64 zeros)
3. Set `created_at = now(UTC)` in Python, compute `hash`, `INSERT`.

The bin row lock is what makes `seq` race-free, and `uq_audit_bin_seq` is the backstop.

### 8.4 Verification (file 09)

Walk the chain in `seq` order. Recompute each hash from its stored fields, and check that each
`prev_hash` equals the previous row's `hash`. Report `valid` plus the first broken `seq`.
**Limitation to state in the README:** this proves tamper-*evidence* for a reader who trusts the latest
hash. Someone with database write access could recompute the whole chain, so it is not a blockchain
and not tamper-*proof*.

---

## 9. Concurrency & Locking Rules

### 9.1 Lock ordering (avoids deadlocks)

Every write transaction acquires locks in this fixed order:
1. **Advisory lock, shared:** `pg_advisory_xact_lock_shared(ADVISORY_KEY)`. Taken first by **every** write `unit_of_work`.
2. **Row locks on `bins`**, ordered by `bins.id` ascending.
3. Row locks on `orders` (by `id`).
4. Inserts into audit, wallet and stops (no locks needed).

`ADVISORY_KEY` is one constant in `config.py` (for example `7420001`).

This **refines file 03 §10**: it said reset and order creation take the advisory lock. Taking it
shared in *all* write transactions means reset (which takes it **exclusive**) waits for every in-flight
write and blocks new ones. Concurrent writes never block each other, because shared locks don't conflict.

### 9.2 Pooling lock

```sql
SELECT b.* FROM bins b JOIN kitchens k ON k.id = b.kitchen_id
WHERE b.state = 'VERIFIED_PURE' AND b.category = :category
ORDER BY b.id
FOR UPDATE OF b SKIP LOCKED;
```
SQLAlchemy: `.with_for_update(skip_locked=True, of=Bin)`. Distances are computed in Python afterwards.

Behaviour to document: when two buyers race, the loser's query *skips* the winner's locked rows. If it
then lacks supply, its 409 `available_kg` reflects only what it could see, which is a conservative
number. The outcome (one 201 and one 409) is still correct.

### 9.3 Version guard

`transition()` issues:
```sql
UPDATE bins SET state=:to, version = version + 1, updated_at=:now, ...
WHERE id=:id AND version=:expected_version;
```
and raises `STALE_STATE` (409) if 0 rows matched. With row locks this should never fire. It is
defence in depth and a clear error rather than silent overwrite if a code path forgets the lock.

Do **not** use SQLAlchemy's `version_id_col` mapper option. It fights with explicit locking and
produces confusing `StaleDataError`s in the sweeper.

### 9.4 In-flight verify vs. reset or sweeper

The verify flow has tx1 (set `QC_PENDING`), an AI call with no transaction, then tx2 (store verdict).
Between them the bin can be reverted by the sweeper or replaced by a reset. **tx2 must re-read the bin
under lock and confirm `state == 'QC_PENDING'` and `version == version_after_tx1`.** If not, abandon
the result and return 409 `STALE_VERIFICATION`. This is specified in file 07.

---

## 10. Key Queries (reference implementations)

**Pool summary** (always computed, never stored):
```sql
SELECT category,
       SUM(weight_kg)               AS available_kg,
       COUNT(*)                     AS bin_count,
       COUNT(DISTINCT kitchen_id)   AS kitchen_count,
       MAX(updated_at)              AS updated_at
FROM bins WHERE state = 'VERIFIED_PURE' GROUP BY category;
```
Categories with no rows are filled in as `0` by the service, so the response always lists all three.

**Wallet (derived):**
```sql
SELECT
  COALESCE(SUM(amount_inr) FILTER (WHERE type='PAYOUT'),          0) AS balance_inr,
  COALESCE(SUM(amount_inr) FILTER (WHERE type='DISPOSAL_SAVING'), 0) AS disposal_fees_saved_inr,
  COALESCE(SUM(kg)         FILTER (WHERE type='PAYOUT'),          0) AS kg_diverted_total
FROM wallet_transactions WHERE kitchen_id = :kitchen_id;
```
`total_earned_inr` equals `balance_inr` in the MVP (no withdrawals exist, a non-goal).

**Sweeper candidates:**
```sql
SELECT id FROM bins
WHERE state='QC_PENDING' AND qc_started_at < now() - make_interval(secs => :timeout)
ORDER BY id FOR UPDATE SKIP LOCKED;
```

**Remaining stops:**
```sql
SELECT COUNT(*) FROM order_stops WHERE order_id=:id AND picked_up_at IS NULL;
```

---

## 11. Seed Data Specification

### 11.1 Deterministic IDs

```
SEED_NAMESPACE = UUID("6f1d3c1e-8a52-4c3e-9d0b-2b7a9a1c4e10")   # fixed forever, in config.py
kitchen.id = uuid5(SEED_NAMESPACE, "kitchen:" + slug)
buyer.id   = uuid5(SEED_NAMESPACE, "buyer:"   + slug)
bin.id     = uuid5(SEED_NAMESPACE, "bin:" + kitchen_slug + ":" + category)
```
Same IDs on every environment and after every reset. Because the QR signature is `HMAC(secret, bin.id)`,
**QR codes stay valid across resets.** The README lists the demo kitchen's three bin IDs.

### 11.2 Kitchens (12, Bengaluru; names are **fictional**)

| # | slug | Name | Area | lat | lng |
|---|---|---|---|---|---|
| K01 | `freshpressery-cafe` | **FreshPressery Cafe (DEMO KITCHEN)** | Koramangala | 12.9352 | 77.6245 |
| K02 | `zest-juice-bar` | Zest Juice Bar | Indiranagar | 12.9784 | 77.6408 |
| K03 | `pulp-and-co` | Pulp & Co. Juicery | HSR Layout | 12.9116 | 77.6474 |
| K04 | `citrus-lane-cafe` | Citrus Lane Cafe | Jayanagar | 12.9250 | 77.5938 |
| K05 | `bean-theory` | Bean Theory Roasters | MG Road | 12.9756 | 77.6068 |
| K06 | `daily-grind` | The Daily Grind | Malleshwaram | 13.0035 | 77.5646 |
| K07 | `third-wave-corner` | Third Wave Corner | BTM Layout | 12.9166 | 77.6101 |
| K08 | `brew-bunker` | Brew Bunker | Bellandur | 12.9304 | 77.6784 |
| K09 | `spice-route-kitchen` | Spice Route Kitchen | Whitefield | 12.9698 | 77.7500 |
| K10 | `dosa-junction` | Dosa Junction | Basavanagudi | 12.9422 | 77.5753 |
| K11 | `grand-hebbal-hotel` | Grand Hebbal Hotel | Hebbal | 13.0358 | 77.5970 |
| K12 | `techpark-canteen` | TechPark Canteen | Electronic City | 12.8452 | 77.6602 |

All have `pos_provider = 'Petpooja (simulated)'`. Using fictional names avoids implying a
partnership with real brands.

### 11.3 Buyers (3)

| slug | Company | Industry | Area | lat | lng |
|---|---|---|---|---|---|
| `greenpeel-naturals` | GreenPeel Naturals | `COSMETICS` | Peenya | 13.0285 | 77.5197 |
| `biofuel-bengaluru` | BioFuel Bengaluru | `BIODIESEL` | Hosur Road | 12.8399 | 77.6770 |
| `myco-farms` | Myco Farms | `MUSHROOM_FARM` | Yelahanka | 13.1005 | 77.5963 |

The default demo buyer is `greenpeel-naturals`.

### 11.4 Bins (16)

Grades by category: `CITRUS_PEEL → COSMETIC_GRADE_A`, `COFFEE_GROUNDS → AGRI_GRADE_A`,
`USED_OIL → BIODIESEL_GRADE_A`. File 07 defines the grade rules, and the seed only reuses those strings.

| Label | Kitchen | Category | State | kg | Purity | Extra |
|---|---|---|---|---|---|---|
| Bin #01 | K01 FreshPressery | `CITRUS_PEEL` | `EMPTY_SANITIZED` | 0 | | **Demo bin** |
| Bin #02 | K01 FreshPressery | `COFFEE_GROUNDS` | `EMPTY_SANITIZED` | 0 | | |
| Bin #03 | K01 FreshPressery | `USED_OIL` | `EMPTY_SANITIZED` | 0 | | |
| Bin #04 | K02 Zest | `CITRUS_PEEL` | `VERIFIED_PURE` | 12.00 | 98.50 | |
| Bin #05 | K03 Pulp & Co. | `CITRUS_PEEL` | `VERIFIED_PURE` | 11.00 | 97.80 | |
| Bin #06 | K04 Citrus Lane | `CITRUS_PEEL` | `VERIFIED_PURE` | 12.00 | 99.10 | |
| Bin #07 | K04 Citrus Lane | `COFFEE_GROUNDS` | `VERIFIED_PURE` | 7.00 | 98.00 | |
| Bin #08 | K05 Bean Theory | `COFFEE_GROUNDS` | `VERIFIED_PURE` | 8.00 | 97.50 | |
| Bin #09 | K06 Daily Grind | `COFFEE_GROUNDS` | `VERIFIED_PURE` | 9.00 | 99.00 | |
| Bin #10 | K07 Third Wave | `COFFEE_GROUNDS` | `VERIFIED_PURE` | 8.50 | 98.20 | |
| Bin #11 | K08 Brew Bunker | `COFFEE_GROUNDS` | `VERIFIED_PURE` | 7.50 | 96.80 | |
| Bin #12 | K09 Spice Route | `USED_OIL` | `VERIFIED_PURE` | 38.00 | 98.90 | |
| Bin #13 | K10 Dosa Junction | `USED_OIL` | `VERIFIED_PURE` | 27.50 | 97.00 | |
| Bin #14 | K11 Grand Hebbal | `USED_OIL` | `FILLING` | 22.00 | | not yet verified |
| Bin #15 | K11 Grand Hebbal | `COFFEE_GROUNDS` | `FILLING` | 5.40 | | not yet verified |
| Bin #16 | K12 TechPark | `CITRUS_PEEL` | `CONTAMINATED_LOCKED` | 9.50 | 82.00 | `contaminants=["plastic_wrapper"]`, `fix_hint="Remove the plastic wrapper and rescan"`, `verdict_source=FALLBACK_CACHE` |

### 11.5 Seed invariants (assert these in a test)

| Category | Verified pool at seed | Bins | Kitchens |
|---|---|---|---|
| `CITRUS_PEEL` | **35.00 kg** | 3 (#04, #05, #06) | 3 |
| `COFFEE_GROUNDS` | **40.00 kg** | 5 (#07 to #11) | 5 |
| `USED_OIL` | **65.50 kg** | 2 (#12, #13) | 2 |

These satisfy the golden path (file 02 §14): `35.00 + 15.04 = 50.04 ≥ 50`, and a 50 kg citrus order
takes **all four** bins (#04, #05, #06 and the freshly verified #01).

Verified seed bins get `last_verified_at = seed time`, `verdict_source = NULL`, `last_image_hash = NULL`,
`locked_weight_kg = NULL`, `version = 1`.

### 11.6 Seed audit chain

Every bin (all 16) gets a **genesis** audit entry: `seq = 1, from_state = NULL, to_state = <seed state>,
actor = SYSTEM, meta = {"seed": "true", "weight_kg": "<kg as string>"}, prev_hash = 64 zeros`. This is the
only place `from_state` is NULL. The ledger verify endpoint therefore returns `valid: true` on every
bin immediately after seeding.

### 11.7 Seed wallet history (demo kitchen K01 only)

| Type | amount_inr | kg | note |
|---|---|---|---|
| `PAYOUT` | 1245.00 | 83.00 | `seed history` |
| `DISPOSAL_SAVING` | 332.00 | 83.00 | `seed history` |

After the golden path completes, K01's balance is `1245.00 + 225.60 = ₹1470.60` and its disposal
savings are `332.00 + 60.16 = ₹392.16`. These numbers must appear in `golden_path.py` assertions.

### 11.8 Golden-path order figures (for assertions)

| Item | Value |
|---|---|
| Pooled weight | 50.04 kg (4 bins) |
| Buyer total | 50.04 × 20 = **₹1000.80** |
| Kitchen payouts total | 50.04 × 15 = **₹750.60** (K02 ₹180.00, K03 ₹165.00, K04 ₹180.00, K01 ₹225.60) |
| Platform margin | **₹250.20** |
| Disposal savings credited | 50.04 × 4 = ₹200.16 |

---

## 12. Reset Procedure (database view)

`POST /system/reset-demo` runs as one transaction, in this order (order matters because of foreign keys):

1. `pg_advisory_xact_lock(ADVISORY_KEY)`, **exclusive**. This waits for all in-flight writers.
2. `DELETE FROM wallet_transactions, order_stops, order_routes, audit_log, idempotency_keys, ai_verdict_cache`.
3. **Upsert** the 12 kitchens, 3 buyers and 16 bins (`INSERT … ON CONFLICT (id) DO UPDATE`) to seed
   values, setting `order_id = NULL`, `version = 1`, and clearing all verdict and QC fields not in §11.4.
4. `DELETE FROM orders` (no bin points at an order any more).
5. Re-insert the genesis audit entries (§11.6) and seed wallet history (§11.7).
6. Commit. **After** the commit, emit `DEMO_RESET`.

Rules:
- Use `DELETE`, not `TRUNCATE`. `TRUNCATE` takes `ACCESS EXCLUSIVE` locks and is needlessly aggressive
  against free-tier poolers. These tables are tiny, so `DELETE` is well under the 1 s target.
- **Never** delete kitchens, buyers or bins. Their IDs are what the QR codes reference.
- The seeder and the reset share one function, `restore_seed_state(session)`. The `--if-empty` startup
  seed is the same function guarded by `SELECT count(*) FROM kitchens = 0`.
- The sweeper skips one tick if a reset is in progress (it blocks on the shared advisory lock anyway).

---

## 13. Migration Plan (Alembic)

| Revision | Content |
|---|---|
| `0001_initial` | All 10 tables, CHECK constraints (§6.1), unique constraints, indexes (§6.2), including the partial indexes via `postgresql_where=` |

One migration is enough for the hackathon. Rules:
- Set `naming_convention` on `MetaData` **before** the first autogenerate.
- Review the autogenerated file: Alembic does not detect CHECK constraints reliably or partial-index changes.
  Write those by hand with `op.create_check_constraint` / `op.create_index(..., postgresql_where=...)`.
- `alembic upgrade head` must be re-runnable on an up-to-date DB with no effect (the Docker entrypoint runs it every start).
- Never edit `0001` after a deploy. Add `0002`.

---

## 14. Requirements This File Places on Later Files

**`05_SECURITY.md`:** the QR signature is `HMAC(QR_HMAC_SECRET, bin.id)`, so rotating the secret invalidates
QR codes. Audit `meta` and `idempotency_keys.response_json` must never contain secrets, `sig` values or image bytes.

**`06_FEATURE_QR_BIN_STATE_MACHINE.md`:** implement `transition()` with the §9.3 version guard, the §7 revert rule
(`QC_PENDING → qc_prev_state`, actor `SYSTEM`) and the `reset_to_empty()` helper (§6.1). Define the transition table as data.
Add error code `STALE_STATE` (409).

**`07_FEATURE_POS_SYNC_AND_AI_PURITY.md`:** the cache key is `image_hash`. Handle tx2 revalidation (§9.4) with
`STALE_VERIFICATION` (409). Resolve the open question from file 03: an image whose `detected_category` differs from
the bin's category is rejected with **409 `CATEGORY_MISMATCH`**, and the bin returns to `qc_prev_state`. Define grade rules
(§11.4 strings).

**`08_FEATURE_POOLING_AND_ROUTING.md`:** use the §9.2 query, the §9.1 lock order and the price snapshot columns. Create `order_stops`
with `sequence_no = NULL`, then set it once after routing. Persist `telemetry`.

**`09_FEATURE_LEDGER_WALLET_AND_DEMO_OPS.md`:** implement §8 exactly (separator, canonical JSON, string-only numbers),
the §10 wallet query, the §12 reset order, and the §11.8 assertions in `golden_path.py`.

New error codes to add to file 03 §9.3: `STALE_STATE` (409), `STALE_VERIFICATION` (409), `CATEGORY_MISMATCH` (409).

---

## 15. Acceptance Checklist
- [ ] `alembic upgrade head` on an empty DB creates all 10 tables and every named constraint and index
- [ ] Re-running `upgrade head` is a no-op
- [ ] No native Postgres enum types exist (`SELECT typname FROM pg_type WHERE typtype='e'` returns nothing)
- [ ] Seed twice in a row gives identical row counts and identical IDs
- [ ] Seed assertions pass: pool = 35.00 / 40.00 / 65.50 kg, with 3 / 5 / 2 bins
- [ ] Every one of the 16 bins has a valid genesis audit entry
- [ ] Inserting a bin with `state='EMPTY_SANITIZED'` and `weight_kg=5` fails with `ck_bins_empty_has_no_weight`
- [ ] Setting `state='LOCKED_IN_POOL'` without an `order_id` fails with `ck_bins_order_iff_locked`
- [ ] A second `PAYOUT` for the same `(order_id, bin_id)` fails with `uq_wallet_order_bin_type`
- [ ] Reset leaves kitchen, buyer and bin IDs unchanged, and a previously printed QR still verifies
- [ ] Reset completes in under 1 s on the hosted DB, 10 times in a row
- [ ] The audit hash round-trips: write a row, read it back through JSONB, recompute, and the hash matches
- [ ] No column of type `FLOAT`/`REAL` stores kg or INR (only lat/lng are doubles)

---

## 16. Prompt Hint (for Antigravity / Cursor)
> "Read `01` to `04`. Create SQLAlchemy 2.0 async models and one Alembic migration for exactly the 10
> tables in section 5. Use `VARCHAR` + CHECK for enums (`native_enum=False`), `NUMERIC` for kg and INR,
> and `Uuid` primary keys. Add every constraint in section 6.1 and every index in section 6.2
> (partial indexes via `postgresql_where`). Set a `naming_convention`. Then write
> `scripts/seed.py` with one `restore_seed_state(session)` function using the deterministic UUIDs
> of section 11.1 and the data in sections 11.2 to 11.7. Do not add columns, tables or a stored wallet
> balance that are not in this file."