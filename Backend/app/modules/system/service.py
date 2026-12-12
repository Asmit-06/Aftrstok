import time

from pydantic import BaseModel
from sqlalchemy import text

from app.config import ADVISORY_KEY, Settings
from app.core.context import RequestContext
from app.core.db import unit_of_work
from app.core.errors import AppError, ErrorCode
from app.core.resilience import ai_breaker
from app.core.telemetry import telemetry
from app.modules.system.seed import restore_seed_state


class HealthResponse(BaseModel):
    # Operational readiness payload checked during warm-up and monitoring
    status: str
    db: str
    ai: str
    routing: str
    reset_enabled: bool


class ResetDemoResponse(BaseModel):
    # Response returned by POST /api/v1/system/reset-demo
    reset: bool
    duration_ms: int


async def get_health(
    ctx: RequestContext,
    settings: Settings,
    *,
    is_ready: bool,
) -> HealthResponse:
    db_status = "ok"
    try:
        await ctx.session.execute(text("SELECT 1"))
    except Exception:
        db_status = "error"

    if settings.FORCE_AI_FALLBACK or not settings.GEMINI_API_KEY:
        ai_status = "forced_fallback"
    else:
        ai_status = ai_breaker.state.value

    routing_status = "fallback" if settings.FORCE_OSRM_FALLBACK else "osrm"
    overall_status = "ready" if (is_ready and db_status == "ok") else "warming_up"

    return HealthResponse(
        status=overall_status,
        db=db_status,
        ai=ai_status,
        routing=routing_status,
        reset_enabled=settings.RESET_ENABLED,
    )


async def reset_demo(
    ctx: RequestContext,
    settings: Settings,
) -> ResetDemoResponse:
    # Reject reset immediately if disabled via configuration
    if not settings.RESET_ENABLED:
        raise AppError(
            ErrorCode.RESET_DISABLED,
            403,
            "Demo reset is disabled in this environment",
        )

    started = time.perf_counter()

    # Acquire exclusive advisory lock so reset serializes cleanly behind in-flight writes
    async with unit_of_work(ctx, advisory_lock=False):
        await ctx.session.execute(text("SET LOCAL lock_timeout = '5s'"))
        await ctx.session.execute(
            text("SELECT pg_advisory_xact_lock(:key)"),
            {"key": ADVISORY_KEY},
        )
        await restore_seed_state(ctx.session)
        ctx.events.add("DEMO_RESET", {})

    duration_ms = round((time.perf_counter() - started) * 1000)
    telemetry.emit("SYSTEM", f"demo reset completed ({duration_ms} ms)", duration_ms=duration_ms)
    return ResetDemoResponse(reset=True, duration_ms=duration_ms)
