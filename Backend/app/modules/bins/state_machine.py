from datetime import datetime, timezone
from decimal import Decimal
from typing import Any
from uuid import UUID

from sqlalchemy import update

from app.core.context import RequestContext
from app.core.errors import AppError, ErrorCode
from app.models.bin import Bin
from app.models.enums import Actor, BinState
from app.modules.ledger import service as ledger_service

# Legal state transitions defined as data; only transitions listed here are permitted
ALLOWED_TRANSITIONS: dict[tuple[BinState, BinState], set[Actor]] = {
    (BinState.EMPTY_SANITIZED, BinState.FILLING): {Actor.POS_WEBHOOK},
    (BinState.FILLING, BinState.FILLING): {Actor.POS_WEBHOOK},
    (BinState.FILLING, BinState.QC_PENDING): {Actor.KITCHEN_SCAN},
    (BinState.CONTAMINATED_LOCKED, BinState.QC_PENDING): {Actor.KITCHEN_SCAN},
    (BinState.QC_PENDING, BinState.VERIFIED_PURE): {Actor.AI_GATEKEEPER},
    (BinState.QC_PENDING, BinState.CONTAMINATED_LOCKED): {Actor.AI_GATEKEEPER, Actor.SYSTEM},
    (BinState.QC_PENDING, BinState.FILLING): {Actor.SYSTEM},
    (BinState.VERIFIED_PURE, BinState.LOCKED_IN_POOL): {Actor.BUYER_ORDER},
    (BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT): {Actor.DRIVER_SCAN},
    (BinState.IN_TRANSIT, BinState.EMPTY_SANITIZED): {Actor.SYSTEM},
}


async def transition(
    ctx: RequestContext,
    bin_row: Bin,
    to_state: BinState,
    actor: Actor,
    *,
    meta: dict[str, str] | None = None,
    updates: dict[str, Any] | None = None,
) -> Bin:
    # Single entry point allowed to mutate bins.state; expects bin_row locked FOR UPDATE
    old_state = bin_row.state
    allowed_actors = ALLOWED_TRANSITIONS.get((old_state, to_state))
    if not allowed_actors or actor not in allowed_actors:
        raise AppError(
            ErrorCode.ILLEGAL_STATE_TRANSITION,
            409,
            f"Transition from {old_state.value} to {to_state.value} is not allowed for {actor.value}",
            details={"from": old_state.value, "to": to_state.value},
        )

    # Enforce revert rule: SYSTEM reverting QC_PENDING must restore qc_prev_state
    if old_state == BinState.QC_PENDING and actor == Actor.SYSTEM:
        if bin_row.qc_prev_state is None or to_state != bin_row.qc_prev_state:
            raise AppError(
                ErrorCode.ILLEGAL_STATE_TRANSITION,
                409,
                f"QC_PENDING revert must return to {bin_row.qc_prev_state}",
                details={"from": old_state.value, "to": to_state.value},
            )

    expected_version = bin_row.version
    now_utc = datetime.now(timezone.utc)

    # Merge caller column updates with state, version bump, and QC timer fields
    col_updates: dict[str, Any] = dict(updates or {})
    col_updates["state"] = to_state
    col_updates["version"] = expected_version + 1
    col_updates["updated_at"] = now_utc

    if to_state == BinState.QC_PENDING:
        # Preserve existing verdict fields while recording revert target
        col_updates["qc_started_at"] = now_utc
        col_updates["qc_prev_state"] = old_state
    elif old_state == BinState.QC_PENDING:
        col_updates["qc_started_at"] = None
        col_updates["qc_prev_state"] = None

    # Version-guarded UPDATE prevents lost updates if a caller forgot a row lock
    stmt = (
        update(Bin)
        .where(Bin.id == bin_row.id, Bin.version == expected_version)
        .values(**col_updates)
    )
    result = await ctx.session.execute(stmt)
    if result.rowcount == 0:
        raise AppError(
            ErrorCode.STALE_STATE,
            409,
            "Bin state was modified concurrently",
        )

    # Keep the loaded ORM object synchronized without emitting an extra SELECT
    for attr, value in col_updates.items():
        setattr(bin_row, attr, value)

    # Append hash-chained audit entry inside the same transaction
    await ledger_service.append_audit(
        ctx.session,
        bin_id=bin_row.id,
        from_state=old_state,
        to_state=to_state,
        actor=actor,
        meta=meta or {},
    )

    # Queue BIN_STATE_CHANGED so it broadcasts only after COMMIT succeeds
    ctx.events.add(
        "BIN_STATE_CHANGED",
        {
            "bin_id": str(bin_row.id),
            "from": old_state.value,
            "to": to_state.value,
            "weight_kg": float(bin_row.weight_kg),
        },
    )

    return bin_row


async def reset_to_empty(
    ctx: RequestContext,
    bin_row: Bin,
    order_id: UUID,
) -> Bin:
    # Clear all weight, verdict, QC, and order lock fields in one UPDATE to satisfy DB CHECK constraints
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
