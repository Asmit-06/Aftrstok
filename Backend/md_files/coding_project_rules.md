# LoopKitchen · Coding & Engineering Rules

Follow these rules strictly across every file in the repository.

---

## 1. Simplicity First
- **Write simple, direct code.** Prefer plain functions, clear `if/else` statements, and flat control flow over deep abstractions, metaclasses, or unnecessary design patterns.
- **No over-engineering.** Do not introduce extra libraries, background queues, or frameworks not listed in `03_ARCHITECTURE_AND_TECH_STACK.md`.
- **Small, focused functions.** Each function should do one clear job. If a function grows hard to follow, split it into small helper functions.
- **No dead code.** Do not leave commented-out code blocks, unused imports, or placeholder TODOs in committed files.

---

## 2. Commenting Rules (Strict)
- **NO decorative comment lines.** Hashboxes, ASCII banners, divider bars, and repeated `/* ... */` or `####` lines are **strictly prohibited**.
  - Bad:
    ```python
    # ================================
    # STATE MACHINE LOGIC
    # ================================
    ##################################
    ```
  - Good:
    ```python
    # Validate that the requested bin transition is allowed
    ```
- **Use simple block comments** (a single `#` line) before a block of code to identify what that block does.
- **Line-by-line comments are encouraged.** You may comment each individual line of code with a short, plain `#` comment explaining exactly what that line does, especially in state transitions, DB queries, locking, and security checks.
  - Example:
    ```python
    # Lock the bin row so concurrent requests cannot modify it at the same time
    bin_row = await session.scalar(select(Bin).where(Bin.id == bin_id).with_for_update())
    # Return 404 if the bin does not exist in the database
    if bin_row is None:
        raise AppError(ErrorCode.BIN_NOT_FOUND, 404, "Bin not found")
    # Check that the bin is currently locked for pickup
    if bin_row.state != BinState.LOCKED_IN_POOL:
        raise AppError(ErrorCode.ILLEGAL_STATE_TRANSITION, 409, "Bin is not ready for pickup")
    ```
- Keep comments factual and concise. Do not write jokes, essays, or redundant decoration.

---

## 3. Architecture & Data Integrity Rules
- **Thin routers, logic in services.** Routers only validate input, call one service function, and return a Pydantic response schema. Never run SQL in a router.
- **Single state-machine entry point.** Only `app/modules/bins/state_machine.py` (`transition()` and `reset_to_empty()`) may mutate `bins.state`. Never assign `bin.state = ...` anywhere else.
- **No external calls inside a DB transaction.** Never call Gemini or OSRM inside `unit_of_work`. Commit `tx1`, make the external call, then open `tx2`.
- **Emit WebSocket events only after commit.** Queue events on `ctx.events` inside `unit_of_work`; let `ctx.events.flush(hub)` run only after `COMMIT` succeeds.
- **Never store derived counters.** The supply pool is always queried from `bins WHERE state = 'VERIFIED_PURE'`. Wallet balances are always summed from `wallet_transactions`.
- **Use `Decimal` for kg and INR.** Never use `float` for weights, prices, or payouts. Round to 2 decimal places with `ROUND_HALF_UP`.
- **String-only numbers in `audit_log.meta`.** Always format numeric values as strings (e.g. `"15.04"`) inside `audit_log.meta` so PostgreSQL `JSONB` never alters formatting and breaks SHA-256 verification.
- **Respect lock ordering.** Always acquire the shared advisory lock first (`unit_of_work`), then lock `bins` ordered by `bins.id ASC`, then `orders`.
- **Config over hardcoding.** All pricing, BOM ratios, purity thresholds, and timeouts must be read from `app/config.py`.

---

## 4. Security & Reliability Rules
- **Verify HMAC before any DB query.** All `/scan/{bin_id}*` routes must use `Depends(require_valid_qr_sig)` with `hmac.compare_digest`.
- **Never leak secrets or `sig`.** Never log `sig`, `QR_HMAC_SECRET`, `GEMINI_API_KEY`, or `DATABASE_URL` in server logs, `/system/logs/stream`, `audit_log.meta`, or WebSocket events.
- **Strict Pydantic input schemas.** Use `ConfigDict(extra="forbid", str_strip_whitespace=True)` on all request models.
- **Uniform error responses.** Always raise `AppError` with an `ErrorCode` enum value from `app/core/errors.py`. Never invent inline error code strings.
- **Async everywhere.** Never import `requests` or use synchronous DB calls in FastAPI handlers.
- **Single worker only.** Run Uvicorn with `--workers 1` so the in-memory WebSocket hub and circuit breaker stay consistent.