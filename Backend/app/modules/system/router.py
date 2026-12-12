from fastapi import APIRouter, Depends, Request

from app.config import Settings, get_settings
from app.core.context import RequestContext
from app.core.db import get_request_context
from app.core.security import rate_limit
from app.modules.system import service
from app.modules.system.service import HealthResponse, ResetDemoResponse

router = APIRouter(prefix="/system", tags=["System"])


@router.get(
    "/health",
    response_model=HealthResponse,
    name="get_system_health",
    summary="Check API, database, AI breaker, and routing readiness",
)
async def get_system_health(
    request: Request,
    _: None = Depends(rate_limit("health")),
    ctx: RequestContext = Depends(get_request_context),
    settings: Settings = Depends(get_settings),
) -> HealthResponse:
    is_ready = bool(getattr(request.app.state, "ready", False))
    return await service.get_health(ctx, settings, is_ready=is_ready)


@router.post(
    "/reset-demo",
    response_model=ResetDemoResponse,
    name="reset_demo",
    summary="Restore the seeded demo state atomically",
    description="Acquires an exclusive advisory lock, wipes transactional rows, and restores seed kitchens, buyers, and bins.",
    responses={
        403: {"description": "Demo reset disabled"},
        429: {"description": "Rate limited"},
    },
)
async def reset_demo(
    _: None = Depends(rate_limit("reset")),
    ctx: RequestContext = Depends(get_request_context),
    settings: Settings = Depends(get_settings),
) -> ResetDemoResponse:
    return await service.reset_demo(ctx, settings)
