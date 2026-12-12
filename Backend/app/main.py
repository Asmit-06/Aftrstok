import asyncio
from contextlib import asynccontextmanager
import logging

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.routing import APIRoute
from sqlalchemy import text

from app.config import get_settings, mask_secret
from app.core.db import dispose_engine, get_session_factory
from app.core.errors import register_exception_handlers
from app.core.security import SecurityAndLoggingMiddleware
from app.core.telemetry import telemetry
from app.modules.bins.router import router as bins_router
from app.modules.kitchens.router import router as kitchens_router
from app.modules.orders.router import router as orders_router
from app.modules.pool.router import router as pool_router
from app.modules.pos.router import router as pos_router
from app.modules.purity.router import router as purity_router
from app.modules.purity.service import load_sample_manifest
from app.modules.system.router import router as system_router
from app.modules.system.sweeper import run_sweeper_loop
from app.modules.wallet.router import router as wallet_router
from app.ws.router import router as ws_router

logger = logging.getLogger("loopkitchen.main")


def _generate_unique_id(route: APIRoute) -> str:
    # Produce stable OpenAPI operation IDs directly from route handler names
    return route.name


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = get_settings()
    app.state.ready = False

    # Log redacted startup summary without exposing secrets
    logger.info(
        "Starting LoopKitchen env=%s secret=%s gemini=%s",
        settings.APP_ENV,
        mask_secret(settings.QR_HMAC_SECRET),
        mask_secret(settings.GEMINI_API_KEY),
    )

    # Load the allow-listed demo samples into memory so demo reset cannot wipe them
    load_sample_manifest()

    # Verify DB connectivity during warm-up (skip if running pure unit tests without DB)
    try:
        factory = get_session_factory()
        async with factory() as session:
            await session.execute(text("SELECT 1"))
        app.state.ready = True
        telemetry.emit("SYSTEM", "Database connection verified; API ready")
    except Exception as exc:
        logger.warning("Startup DB warm-up check failed: %s", exc)
        app.state.ready = False

    # Start QC_PENDING timeout sweeper in the background
    sweeper_task = asyncio.create_task(run_sweeper_loop(settings))

    try:
        yield
    finally:
        sweeper_task.cancel()
        try:
            await sweeper_task
        except asyncio.CancelledError:
            pass
        await dispose_engine()


def create_app() -> FastAPI:
    # Validate settings at app creation so missing QR_HMAC_SECRET aborts startup
    settings = get_settings()

    app = FastAPI(
        title="LoopKitchen API",
        version="1.0.0",
        description="B2B circular kitchen waste pooling, QR verification, and logistics backend.",
        lifespan=lifespan,
        generate_unique_id_function=_generate_unique_id,
    )

    # Configure strict CORS policy based on APP_ENV and ALLOWED_ORIGINS
    allow_origins = ["*"] if settings.APP_ENV == "dev" else settings.allowed_origins_list
    app.add_middleware(
        CORSMiddleware,
        allow_origins=allow_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "OPTIONS"],
        allow_headers=["Content-Type", "Idempotency-Key", "X-Request-ID"],
        expose_headers=["X-Request-ID", "Retry-After"],
    )
    app.add_middleware(SecurityAndLoggingMiddleware)

    register_exception_handlers(app)

    app.include_router(kitchens_router, prefix="/api/v1")
    app.include_router(bins_router, prefix="/api/v1")
    app.include_router(pos_router, prefix="/api/v1")
    app.include_router(purity_router, prefix="/api/v1")
    app.include_router(pool_router, prefix="/api/v1")
    app.include_router(orders_router, prefix="/api/v1")
    app.include_router(wallet_router, prefix="/api/v1")
    app.include_router(system_router, prefix="/api/v1")
    app.include_router(ws_router, prefix="/api/v1")

    return app


app = create_app()
