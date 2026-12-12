from uuid import UUID

from fastapi import APIRouter, Depends

from app.config import Settings, get_settings
from app.core.context import RequestContext
from app.core.db import get_request_context
from app.core.security import rate_limit
from app.modules.kitchens import service
from app.modules.kitchens.schemas import KitchenBinsResponse

router = APIRouter(prefix="/kitchens", tags=["Kitchens"])


@router.get(
    "/{kitchen_id}/bins",
    response_model=KitchenBinsResponse,
    name="get_kitchen_bins",
    summary="List bins for a kitchen with signed QR URLs",
    description="Returns the kitchen summary and all its bins ordered by label, with HMAC-signed QR URLs.",
    responses={404: {"description": "Kitchen not found"}, 429: {"description": "Rate limited"}},
)
async def get_kitchen_bins(
    kitchen_id: UUID,
    _: None = Depends(rate_limit("default")),
    ctx: RequestContext = Depends(get_request_context),
    settings: Settings = Depends(get_settings),
) -> KitchenBinsResponse:
    return await service.get_kitchen_bins(ctx, kitchen_id, settings)
