from datetime import datetime
from decimal import Decimal
from typing import Any
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import BinCategory, OrderStatus, RouteSource


class CreateOrderRequest(BaseModel):
    # Strict request body for POST /api/v1/orders
    model_config = ConfigDict(
        extra="forbid",
        str_strip_whitespace=True,
        json_schema_extra={
            "example": {
                "buyer_id": "1b307bc6-4056-5c66-a14f-5dc1691f4d09",
                "category": "CITRUS_PEEL",
                "required_kg": 50.0,
            }
        },
    )

    buyer_id: UUID
    category: BinCategory
    required_kg: Decimal = Field(..., gt=0, le=500, allow_inf_nan=False)


class OrderHeaderOut(BaseModel):
    id: UUID
    buyer_id: UUID
    category: BinCategory
    required_kg: float
    pooled_kg: float
    bin_count: int
    status: OrderStatus
    created_at: datetime
    routed_at: datetime | None
    completed_at: datetime | None = None


class OrderTotalsOut(BaseModel):
    buyer_price_per_kg: float
    kitchen_payout_per_kg: float
    buyer_total_inr: float
    kitchen_payout_total_inr: float
    platform_margin_inr: float


class OrderStopOut(BaseModel):
    stop_no: int | None
    bin_id: UUID
    kitchen_id: UUID
    kitchen_name: str
    weight_kg: float
    payout_inr: float
    picked_up_at: datetime | None = None
    out_of_sequence: bool = False


class OrderRouteSummaryOut(BaseModel):
    source: RouteSource
    distance_km: float
    duration_min: float
    co2_saved_kg_estimated: float
    geometry: dict[str, Any]


class EngineTelemetryOut(BaseModel):
    bins_considered: int
    bins_locked: int
    radius_km: float
    lock_ms: int


class OrderDetailResponse(BaseModel):
    # Returned by POST /orders (201) and GET /orders/{order_id} (200)
    order: OrderHeaderOut
    totals: OrderTotalsOut
    breakdown: list[OrderStopOut]
    route: OrderRouteSummaryOut | None
    engine_telemetry: EngineTelemetryOut


class RouteStopOut(BaseModel):
    sequence_no: int | None
    kitchen_id: UUID
    kitchen_name: str
    bin_id: UUID
    weight_kg: float
    lat: float
    lng: float
    picked_up_at: datetime | None


class OrderRouteResponse(BaseModel):
    # Returned by GET /orders/{order_id}/route
    order_id: UUID
    source: RouteSource
    distance_km: float
    duration_min: float
    co2_saved_kg_estimated: float
    geometry: dict[str, Any]
    stops: list[RouteStopOut]
