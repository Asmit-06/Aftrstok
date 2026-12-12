from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import Request
from sqlalchemy import MetaData, text
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)
from sqlalchemy.orm import DeclarativeBase

from app.config import ADVISORY_KEY, get_settings
from app.core.context import RequestContext
from app.core.hub import hub

# Explicit naming convention so Alembic generates deterministic constraint names
NAMING_CONVENTION = {
    "ix": "ix_%(column_0_label)s",
    "uq": "uq_%(table_name)s_%(column_0_name)s",
    "ck": "ck_%(table_name)s_%(constraint_name)s",
    "fk": "fk_%(table_name)s_%(column_0_name)s_%(referred_table_name)s",
    "pk": "pk_%(table_name)s",
}


class Base(DeclarativeBase):
    # Shared declarative base with consistent constraint naming
    metadata = MetaData(naming_convention=NAMING_CONVENTION)


_engine: AsyncEngine | None = None
_session_factory: async_sessionmaker[AsyncSession] | None = None


def get_engine() -> AsyncEngine:
    # Lazily initialize the single async engine with pool health checks
    global _engine
    if _engine is None:
        settings = get_settings()
        connect_args: dict[str, object] = {}
        # Disable asyncpg prepared-statement cache when connecting via transaction poolers
        if any(token in settings.DATABASE_URL for token in ("pooler", "pgbouncer", ":6543")):
            connect_args["statement_cache_size"] = 0
        _engine = create_async_engine(
            settings.DATABASE_URL,
            pool_pre_ping=True,
            connect_args=connect_args,
            future=True,
        )
    return _engine


def get_session_factory() -> async_sessionmaker[AsyncSession]:
    # Always keep expire_on_commit=False so async attributes remain readable after commit
    global _session_factory
    if _session_factory is None:
        _session_factory = async_sessionmaker(
            bind=get_engine(),
            class_=AsyncSession,
            expire_on_commit=False,
        )
    return _session_factory


async def dispose_engine() -> None:
    # Close connection pool cleanly during application shutdown
    global _engine, _session_factory
    if _engine is not None:
        await _engine.dispose()
        _engine = None
        _session_factory = None


@asynccontextmanager
async def unit_of_work(
    ctx: RequestContext,
    *,
    advisory_lock: bool = True,
) -> AsyncIterator[AsyncSession]:
    # Run a single DB transaction, acquire shared advisory lock first, and flush events only after COMMIT
    try:
        async with ctx.session.begin():
            if advisory_lock:
                # Shared lock allows concurrent writers while serializing against exclusive demo reset
                await ctx.session.execute(
                    text("SELECT pg_advisory_xact_lock_shared(:key)"),
                    {"key": ADVISORY_KEY},
                )
            yield ctx.session
    except Exception:
        # Discard queued events if the transaction rolled back
        ctx.events.clear()
        raise

    # Reached only after COMMIT succeeds
    await ctx.events.flush(hub)


async def get_request_context(request: Request) -> AsyncIterator[RequestContext]:
    # FastAPI dependency providing one RequestContext per HTTP request
    factory = get_session_factory()
    request_id = getattr(request.state, "request_id", "")
    async with factory() as session:
        yield RequestContext(session=session, request_id=request_id)
