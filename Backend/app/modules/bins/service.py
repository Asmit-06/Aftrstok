from datetime import datetime, timezone
from typing import Any
from uuid import UUID

from sqlalchemy import func, select

from app.core.context import RequestContext
from app.core.db import unit_of_work
from app.core.errors import AppError, ErrorCode
from app.core.telemetry import telemetry
from app.models.bin import Bin
from app.models.enums import Actor, BinState, OrderStatus
from app.models.kitchen import Kitchen
from app.models.order import Order, OrderStop
from app.modules.bins.schemas import (
    PickupResponse,
    ScanAction,
    ScanBinSummary,
    ScanResponse,
)
from app.modules.bins.state_machine import reset_to_empty, transition
from app.modules.wallet import service as wallet_service


def _build_scan_decision(
    bin_row: Bin,
    kitchen_name: str,
    stop_no: int | None,
) -> tuple[ScanAction, str, dict[str, Any]]:
    # Map the current bin state to the exact UI action, message, and context (file 06 section 5)
    state = bin_row.state
    if state == BinState.EMPTY_SANITIZED:
        return (
            ScanAction.NONE,
            "Bin is empty. Waiting for today's POS sync.",
            {},
        )
    if state == BinState.FILLING:
        return (
            ScanAction.UPLOAD_PHOTO,
            "Ready for purity check. Upload a photo of the bin.",
            {"predicted_kg": float(bin_row.weight_kg)},
        )
    if state == BinState.QC_PENDING:
        return (
            ScanAction.WAIT,
            "Verification in progress...",
            {},
        )
    if state == BinState.CONTAMINATED_LOCKED:
        return (
            ScanAction.UPLOAD_PHOTO,
            "Contamination detected. Fix and rescan.",
            {
                "purity_score": float(bin_row.purity_score)
                if bin_row.purity_score is not None
                else None,
                "contaminants": list(bin_row.contaminants or []),
                "fix_hint": bin_row.fix_hint,
            },
        )
    if state == BinState.VERIFIED_PURE:
        return (
            ScanAction.VIEW_STATUS,
            f"Verified, {bin_row.weight_kg:.2f} kg, listed in the buyer pool.",
            {
                "weight_kg": float(bin_row.weight_kg),
                "purity_score": float(bin_row.purity_score)
                if bin_row.purity_score is not None
                else None,
                "grade": bin_row.grade,
            },
        )
    if state == BinState.LOCKED_IN_POOL:
        weight = bin_row.locked_weight_kg if bin_row.locked_weight_kg is not None else bin_row.weight_kg
        return (
            ScanAction.CONFIRM_PICKUP,
            "Assigned to buyer order. Confirm pickup when loaded.",
            {
                "order_id": str(bin_row.order_id),
                "stop_no": stop_no,
                "weight_kg": float(weight),
                "kitchen_name": kitchen_name,
            },
        )
    # BinState.IN_TRANSIT
    return (
        ScanAction.NONE,
        "Already collected.",
        {"order_id": str(bin_row.order_id)},
    )


async def scan_bin(ctx: RequestContext, bin_id: UUID) -> ScanResponse:
    # Read bin and kitchen state inside a transaction and emit SCAN_OPENED after commit
    async with unit_of_work(ctx, advisory_lock=False):
        row = (
            await ctx.session.execute(
                select(Bin, Kitchen)
                .join(Kitchen, Kitchen.id == Bin.kitchen_id)
                .where(Bin.id == bin_id)
            )
        ).first()
        if row is None:
            raise AppError(ErrorCode.BIN_NOT_FOUND, 404, f"Bin {bin_id} not found")

        bin_row, kitchen = row
        stop_no: int | None = None
        if bin_row.state in (BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT) and bin_row.order_id is not None:
            stop = await ctx.session.scalar(
                select(OrderStop).where(
                    OrderStop.order_id == bin_row.order_id,
                    OrderStop.bin_id == bin_row.id,
                )
            )
            if stop is not None:
                stop_no = stop.sequence_no

        action, message, context = _build_scan_decision(bin_row, kitchen.name, stop_no)

        # Queue SCAN_OPENED without any signature or secret fields
        ctx.events.add(
            "SCAN_OPENED",
            {
                "bin_id": str(bin_row.id),
                "kitchen_id": str(bin_row.kitchen_id),
            },
        )

    return ScanResponse(
        bin=ScanBinSummary(
            id=bin_row.id,
            label=bin_row.label,
            category=bin_row.category,
            kitchen_id=bin_row.kitchen_id,
            kitchen_name=kitchen.name,
            weight_kg=float(bin_row.weight_kg),
        ),
        state=bin_row.state,
        action=action,
        message=message,
        context=context,
    )


