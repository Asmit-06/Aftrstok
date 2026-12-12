from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
import time
from uuid import UUID, uuid4

from sqlalchemy import func, select

from app.config import RULES, Settings
from app.core.context import RequestContext
from app.core.db import unit_of_work
from app.core.errors import AppError, ErrorCode
from app.core.geo import GeoWaypoint
from app.core.telemetry import telemetry
from app.models.bin import Bin
from app.models.buyer import Buyer
from app.models.enums import Actor, BinState, OrderStatus
from app.models.kitchen import Kitchen
from app.models.order import Order, OrderRoute, OrderStop
from app.modules.bins.state_machine import transition
from app.modules.orders.pooling import select_bins
from app.modules.orders.schemas import (
    CreateOrderRequest,
    EngineTelemetryOut,
    OrderDetailResponse,
    OrderHeaderOut,
    OrderRouteResponse,
    OrderRouteSummaryOut,
    OrderStopOut,
    OrderTotalsOut,
    RouteStopOut,
)
from app.modules.routing import service as routing_service


def _round_money(value: Decimal) -> Decimal:
    return value.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


async def create_order(
    ctx: RequestContext,
    payload: CreateOrderRequest,
    settings: Settings,
) -> OrderDetailResponse:
    # Step 1 (tx1): lock eligible VERIFIED_PURE bins atomically, snapshot prices, status=POOLED
    waypoints: list[GeoWaypoint] = []
    buyer_lat = 0.0
    buyer_lng = 0.0
    order_id = uuid4()
    pooled_kg = Decimal("0.00")
    kitchen_names_by_id: dict[UUID, str] = {}

    async with unit_of_work(ctx, advisory_lock=True):
        t0 = time.perf_counter()

        buyer = await ctx.session.scalar(
            select(Buyer).where(Buyer.id == payload.buyer_id)
        )
        if buyer is None:
            raise AppError(
                ErrorCode.BUYER_NOT_FOUND,
                404,
                f"Buyer {payload.buyer_id} not found",
            )
        buyer_lat = buyer.lat
        buyer_lng = buyer.lng

        # Lock candidate bins ordered by Bin.id ASC with SKIP LOCKED to avoid blocking racing buyers
        candidate_rows = list(
            (
                await ctx.session.execute(
                    select(Bin, Kitchen)
                    .join(Kitchen, Kitchen.id == Bin.kitchen_id)
                    .where(
                        Bin.state == BinState.VERIFIED_PURE,
                        Bin.category == payload.category,
                    )
                    .order_by(Bin.id.asc())
                    .with_for_update(of=Bin, skip_locked=True)
                )
            ).all()
        )
        candidates = [(row[0], row[1]) for row in candidate_rows]

        pooling_res = select_bins(
            candidates,
            buyer.lat,
            buyer.lng,
            payload.required_kg,
        )
        if not pooling_res.sufficient:
            raise AppError(
                ErrorCode.INSUFFICIENT_SUPPLY,
                409,
                f"Only {float(pooling_res.available_kg)} kg available",
                details={
                    "available_kg": float(pooling_res.available_kg),
                    "shortfall_kg": float(pooling_res.shortfall_kg),
                },
            )

        pooled_kg = pooling_res.pooled_kg
        price = RULES.prices[payload.category.value]
        buyer_total_inr = _round_money(pooled_kg * price.buyer)
        kitchen_payout_total_inr = _round_money(pooled_kg * price.kitchen_payout)
        lock_ms = round((time.perf_counter() - t0) * 1000)

        telemetry_payload = {
            "bins_considered": pooling_res.bins_considered,
            "bins_locked": pooling_res.bins_locked,
            "radius_km": pooling_res.radius_km,
            "lock_ms": lock_ms,
        }

        order = Order(
            id=order_id,
            buyer_id=buyer.id,
            category=payload.category,
            required_kg=payload.required_kg.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP),
            pooled_kg=pooled_kg,
            bin_count=pooling_res.bins_locked,
            status=OrderStatus.POOLED,
            buyer_price_per_kg=price.buyer,
            kitchen_payout_per_kg=price.kitchen_payout,
            disposal_fee_per_kg=price.disposal_fee_saved,
            buyer_total_inr=buyer_total_inr,
            kitchen_payout_total_inr=kitchen_payout_total_inr,
            telemetry=telemetry_payload,
        )
        ctx.session.add(order)
        await ctx.session.flush()

        # Lock selected bins in ascending bin_id order via state_machine.transition()
        selected_sorted = sorted(pooling_res.selected, key=lambda c: c.bin_row.id)
        for cand in selected_sorted:
            b = cand.bin_row
            k = cand.kitchen
            kitchen_names_by_id[k.id] = k.name
            await transition(
                ctx,
                b,
                BinState.LOCKED_IN_POOL,
                Actor.BUYER_ORDER,
                meta={
                    "order_id": str(order.id),
                    "locked_weight_kg": f"{b.weight_kg:.2f}",
                },
                updates={
                    "order_id": order.id,
                    "locked_weight_kg": b.weight_kg,
                },
            )
            stop_id = uuid4()
            ctx.session.add(
                OrderStop(
                    id=stop_id,
                    order_id=order.id,
                    bin_id=b.id,
                    kitchen_id=k.id,
                    weight_kg=b.weight_kg,
                    sequence_no=None,
                    out_of_sequence=False,
                )
            )
            waypoints.append(GeoWaypoint(stop_id=stop_id, lat=k.lat, lng=k.lng))

        await ctx.session.flush()
        remaining_pool_kg = await ctx.session.scalar(
            select(func.coalesce(func.sum(Bin.weight_kg), 0)).where(
                Bin.state == BinState.VERIFIED_PURE,
                Bin.category == payload.category,
            )
        )

        ctx.events.add(
            "ORDER_CREATED",
            {
                "order_id": str(order.id),
                "kg": float(pooled_kg),
                "bin_count": pooling_res.bins_locked,
            },
        )
        ctx.events.add(
            "POOL_UPDATED",
            {
                "category": payload.category.value,
                "available_kg": float(remaining_pool_kg or Decimal("0.00")),
            },
        )

        telemetry.emit(
            "POSTGRES-TX",
            f"locked {pooling_res.bins_locked} bins ({float(pooled_kg)} kg) FOR UPDATE SKIP LOCKED",
            duration_ms=lock_ms,
        )
        telemetry.emit(
            "POOLING",
            f"order {str(order.id)[:8]} pooled {pooling_res.bins_locked}/{pooling_res.bins_considered} bins within {pooling_res.radius_km} km",
        )

    # Step 2 (no DB transaction open): compute route via OSRM or local fallback
    route_plan = await routing_service.compute_route(
        waypoints,
        buyer_lat,
        buyer_lng,
        pooled_kg,
        settings,
    )
    seq_by_stop_id = {
        wp.stop_id: idx
        for idx, wp in enumerate(route_plan.ordered_stops, start=1)
    }

    # Step 3 (tx2): persist OrderRoute, assign stop sequence_no, and mark order ROUTED
    async with unit_of_work(ctx, advisory_lock=True):
        ctx.session.expire_all()
        order = await ctx.session.scalar(
            select(Order).where(Order.id == order_id).with_for_update()
        )
        if order is None:
            raise AppError(
                ErrorCode.ORDER_NOT_FOUND,
                404,
                f"Order {order_id} was removed before routing completed",
            )

        stops = list(
            (
                await ctx.session.scalars(
                    select(OrderStop)
                    .where(OrderStop.order_id == order_id)
                    .with_for_update()
                )
            ).all()
        )
        for stop in stops:
            stop.sequence_no = seq_by_stop_id.get(stop.id)

        now_utc = datetime.now(timezone.utc)
        order.status = OrderStatus.ROUTED
        order.routed_at = now_utc

        order_route = OrderRoute(
            order_id=order.id,
            source=route_plan.source,
            distance_km=route_plan.distance_km,
            duration_min=route_plan.duration_min,
            geometry=route_plan.geometry,
            diversion_co2_kg=route_plan.diversion_co2_kg,
            transport_co2_kg=route_plan.transport_co2_kg,
            co2_saved_kg_estimated=route_plan.co2_saved_kg_estimated,
        )
        ctx.session.add(order_route)

        ctx.events.add(
            "ORDER_ROUTED",
            {
                "order_id": str(order.id),
                "distance_km": float(route_plan.distance_km),
                "source": route_plan.source.value,
            },
        )

    return _build_order_detail_response(
        order=order,
        stops=stops,
        kitchen_names=kitchen_names_by_id,
        route=order_route,
    )


