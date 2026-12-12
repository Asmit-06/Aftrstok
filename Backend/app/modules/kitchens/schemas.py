from datetime import datetime
from uuid import UUID

from pydantic import BaseModel

from app.models.enums import BinCategory, BinState, VerdictSource


class KitchenSummary(BaseModel):
    # Public kitchen summary fields returned alongside bins
    id: UUID
    slug: str
    name: str
    area: str
    pos_provider: str


class BinOut(BaseModel):
    # Digital twin representation of a kitchen bin with dynamically signed QR URL
    id: UUID
    label: str
    category: BinCategory
    state: BinState
    weight_kg: float
    purity_score: float | None
    contaminants: list[str]
    grade: str | None
    fix_hint: str | None
    verdict_source: VerdictSource | None
    order_id: UUID | None
    qr_url: str
    updated_at: datetime


class KitchenBinsResponse(BaseModel):
    # Response envelope for GET /api/v1/kitchens/{kitchen_id}/bins
    kitchen: KitchenSummary
    bins: list[BinOut]
