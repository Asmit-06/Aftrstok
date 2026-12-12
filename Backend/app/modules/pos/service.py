from decimal import Decimal, ROUND_HALF_UP

from sqlalchemy import select

from app.core.context import RequestContext
from app.core.db import unit_of_work
from app.core.errors import AppError, ErrorCode
from app.core.idempotency import (
    check_idempotency,
    hash_request_payload,
    store_idempotency,
)
from app.core.telemetry import telemetry
from app.models.bin import Bin
from app.models.enums import Actor, BinState
from app.models.kitchen import Kitchen
from app.modules.bins.state_machine import transition
from app.modules.pos.bom import calculate_waste
from app.modules.pos.schemas import (
    PosBinSkippedOut,
    PosBinUpdatedOut,
    PosSyncRequest,
    PosSyncResponse,
)

POS_SYNC_ENDPOINT = "POST /pos/sync"
ACCEPTING_STATES = {BinState.EMPTY_SANITIZED, BinState.FILLING}


def validate_idempotency_key(raw_key: str | None) -> str:
    # Require Idempotency-Key header (400 if missing) and enforce ASCII printable 8..128 chars
    if raw_key is None or not raw_key.strip():
        raise AppError(
            ErrorCode.IDEMPOTENCY_KEY_REQUIRED,
            400,
            "Idempotency-Key header is required",
        )
    key = raw_key.strip()
    if not (8 <= len(key) <= 128) or not all(32 <= ord(ch) <= 126 for ch in key):
        raise AppError(
            ErrorCode.VALIDATION_ERROR,
            422,
            "Idempotency-Key must be 8 to 128 printable ASCII characters",
        )
    return key


async def sync_pos_sales(
    ctx: RequestContext,
    payload: PosSyncRequest,
    raw_idempotency_key: str | None,
) -> PosSyncResponse:
    key = validate_idempotency_key(raw_idempotency_key)
    request_hash = hash_request_payload(payload.model_dump(mode="json"))

    async with unit_of_work(ctx, advisory_lock=True):
        # Step 1: check idempotency replay before modifying any bin state
        cached_json = await check_idempotency(
            ctx.session,
            key=key,
            endpoint=POS_SYNC_ENDPOINT,
            request_hash=request_hash,
        )
        if cached_json is not None:
            cached_json["replayed"] = True
            telemetry.emit(
                "POS-BOM",
                f"replayed POS sync for kitchen {str(payload.kitchen_id)[:8]} (replayed=true)",
            )
            return PosSyncResponse.model_validate(cached_json)

        # Step 2: verify target kitchen exists
        kitchen = await ctx.session.scalar(
            select(Kitchen).where(Kitchen.id == payload.kitchen_id)
        )
        if kitchen is None:
            raise AppError(
                ErrorCode.KITCHEN_NOT_FOUND,
                404,
                f"Kitchen {payload.kitchen_id} not found",
            )

        # Step 3: calculate category totals via BOM engine
        kg_by_category, ignored_items = calculate_waste(
            (item.item_code, item.quantity) for item in payload.items
        )

        # Step 4: lock all bins for this kitchen in ascending ID order
        kitchen_bins = list(
            (
                await ctx.session.scalars(
                    select(Bin)
                    .where(Bin.kitchen_id == payload.kitchen_id)
                    .order_by(Bin.id.asc())
                    .with_for_update()
                )
            ).all()
        )
        bins_by_category = {b.category: b for b in kitchen_bins}

        bins_updated: list[PosBinUpdatedOut] = []
        skipped: list[PosBinSkippedOut] = []

        for category, added_kg in kg_by_category.items():
            if added_kg <= Decimal("0.00"):
                continue

            bin_row = bins_by_category.get(category)
            if bin_row is None:
                skipped.append(
                    PosBinSkippedOut(
                        bin_id=None,
                        category=category,
                        state=None,
                        reason="NO_BIN_FOR_CATEGORY",
                    )
                )
                continue

            if bin_row.state not in ACCEPTING_STATES:
                skipped.append(
                    PosBinSkippedOut(
                        bin_id=bin_row.id,
                        category=category,
                        state=bin_row.state,
                        reason="BIN_NOT_ACCEPTING",
                    )
                )
                continue

            new_weight = (bin_row.weight_kg + added_kg).quantize(
                Decimal("0.01"),
                rounding=ROUND_HALF_UP,
            )
            await transition(
                ctx,
                bin_row,
                BinState.FILLING,
                Actor.POS_WEBHOOK,
                meta={
                    "added_kg": f"{added_kg:.2f}",
                    "new_weight_kg": f"{new_weight:.2f}",
                    "idempotency_key": key,
                },
                updates={"weight_kg": new_weight},
            )
            bins_updated.append(
                PosBinUpdatedOut(
                    bin_id=bin_row.id,
                    category=category,
                    added_kg=float(added_kg),
                    weight_kg=float(new_weight),
                    state=bin_row.state,
                )
            )

        response = PosSyncResponse(
            kitchen_id=payload.kitchen_id,
            replayed=False,
            bins_updated=bins_updated,
            skipped=skipped,
            ignored_items=ignored_items,
        )

        # Step 5: store idempotency snapshot inside the same transaction
        store_idempotency(
            ctx.session,
            key=key,
            endpoint=POS_SYNC_ENDPOINT,
            request_hash=request_hash,
            status_code=200,
            response_json=response.model_dump(mode="json"),
        )

        # Step 6: queue POS_SYNCED event for post-commit broadcast
        ctx.events.add(
            "POS_SYNCED",
            {
                "kitchen_id": str(payload.kitchen_id),
                "kg_by_category": {
                    cat.value: float(kg)
                    for cat, kg in kg_by_category.items()
                    if kg > Decimal("0.00")
                },
            },
        )

        summary = ", ".join(
            f"{cat.value} +{kg:.2f} kg"
            for cat, kg in kg_by_category.items()
            if kg > Decimal("0.00")
        ) or "no recognized waste"
        telemetry.emit(
            "POS-BOM",
            f"synced kitchen {str(payload.kitchen_id)[:8]} -> {summary} (replayed=false)",
        )

        return response