async def confirm_bin_pickup(ctx: RequestContext, bin_id: UUID) -> PickupResponse:
    # Confirm driver pickup atomically, handle idempotency, and complete the order on the final stop
    async with unit_of_work(ctx, advisory_lock=True):
        # Peek order_id first so all bins in the order can be locked in ascending ID order
        target_order_id = await ctx.session.scalar(
            select(Bin.order_id).where(Bin.id == bin_id)
        )

        order_bins: list[Bin] = []
        bin_row: Bin | None = None
        if target_order_id is not None:
            order_bins = list(
                (
                    await ctx.session.scalars(
                        select(Bin)
                        .where(Bin.order_id == target_order_id)
                        .order_by(Bin.id.asc())
                        .with_for_update()
                    )
                ).all()
            )
            bin_row = next((b for b in order_bins if b.id == bin_id), None)

        if bin_row is None:
            bin_row = await ctx.session.scalar(
                select(Bin).where(Bin.id == bin_id).with_for_update()
            )

        if bin_row is None:
            raise AppError(ErrorCode.BIN_NOT_FOUND, 404, f"Bin {bin_id} not found")

        # Idempotent replay if the bin was already marked IN_TRANSIT
        if bin_row.state == BinState.IN_TRANSIT and bin_row.order_id is not None:
            order = await ctx.session.scalar(
                select(Order).where(Order.id == bin_row.order_id)
            )
            stop = await ctx.session.scalar(
                select(OrderStop).where(
                    OrderStop.order_id == bin_row.order_id,
                    OrderStop.bin_id == bin_row.id,
                )
            )
            remaining = await ctx.session.scalar(
                select(func.count())
                .select_from(OrderStop)
                .where(
                    OrderStop.order_id == bin_row.order_id,
                    OrderStop.picked_up_at.is_(None),
                )
            )
            return PickupResponse(
                bin_id=bin_row.id,
                order_id=bin_row.order_id,
                picked_up=True,
                already_confirmed=True,
                out_of_sequence=bool(stop.out_of_sequence) if stop is not None else False,
                remaining_stops=int(remaining or 0),
                order_status=order.status if order is not None else OrderStatus.IN_TRANSIT,
            )

        # Reject pickup attempts for bins not currently locked for an order
        if bin_row.state != BinState.LOCKED_IN_POOL or bin_row.order_id is None:
            raise AppError(
                ErrorCode.ILLEGAL_STATE_TRANSITION,
                409,
                f"Bin cannot be picked up from state {bin_row.state.value}",
                details={"from": bin_row.state.value, "to": BinState.IN_TRANSIT.value},
            )

        # Ensure all bins of the order are locked in ascending ID order before locking the order row
        if not order_bins or any(b.order_id != bin_row.order_id for b in order_bins):
            order_bins = list(
                (
                    await ctx.session.scalars(
                        select(Bin)
                        .where(Bin.order_id == bin_row.order_id)
                        .order_by(Bin.id.asc())
                        .with_for_update()
                    )
                ).all()
            )
            bin_row = next(b for b in order_bins if b.id == bin_id)

        order = await ctx.session.scalar(
            select(Order).where(Order.id == bin_row.order_id).with_for_update()
        )
        all_stops = list(
            (
                await ctx.session.scalars(
                    select(OrderStop)
                    .where(OrderStop.order_id == order.id)
                    .order_by(OrderStop.sequence_no.asc().nulls_last(), OrderStop.id.asc())
                    .with_for_update()
                )
            ).all()
        )
        current_stop = next(s for s in all_stops if s.bin_id == bin_row.id)

        # Advisory out-of-sequence check against uncollected stops; never blocks pickup
        uncollected_seqs = [
            s.sequence_no
            for s in all_stops
            if s.picked_up_at is None and s.sequence_no is not None
        ]
        if (
            current_stop.sequence_no is not None
            and uncollected_seqs
            and current_stop.sequence_no > min(uncollected_seqs)
        ):
            current_stop.out_of_sequence = True
            telemetry.emit(
                "POSTGRES-TX",
                f"bin {str(bin_row.id)[:8]} picked up out of sequence (stop {current_stop.sequence_no}, expected {min(uncollected_seqs)})",
                level="WARN",
            )

        now_utc = datetime.now(timezone.utc)
        current_stop.picked_up_at = now_utc

        await transition(
            ctx,
            bin_row,
            BinState.IN_TRANSIT,
            Actor.DRIVER_SCAN,
            meta={
                "order_id": str(order.id),
                "stop_no": str(current_stop.sequence_no or 0),
            },
        )

        if order.status in (OrderStatus.POOLED, OrderStatus.ROUTED):
            order.status = OrderStatus.IN_TRANSIT

        remaining_stops = sum(1 for s in all_stops if s.picked_up_at is None)
        ctx.events.add(
            "PICKUP_CONFIRMED",
            {
                "order_id": str(order.id),
                "bin_id": str(bin_row.id),
                "remaining": remaining_stops,
            },
        )
        telemetry.emit(
            "POSTGRES-TX",
            f"bin {str(bin_row.id)[:8]} LOCKED_IN_POOL -> IN_TRANSIT (remaining={remaining_stops})",
        )

        # Complete order, credit kitchen wallets, and reset all bins on the final stop
        if remaining_stops == 0:
            await wallet_service.credit_order_payouts(ctx, order, all_stops)
            order.status = OrderStatus.COMPLETED
            order.completed_at = now_utc
            for locked_bin in order_bins:
                await reset_to_empty(ctx, locked_bin, order.id)
            ctx.events.add("ORDER_COMPLETED", {"order_id": str(order.id)})

        return PickupResponse(
            bin_id=bin_row.id,
            order_id=order.id,
            picked_up=True,
            already_confirmed=False,
            out_of_sequence=current_stop.out_of_sequence,
            remaining_stops=remaining_stops,
            order_status=order.status,
        )
