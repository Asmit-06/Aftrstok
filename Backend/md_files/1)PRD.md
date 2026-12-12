# 01 · Product Requirements Document (PRD)
**Project:** LoopKitchen
**Doc scope:** Backend-driving PRD (the frontend PRD will derive from this one)
**Hackathon:** 36-hour, online, judged via GitHub README + live demo link + short video

---

## 1. Purpose & Scope

### 1.1 One-line pitch
LoopKitchen is a B2B utility that turns inedible kitchen waste (citrus peels, spent coffee
grounds, used cooking oil) into **verified, bulk-grade raw material** for industrial buyers.

### 1.2 The problem
- Kitchens pay to dispose of waste that other industries want as raw material.
- Buyers (cosmetics, biodiesel, mushroom farms) won't buy small, unverified, contaminated lots.
- Chefs won't use anything that adds daily manual work.

### 1.3 The solution
1. **Zero-effort supply:** a POS sync predicts how much waste each kitchen generated.
2. **Trust layer:** each smart bin has a QR code. Scanning it triggers an AI purity check.
3. **Bulk layer:** buyers order in bulk. The system pools verified bins from nearby kitchens.
4. **Logistics layer:** one optimized milk-run route collects from all pooled kitchens.
5. **Proof layer:** a tamper-evident ledger feeds payouts and a sample ESG report.

### 1.4 What this document defines
What we are building, for whom, what is in or out of scope, and what "done" means.
It does NOT define implementation details (see files 03 to 09).

---

## 2. Two Product Modes

The product has two modes. **Mode 2 depends on Mode 1.**

| | Mode 1: Kitchen Supply | Mode 2: Bulk Buyer |
|---|---|---|
| User | Cafe / juice bar / restaurant manager | Industrial buyer (cosmetics, biodiesel, farm) |
| Goal | Turn waste into verified supply | Buy verified raw material in bulk |
| Key actions | Sync POS, scan bin QR, upload photo | View live supply, place bulk order, track route |
| Output | Bins in `VERIFIED_PURE` state | Locked order + route + completed delivery |

**Dependency rule:** the Buyer's supply pool contains ONLY bins that passed the AI purity
check in Mode 1. No verified bins means no supply, so Mode 2 cannot fulfil an order.

---

## 3. Personas

| Persona | Description | Needs | Touchpoint |
|---|---|---|---|
| **Kitchen Manager** (Mode 1) | Runs a cafe, busy, hates apps | Zero daily typing, lower disposal cost, a compliance paper | Dashboard (laptop) + QR scan page (phone) |
| **Bulk Buyer** (Mode 2) | Procurement lead at a factory | Guaranteed quality, bulk quantity, simple ordering | Buyer dashboard |
| **Driver** | Collects from kitchens on a route | Ordered stop list, quick pickup confirmation | The same QR scan page (state-aware) |
| **Judge** (meta-user) | Evaluates in under 3 minutes, no login | One-click demo, visible backend intelligence, nothing crashes | Live link, README, Swagger `/docs` |

---

## 4. Scope

### 4.1 Waste categories (MVP)
All quantities are stored in **kilograms**. Oil uses kg (≈ 0.92 kg per litre) to avoid unit bugs.

| Category | Enum | Typical buyer |
|---|---|---|
| Citrus peel | `CITRUS_PEEL` | Cosmetics / natural cleaner startup |
| Spent coffee grounds | `COFFEE_GROUNDS` | Mushroom farm / compost maker |
| Used cooking oil | `USED_OIL` | Biodiesel collector |

*(Stale bread / spent grain is P2: add only if time remains.)*

### 4.2 Feature priority

#### P0: Must ship (the demo fails without these)
| ID | Feature | Mode | Spec file |
|---|---|---|---|
| F1 | Bin digital twin with state machine | 1 | 06 |
| F2 | HMAC-signed QR links and a context-aware `/scan/{bin_id}` response | 1 | 06 |
| F3 | POS sync webhook with waste-ratio (BOM) engine, idempotent | 1 | 07 |
| F4 | AI purity check (Gemini) with strict schema, timeout and cached fallback | 1 | 07 |
| F5 | Live supply pool (verified bins only) | 2 | 08 |
| F6 | Bulk order with spatial pooling and ACID locking | 2 | 08 |
| F7 | Route optimization (OSRM with local fallback) | 2 | 08 |
| F8 | Driver pickup completion and wallet payout | Both | 09 |
| F9 | Real-time events over WebSocket | Both | 06, 09 |
| F10 | One-click demo reset | Ops | 09 |

#### P1: Should ship (strong differentiators)
| ID | Feature | Spec file |
|---|---|---|
| F11 | Hash-chained audit ledger | 09 |
| F12 | Sample ESG/compliance report data endpoint (the PDF is built on the frontend) | 09 |
| F13 | Live telemetry log stream (the "backend terminal") | 09 |
| F14 | Swagger/OpenAPI docs polished with examples | 03 |

