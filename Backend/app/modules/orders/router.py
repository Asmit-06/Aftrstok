from uuid import UUID

from fastapi import APIRouter, Depends, status

from app.config import Settings, get_settings
from app.core.context import RequestContext
from app.core.db import get_request_context
from app.core.security import rate_limit
from app.modules.orders import service
from app.modules.orders.schemas import (
    CreateOrderRequest,
    OrderDetailResponse,
    OrderRouteResponse,
)

router = APIRouter(prefix="/orders", tags=["Orders"])


@router.post(
    "",
    response_model=OrderDetailResponse,
    status_code=status.HTTP_201_CREATED,
    name="create_order",
    summary="Create a bulk order with atomic spatial pooling and routing",
    description="Locks verified bins via FOR UPDATE SKIP LOCKED, snapshots pricing, and computes the pickup route post-commit.",
    responses={
        404: {"description": "Buyer not found"},
        409: {"description": "Insufficient verified supply"},
        422: {"description": "Validation error"},
        429: {"description": "Rate limited"},
    },
)
async def create_order(
    payload: CreateOrderRequest,
    _: None = Depends(rate_limit("write")),
    ctx: RequestContext = Depends(get_request_context),
    settings: Settings = Depends(get_settings),
) -> OrderDetailResponse:
    return await service.create_order(ctx, payload, settings)


@router.get(
    "/{order_id}",
    response_model=OrderDetailResponse,
    name="get_order",
    summary="Get order details, totals, stop breakdown, and route summary",
    responses={404: {"description": "Order not found"}, 429: {"description": "Rate limited"}},
)
async def get_order(
    order_id: UUID,
    _: None = Depends(rate_limit("default")),
    ctx: RequestContext = Depends(get_request_context),
) -> OrderDetailResponse:
    return await service.get_order(ctx, order_id)


@router.get(
    "/{order_id}/route",
    response_model=OrderRouteResponse,
    name="get_order_route",
    summary="Get ordered pickup stops, GeoJSON LineString, and CO2 estimate",
    responses={404: {"description": "Order or route not found"}, 429: {"description": "Rate limited"}},
)
async def get_order_route(
    order_id: UUID,
    _: None = Depends(rate_limit("default")),
    ctx: RequestContext = Depends(get_request_context),
) -> OrderRouteResponse:
    return await service.get_order_route(ctx, order_id)
