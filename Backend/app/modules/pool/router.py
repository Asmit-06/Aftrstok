from fastapi import APIRouter, Depends

from app.core.context import RequestContext
from app.core.db import get_request_context
from app.core.security import rate_limit
from app.modules.pool import service
from app.modules.pool.schemas import PoolSummaryResponse

router = APIRouter(prefix="/pool", tags=["Pool"])


@router.get(
    "/summary",
    response_model=PoolSummaryResponse,
    name="get_pool_summary",
    summary="Get live verified supply pool across all waste categories",
    description="Computes verified weight, bin counts, and kitchen counts directly from VERIFIED_PURE bins.",
)
async def get_pool_summary(
    _: None = Depends(rate_limit("default")),
    ctx: RequestContext = Depends(get_request_context),
) -> PoolSummaryResponse:
    return await service.get_pool_summary(ctx)
