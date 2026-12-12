# LoopKitchen — UX Changes

Scope: Flutter Web client under `loopkitchen-frontend/flutter/`. No backend files, endpoints, schemas, or routes were modified.

---

## 1. Changes per Screen & Shared Layer

### Navigation & App Shell (`lib/app.dart`)
- **First-run redirect:** When `api.baseUrl` is empty on app start, `GoRouter` redirects `/` → `/ops` once per session. When `appState.connected` becomes true for the first time, it redirects `/ops` → `/` once per session. `/ops` remains directly reachable at all times.
- **Mobile vs. desktop navigation:** Mobile bottom `NavigationBar` now has 4 destinations (**Overview**, **Kitchen**, **Buyer**, **More**), where **More** opens a bottom sheet with **Scan & driver**, **Orders & routes**, **Wallet & impact**, **Demo operations**, and recent session orders. Desktop keeps all 7 destinations in the left rail grouped into **SUPPLY** and **OPERATIONS**, plus a **RECENT ORDERS · THIS SESSION** section.
- **`PersonaMenu`:** Retitled the trigger to show the active destination instead of `"Demo workspace"` and changed the menu to a bottom sheet headed **"Jump to a demo workspace"**.
- **Warming strip & activity bell:** Added a non-blocking strip (*"Server is waking up. Retrying automatically."*) whenever `health['status'] == 'warming_up'`, and an app-bar bell button with unread count opening a right-side **Live Activity** panel.

### Realtime & State (`lib/core/app_state.dart`, `lib/widgets/skeleton.dart`)
- **Targeted event → refetch mapping:** Replaced blanket `refreshAll()` on every WS event with targeted refetches (`POS_SYNCED` → kitchen; `BIN_STATE_CHANGED` → kitchen + pool; `QC_COMPLETED` → kitchen + pool + `scanBin()` only when that bin is open; `POOL_UPDATED` → pool; `ORDER_*` / `PICKUP_CONFIRMED` → active order + pool; `WALLET_UPDATED` → wallet only; `DEMO_RESET` → full refresh).
- **400ms per-endpoint debounce & fallback-only polling:** Removed the permanent 3s polling timer while `/api/v1/ws/events` is open. Polling now runs only as a 10s fallback while the socket is disconnected and cancels as soon as the socket reconnects.
- **Loading vs. background refresh:** Separated `loading` (user-initiated fetches) from `refreshing` (background event/poll refetches). Added `SkeletonRows` (`surface2` bars) for initial loads of pool, bins, wallet, and orders instead of spinners over existing data.
- **Activity feed & session orders:** Added `List<ActivityItem>` (capped at 50) built strictly from inbound WS event payloads, and `List<RecentOrder>` in memory for orders visited in the current session.

### Error Handling & Formatting (`lib/core/error_copy.dart`, `lib/widgets/error_notice.dart`, `lib/core/format.dart`)
- **Human error copy:** Mapped all 20 `ErrorCode` values from `app/core/errors.py` (plus client-side `NOT_CONFIGURED` / `NETWORK_ERROR`) to plain-English titles, guidance, and recovery actions (`Prefill available`, `Retry-After` countdown, `Reload bin`, `Retake photo`, `Choose another photo`, `Open kitchen screen`, `Open Demo operations`). Unmapped codes show the raw code and `request_id` with a collapsible **Details** row.
- **Formatting:** Added `money()` / `moneyPdf()` using `intl` (`en_IN`, Indian grouping, 2 decimals, e.g. `₹12,345.60`), `kg()` (always 2 decimals + separate unit), `relTime()` (relative under 1 hour, absolute after), and `verdictSourceLabel()` (`AI verdict` / `Deterministic fallback`).
- **`EmptyConnect`:** Upgraded to a composed empty state with icon, label, and a secondary **Open Demo Operations** button on every screen except `/ops`.

### Overview (`/`)
- Consumes `PoolCategorySummary.updated_at` as relative freshness (`updated 12s ago`) on each category row, formats weights/currency via `kg()` and `money()`, and shows `SkeletonRows` on initial load.

### Kitchen Supply (`/kitchen`)
- **POS input & result block:** Replaced bare number fields with an item picker for `fresh_orange_juice` and `espresso_coffee` with `+/-` quantity steppers, predicted kg badges (clearly labelled *predicted*), and an optional custom `item_code` tester. Replaced `'N bins updated'` with a full result block showing `bins_updated` (`category`, `added_kg`, `weight_kg`, `state`), `skipped` (*Not added* with `reason` and blocking `state`), `ignored_items` (*Unrecognised item codes*), and the `replayed == true` *Safe replay* chip.
- **Bin tiles:** Enlarged QR code to **120px** (tappable to open a **320px** full-screen modal with bin label; signed URL never rendered as text), added `verdict_source` caption (`AI verdict` / `Deterministic fallback`), `updated_at` relative footer, individual `contaminants` chips, full-width `fix_hint` strip with a **Rescan** button, and state grouping ordered `CONTAMINATED_LOCKED`, `QC_PENDING`, `FILLING`, `VERIFIED_PURE`, `LOCKED_IN_POOL`, `IN_TRANSIT`, `EMPTY_SANITIZED`.

