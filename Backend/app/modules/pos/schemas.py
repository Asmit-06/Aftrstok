from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import BinCategory, BinState


class PosItem(BaseModel):
    # Single menu item sold in a POS batch
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    item_code: str = Field(..., min_length=1, max_length=60, pattern=r"^[a-z0-9_-]{1,60}$")
    quantity: int = Field(..., ge=1, le=5000)


class PosSyncRequest(BaseModel):
    # Request body for POST /api/v1/pos/sync
    model_config = ConfigDict(
        extra="forbid",
        str_strip_whitespace=True,
        json_schema_extra={
            "example": {
                "kitchen_id": "24c94e50-108e-5057-b06b-13656925e941",
                "items": [
                    {"item_code": "fresh_orange_juice", "quantity": 94},
                    {"item_code": "espresso_coffee", "quantity": 200},
                ],
            }
        },
    )

    kitchen_id: UUID
    items: list[PosItem] = Field(..., min_length=1, max_length=50)


class PosBinUpdatedOut(BaseModel):
    # Bin updated by a POS sync batch
    bin_id: UUID
    category: BinCategory
    added_kg: float
    weight_kg: float
    state: BinState


class PosBinSkippedOut(BaseModel):
    # Bin skipped because it is missing or no longer accepting waste
    bin_id: UUID | None
    category: BinCategory
    state: BinState | None
    reason: str


class PosSyncResponse(BaseModel):
    # Response envelope for POST /api/v1/pos/sync
    kitchen_id: UUID
    replayed: bool
    bins_updated: list[PosBinUpdatedOut]
    skipped: list[PosBinSkippedOut]
    ignored_items: list[str]
