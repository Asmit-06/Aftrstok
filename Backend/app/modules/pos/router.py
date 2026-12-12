from fastapi import APIRouter, Depends, Header

from app.core.context import RequestContext
from app.core.db import get_request_context
from app.core.security import rate_limit
from app.modules.pos import service
from app.modules.pos.schemas import PosSyncRequest, PosSyncResponse

router = APIRouter(prefix="/pos", tags=["POS"])


@router.post(
    "/sync",
    response_model=PosSyncResponse,
    name="sync_pos_sales",
    summary="Convert POS menu sales into predicted bin weights",
    description="Applies BOM waste ratios to sold items, updates accepting bins atomically, and enforces Idempotency-Key.",
    responses={
        400: {"description": "Missing Idempotency-Key header"},
        404: {"description": "Kitchen not found"},
        422: {"description": "Validation error or Idempotency-Key reused with different payload"},
        429: {"description": "Rate limited"},
    },
)
async def sync_pos_sales(
    payload: PosSyncRequest,
    idempotency_key: str | None = Header(default=None, alias="Idempotency-Key"),
    _: None = Depends(rate_limit("write")),
    ctx: RequestContext = Depends(get_request_context),
) -> PosSyncResponse:
    return await service.sync_pos_sales(ctx, payload, idempotency_key)