#### P2: Nice to have (only if P0 and P1 are done and tested)
- Stale bread category
- Partial-fulfilment orders
- Multi-buyer concurrent-order stress script
- Pre-built Dart client generated from OpenAPI

### 4.3 Explicit non-goals (do NOT build)
- Real user accounts, login or password flows
- Real payments (the wallet is a ledger number only)
- Real POS integrations (Petpooja/Zomato). We expose a webhook and send mock payloads.
- Real IoT hardware (QR stickers only; weights come from POS prediction)
- Real driver GPS tracking (the route is planned, and pickup is confirmed by QR scan)
- Multi-city or multi-tenant admin panels
- Email/SMS notifications

---

## 5. User Stories & Functional Requirements

### Mode 1: Kitchen
| ID | Story | Requirement |
|---|---|---|
| K-1 | As a manager I sync today's sales so I don't type waste manually. | `POST /pos/sync` converts sold items into predicted bin weights. Re-sending the same payload must not double-count. |
| K-2 | As a manager I see my bins and their status. | `GET /kitchens/{id}/bins` returns bins with state, weight, purity and a signed QR URL. |
| K-3 | As a manager I scan a bin QR and prove it is clean. | `GET /scan/{bin_id}?sig=` returns the allowed action for the bin's current state. `POST /scan/{bin_id}/verify` accepts a photo. |
| K-4 | As a manager I'm told exactly why a bin was rejected. | The response lists detected contaminants and a human-readable fix. The bin moves to `CONTAMINATED_LOCKED`. |
| K-5 | As a manager I can re-scan after fixing. | `CONTAMINATED_LOCKED` allows a new verify attempt. |
| K-6 | As a manager I see my earnings and savings. | `GET /kitchens/{id}/wallet` returns balance, earnings, and disposal fees saved. |

### Mode 2: Buyer
| ID | Story | Requirement |
|---|---|---|
| B-1 | As a buyer I see how much verified supply exists right now. | `GET /pool/summary` returns kg available per category and the number of contributing kitchens. |
| B-2 | As a buyer I order a bulk quantity. | `POST /orders` with category and kg. The server pools verified bins, locks them and returns the breakdown. |
| B-3 | As a buyer I'm told clearly when supply is short. | The response is 409 `INSUFFICIENT_SUPPLY` with `available_kg` and `shortfall_kg`. Nothing is locked. |
| B-4 | As a buyer I see the pickup route. | `GET /orders/{id}/route` returns the ordered stops, geometry, distance, duration and CO2 estimate. |
| B-5 | As a buyer I track the order to completion. | Order status moves `POOLED → ROUTED → IN_TRANSIT → COMPLETED` and is pushed live. |

### Driver (via QR)
| ID | Story | Requirement |
|---|---|---|
| D-1 | As a driver I scan the same bin QR and confirm pickup. | When the bin is `LOCKED_IN_POOL`, the scan endpoint offers `CONFIRM_PICKUP`. Confirming moves the bin to `IN_TRANSIT`. |
| D-2 | As a driver, when all bins are collected the order completes. | The last pickup moves the order to `COMPLETED`, triggers payouts, and writes ledger entries. |

### Platform / Ops
| ID | Requirement |
|---|---|
| P-1 | `POST /system/reset-demo` restores the seed state in under 1 second. |
| P-2 | `GET /system/logs/stream` (WebSocket) streams backend events. |
| P-3 | Every state change writes an audit entry (hash-chained). |
| P-4 | `GET /system/health` reports DB, AI, and routing-provider status. |

---

## 6. Business Rules (single source of truth)

### 6.1 Purity thresholds
| Purity score | Result |
|---|---|
| ≥ 95% and no contaminants | `VERIFIED_PURE` (approved) |
| < 95% **or** any contaminant detected | `CONTAMINATED_LOCKED` (rejected) |

### 6.2 Pricing (configurable constants, not hard-coded in logic)
| Category | Buyer price / kg | Kitchen payout / kg | Disposal fee saved / kg |
|---|---|---|---|
| `CITRUS_PEEL` | ₹20 | ₹15 | ₹4 |
| `COFFEE_GROUNDS` | ₹12 | ₹8 | ₹4 |
| `USED_OIL` | ₹50 | ₹40 | ₹5 |

Platform margin = buyer price − kitchen payout.
Example: 50 kg citrus → buyer pays ₹1000, kitchens receive ₹750, platform keeps ₹250.

### 6.3 Waste ratio matrix (BOM engine defaults)
| Sold item | Waste produced | Category |
|---|---|---|
| 1 espresso-based coffee | 0.018 kg | `COFFEE_GROUNDS` |
| 1 fresh orange juice | 0.160 kg | `CITRUS_PEEL` |
| 1 portion of fried item | 0.025 kg oil residue | `USED_OIL` |

The ratios are config, not code. They are illustrative defaults, and the README must say so.