def _build_order_detail_response(
    *,
    order: Order,
    stops: list[OrderStop],
    kitchen_names: dict[UUID, str],
    route: OrderRoute | None,
) -> OrderDetailResponse:
    sorted_stops = sorted(
        stops,
        key=lambda s: (s.sequence_no if s.sequence_no is not None else 999999, str(s.id)),
    )
    margin = _round_money(order.buyer_total_inr - order.kitchen_payout_total_inr)
    t = order.telemetry or {}

    return OrderDetailResponse(
        order=OrderHeaderOut(
            id=order.id,
            buyer_id=order.buyer_id,
            category=order.category,
            required_kg=float(order.required_kg),
            pooled_kg=float(order.pooled_kg),
            bin_count=order.bin_count,
            status=order.status,
            created_at=order.created_at,
            routed_at=order.routed_at,
            completed_at=order.completed_at,
        ),
        totals=OrderTotalsOut(
            buyer_price_per_kg=float(order.buyer_price_per_kg),
            kitchen_payout_per_kg=float(order.kitchen_payout_per_kg),
            buyer_total_inr=float(order.buyer_total_inr),
            kitchen_payout_total_inr=float(order.kitchen_payout_total_inr),
            platform_margin_inr=float(margin),
        ),
        breakdown=[
            OrderStopOut(
                stop_no=stop.sequence_no,
                bin_id=stop.bin_id,
                kitchen_id=stop.kitchen_id,
                kitchen_name=kitchen_names.get(stop.kitchen_id, ""),
                weight_kg=float(stop.weight_kg),
                payout_inr=float(_round_money(stop.weight_kg * order.kitchen_payout_per_kg)),
                picked_up_at=stop.picked_up_at,
                out_of_sequence=stop.out_of_sequence,
            )
            for stop in sorted_stops
        ],
        route=OrderRouteSummaryOut(
            source=route.source,
            distance_km=float(route.distance_km),
            duration_min=float(route.duration_min),
            co2_saved_kg_estimated=float(route.co2_saved_kg_estimated),
            geometry=route.geometry,
        )
        if route is not None
        else None,
        engine_telemetry=EngineTelemetryOut(
            bins_considered=int(t.get("bins_considered", len(stops))),
            bins_locked=int(t.get("bins_locked", len(stops))),
            radius_km=float(t.get("radius_km", 0.0)),
            lock_ms=int(t.get("lock_ms", 0)),
        ),
    )