### Buyer Marketplace (`/buyer`)
- Removed hardcoded dropdown prices (`₹20/kg`, `₹12/kg`, `₹50/kg`). Category dropdown shows category names only.
- Added `updated_at` relative freshness on each pool card, inline helper text for the `> 0` and `<= 500.00 kg` limit, an advisory inline hint (*"Pool currently shows X kg"*) when `required_kg` exceeds pool summary, `INSUFFICIENT_SUPPLY` prefill recovery button, `Finding verified supply…` button + skeleton summary while in flight, and a **Recent orders (`This session`)** panel.

### Scan & Driver (`/scan/:binId`)
- **Fixed photo upload bug:** Stores the `XFile` returned by `ImagePicker` (instead of `x.name`), reads bytes via `pickedPhoto.readAsBytes()`, and displays a thumbnail preview, filename, and **Remove** button.
- **Mutually exclusive input & web camera handling:** Photo upload and demo sample selection are mutually exclusive modes. On web (`kIsWeb`), uses gallery/file picker instead of `ImageSource.camera`.
- **QC_PENDING / WAIT:** Shows an elapsed timer, *"The server sweeps stuck verifications automatically."*, and polls `scanBin()` every 3s only while `WAIT`/`QC_PENDING` is on screen.
- **VerdictCard & actions:** Renders `verdict_source` as `AI verdict` or `Deterministic fallback` (never `'Backend'`), contaminants as chips, `fix_hint` as **NEXT ACTION**, a single full-width 48px primary button per API `action`, an irreversible-pickup confirmation sheet (`kitchen_name`, `stop_no`, `weight_kg`, `order_id`) with `remaining_stops` / `out_of_sequence` feedback, and a **Back to kitchen** app-bar button.

### Order & Route (`/orders/:orderId`)
- **Real route geometry (`lib/widgets/route_schematic.dart`):** Replaced the hardcoded 4-point `_RoutePainter` with `RealRoutePainter`, which projects the GeoJSON `LineString` (`geometry.coordinates`) and per-stop `lat`/`lng` coordinates to the canvas with cosine-latitude scaling, preserved aspect ratio, and 12px padding. Shows `source` (`OSRM` / `LOCAL_FALLBACK`) and keeps *"Approximate local route fallback."* when applicable.
- **Pooling engine & stops:** Added the **Pooling engine** panel displaying `bins_considered`, `bins_locked`, `radius_km`, and `lock_ms`. Added `buyer_price_per_kg` and `kitchen_payout_per_kg` to the order grid, `payout_inr` per stop, and `X of Y stops collected` progress in the stops header. Fixed the unconstrained `Wrap` layout by sizing `MetricCard`s explicitly from `LayoutBuilder` constraints.

### Wallet & Impact (`/impact`)
- Applied `money()` / `kg()` / `relTime()` to wallet metrics, transactions table, and generated PDF (`moneyPdf()` uses `INR` with `en_IN` grouping because standard PDF fonts lack the `₹` glyph).

### Demo Operations (`/ops`)
- Rebuilt the connection card as a 3-step checklist (**1. API base URL → 2. Kitchen UUID → 3. Buyer UUID**) with completion ticks and a single **Save & connect** button.
- System health renders the exact 4 keys (`db`, `ai`, `routing`, `reset_enabled`) with state dots and raw API strings.
- Added the inline **Network activity** feed above **Live telemetry**.
- Disabled **Reset demo** and added a `RESET DISABLED` chip when `health['reset_enabled'] != true`.

---

## 2. API Fields Now Consumed

| Endpoint / Model | Fields newly consumed |
|---|---|
| `OrderDetailResponse` | `engine_telemetry.{bins_considered, bins_locked, radius_km, lock_ms}`, `totals.{buyer_price_per_kg, kitchen_payout_per_kg}`, `breakdown[].payout_inr` |
| `OrderRouteResponse` | `geometry.coordinates` (GeoJSON LineString), `stops[].{lat, lng, sequence_no, picked_up_at}` |
| `PosSyncResponse` | `skipped[].{category, state, reason}`, `ignored_items[]`, `replayed` |
| `BinOut` | `verdict_source`, `updated_at`, `contaminants[]` |
| `PoolCategorySummary` | `updated_at` |
| `HealthResponse` | `reset_enabled`, `status == 'warming_up'` |
| `Error` / HTTP 429 | `Retry-After` response header, `details.fields[].loc`, `details.available_kg` |

---

## 3. Deliberate Skips & Notes

- **`flutter_map` / `latlong2` tile map:** Not added because the build environment is offline and `flutter_map` / `latlong2` are not in the local pub cache. Implemented the prompt's second acceptable option (`CustomPainter` projecting the real GeoJSON `geometry` coordinates and stop `lat`/`lng` with aspect-ratio-preserving bounding-box scaling and 12px padding).
- **Live network / web browser E2E verification:** `flutter analyze`, `flutter test`, and `flutter build web` ran and passed locally; live backend E2E checks (photo upload against FastAPI, WS network-tab request count, and phone-camera QR scan) require a running FastAPI instance.
