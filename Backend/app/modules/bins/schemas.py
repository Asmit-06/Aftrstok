from enum import Enum
from typing import Any
from uuid import UUID

from pydantic import BaseModel, ConfigDict

from app.models.enums import BinCategory, BinState, OrderStatus


class ScanAction(str, Enum):
    # UI action directives returned by GET /api/v1/scan/{bin_id}
    NONE = "NONE"
    UPLOAD_PHOTO = "UPLOAD_PHOTO"
    WAIT = "WAIT"
    VIEW_STATUS = "VIEW_STATUS"
    CONFIRM_PICKUP = "CONFIRM_PICKUP"


class ScanBinSummary(BaseModel):
    # Compact bin metadata shown on the mobile QR scan view
    id: UUID
    label: str
    category: BinCategory
    kitchen_id: UUID
    kitchen_name: str
    weight_kg: float


class ScanResponse(BaseModel):
    # State-aware decision payload for GET /api/v1/scan/{bin_id}
    model_config = ConfigDict(
        json_schema_extra={
            "example": {
                "bin": {
                    "id": "7f3a1b2c-0000-0000-0000-000000000000",
                    "label": "Bin #01",
                    "category": "CITRUS_PEEL",
                    "kitchen_id": "24c94e50-108e-5057-b06b-13656925e941",
                    "kitchen_name": "FreshPressery Cafe",
                    "weight_kg": 15.04,
                },
                "state": "FILLING",
                "action": "UPLOAD_PHOTO",
                "message": "Ready for purity check. Upload a photo of the bin.",
                "context": {"predicted_kg": 15.04},
            }
        }
    )

    bin: ScanBinSummary
    state: BinState
    action: ScanAction
    message: str
    context: dict[str, Any]


class PickupResponse(BaseModel):
    # Response returned by POST /api/v1/scan/{bin_id}/pickup
    model_config = ConfigDict(
        json_schema_extra={
            "example": {
                "bin_id": "7f3a1b2c-0000-0000-0000-000000000000",
                "order_id": "9c8d7e6f-0000-0000-0000-000000000000",
                "picked_up": True,
                "already_confirmed": False,
                "out_of_sequence": False,
                "remaining_stops": 3,
                "order_status": "IN_TRANSIT",
            }
        }
    )

    bin_id: UUID
    order_id: UUID
    picked_up: bool
    already_confirmed: bool
    out_of_sequence: bool
    remaining_stops: int
    order_status: OrderStatus