async def get_order(ctx: RequestContext, order_id: UUID) -> OrderDetailResponse:
    async with unit_of_work(ctx, advisory_lock=False):
        order = await ctx.session.scalar(select(Order).where(Order.id == order_id))
        if order is None:
            raise AppError(
                ErrorCode.ORDER_NOT_FOUND,
                404,
                f"Order {order_id} not found",
            )

        stop_rows = (
            await ctx.session.execute(
                select(OrderStop, Kitchen.name)
                .join(Kitchen, Kitchen.id == OrderStop.kitchen_id)
                .where(OrderStop.order_id == order_id)
                .order_by(OrderStop.sequence_no.asc().nulls_last(), OrderStop.id.asc())
            )
        ).all()
        stops = [row[0] for row in stop_rows]
        kitchen_names = {row[0].kitchen_id: row[1] for row in stop_rows}
        route = await ctx.session.scalar(
            select(OrderRoute).where(OrderRoute.order_id == order_id)
        )

    return _build_order_detail_response(
        order=order,
        stops=stops,
        kitchen_names=kitchen_names,
        route=route,
    )


async def get_order_route(ctx: RequestContext, order_id: UUID) -> OrderRouteResponse:
    async with unit_of_work(ctx, advisory_lock=False):
        order = await ctx.session.scalar(select(Order).where(Order.id == order_id))
        if order is None:
            raise AppError(
                ErrorCode.ORDER_NOT_FOUND,
                404,
                f"Order {order_id} not found",
            )

        route = await ctx.session.scalar(
            select(OrderRoute).where(OrderRoute.order_id == order_id)
        )
        if route is None:
            raise AppError(
                ErrorCode.ORDER_NOT_FOUND,
                404,
                f"Route for order {order_id} not found",
            )

        stop_rows = (
            await ctx.session.execute(
                select(OrderStop, Kitchen)
                .join(Kitchen, Kitchen.id == OrderStop.kitchen_id)
                .where(OrderStop.order_id == order_id)
                .order_by(OrderStop.sequence_no.asc().nulls_last(), OrderStop.id.asc())
            )
        ).all()

    return OrderRouteResponse(
        order_id=order_id,
        source=route.source,
        distance_km=float(route.distance_km),
        duration_min=float(route.duration_min),
        co2_saved_kg_estimated=float(route.co2_saved_kg_estimated),
        geometry=route.geometry,
        stops=[
            RouteStopOut(
                sequence_no=stop.sequence_no,
                kitchen_id=stop.kitchen_id,
                kitchen_name=kitchen.name,
                bin_id=stop.bin_id,
                weight_kg=float(stop.weight_kg),
                lat=kitchen.lat,
                lng=kitchen.lng,
                picked_up_at=stop.picked_up_at,
            )
            for stop, kitchen in stop_rows
        ],
    )