### 6.4 Pooling rules
- Only bins with `state = VERIFIED_PURE` and matching category are eligible.
- Bins are ranked by closeness to the buyer's factory, with larger weight as the tiebreaker.
- A bin is taken whole (no splitting). The order is satisfied when the pooled weight ≥ the requested kg.
- All bins are locked in one atomic transaction, or none are.

### 6.5 Environmental estimate (illustrative)
Net CO2 saved = (kg diverted × `DIVERSION_FACTOR`) − (route km × `TRANSPORT_FACTOR`)
Both factors are configurable constants. They are rough estimates for demonstration, not audited
figures. The README and the report must label them "estimated".

### 6.6 Honesty requirements
- The ESG / compliance report is a **sample document**. It must NOT claim to be an official
  FSSAI or government certificate.
- The README must state which parts are simulated: POS, payments, driver movement, weights.

---

## 7. Non-Functional Requirements

| Area | Requirement |
|---|---|
| **Latency** | Non-AI endpoints p95 < 300 ms. AI purity check returns in ≤ 4 s (including fallback). |
| **Demo reliability** | No external dependency (Gemini, OSRM) may cause a user-visible failure. Each has a fallback. |
| **Idempotency** | POS sync and the verify endpoint are safe to retry. |
| **Concurrency** | Two buyers ordering the same bins at once: exactly one wins, and the other gets a clean 409. |
| **Statelessness** | The API holds no state in memory except the WebSocket connection registry. |
| **Observability** | Every significant action emits a structured log event, which the terminal view streams. |
| **Portability** | `docker compose up` plus one seed command gives a working backend. |
| **Docs** | OpenAPI served at `/docs`, and every endpoint has a request and response example. |

---

## 8. Golden Path (the demo the backend must support flawlessly)

1. **Buyer view:** a cosmetics buyer requests 50 kg of citrus peel. Supply shows 35 kg. The order is rejected with `INSUFFICIENT_SUPPLY` (shortfall 15 kg).
2. **Kitchen view:** the manager clicks Sync POS. A bin goes `FILLING` with about 15 kg.
3. **Scan:** the manager scans the QR code (or uses the on-screen simulator) and uploads the contaminated sample. The result is **rejected** with a reason.
4. **Re-scan:** the manager uploads the clean sample. The result is **approved**. The pool shows 50 kg.
5. **Buyer view:** the same order now succeeds. Bins are locked, a route appears, and the pooled breakdown is shown.
6. **Driver scan:** the same QR code now offers "Confirm Pickup". After all stops, the order completes.
7. **Kitchen view:** the wallet increases, the ledger shows a verified chain, and the sample ESG report is downloadable.
8. **Reset:** one click restores the seed data for the next judge.

If every step above works, with no crashes and every fallback tested, we win on reliability.

---

## 9. Success Criteria (Hackathon)

| Criterion | Target |
|---|---|
| Golden path completes end to end | 100%, in 3 consecutive runs |
| Gemini unavailable | Demo still works through the cached sample fallback |
| OSRM unavailable | Route still returns through the local fallback |
| Reset | Under 1 s, repeatable 10 times |
| Concurrency test | 2 simultaneous orders: 1 success, 1 clean 409 |
| API docs | `/docs` loads with examples |
| README | Architecture diagram, "simulated vs real" table, setup in ≤ 3 commands |

---

## 10. Risks & Mitigations

| Risk | Likelihood | Mitigation |
|---|---|---|
| Gemini rate-limit or latency during judging | High | Timeout, circuit breaker, image-hash cache for the demo samples |
| OSRM public server down | Medium | Local nearest-neighbor fallback with straight-line geometry |
| Judge corrupts demo data | High | One-click reset, idempotent seed |
| Camera fails on a judge's phone | Medium | On-screen simulator plus clickable sample images using the same endpoints |
| Scope creep | High | P0 first. No P1 work until P0 passes the golden path. |
| Free-tier DB sleeps (cold start) | Medium | Health ping, and a "warming up" state in the frontend |
| Claims judged as overstated | Medium | Label estimates and simulations honestly (6.6) |

---

## 11. Glossary
- **Bin / Smart Bin:** a physical bin with a QR sticker, mirrored by a database record.
- **Digital twin:** the database representation of a physical bin, including its state.
- **Pool:** the set of all `VERIFIED_PURE` bins available to buyers.
- **Milk run:** one driver route collecting from several kitchens in sequence.
- **BOM engine:** converts items sold into the weight of waste produced.

---

## 12. Acceptance Checklist for this Document
- [ ] Both modes and their dependency are unambiguous
- [ ] Every P0 feature maps to a spec file
- [ ] Non-goals are agreed by the whole team
- [ ] Pricing and ratio constants are agreed
- [ ] Golden path is agreed as the single demo script

---

## 13. Prompt Hint (for Antigravity / Cursor)
> "Read `01_PRD.md` fully. Do not add features outside P0/P1. Treat Section 6 (Business
> Rules) as constants stored in a single `config.py`. Every endpoint named in Section 5
> must exist by the end of the project. Ask before adding anything listed in 4.3."