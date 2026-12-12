import asyncio
from datetime import datetime, timedelta, timezone
import logging

from sqlalchemy import select

from app.config import Settings
from app.core.context import RequestContext
from app.core.db import get_session_factory, unit_of_work
from app.core.telemetry import telemetry
from app.models.bin import Bin
from app.models.enums import Actor, BinState
from app.modules.bins.state_machine import transition

logger = logging.getLogger("loopkitchen.sweeper")

SWEEP_INTERVAL_SECONDS = 10.0


async def sweep_stuck_qc_bins(settings: Settings) -> int:
    # Revert any QC_PENDING bins stuck longer than QC_PENDING_TIMEOUT_SECONDS
    factory = get_session_factory()
    cutoff = datetime.now(timezone.utc) - timedelta(
        seconds=settings.QC_PENDING_TIMEOUT_SECONDS
    )
    reverted_count = 0

    async with factory() as session:
        ctx = RequestContext(session=session, request_id="sweeper")
        async with unit_of_work(ctx, advisory_lock=True):
            stuck_bins = (
                await ctx.session.scalars(
                    select(Bin)
                    .where(
                        Bin.state == BinState.QC_PENDING,
                        Bin.qc_started_at < cutoff,
                    )
                    .order_by(Bin.id.asc())
                    .with_for_update(skip_locked=True)
                )
            ).all()

            for bin_row in stuck_bins:
                target_state = bin_row.qc_prev_state or BinState.FILLING
                await transition(
                    ctx,
                    bin_row,
                    target_state,
                    Actor.SYSTEM,
                    meta={"reason": "qc_timeout"},
                )
                reverted_count += 1
                telemetry.emit(
                    "SWEEPER",
                    f"reverted stuck bin {str(bin_row.id)[:8]} to {target_state.value}",
                    level="WARN",
                )

    return reverted_count


async def run_sweeper_loop(
    settings: Settings,
    interval_seconds: float = SWEEP_INTERVAL_SECONDS,
) -> None:
    # Periodic background loop started in FastAPI lifespan and cancelled on shutdown
    while True:
        try:
            await asyncio.sleep(interval_seconds)
            await sweep_stuck_qc_bins(settings)
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            logger.warning("Sweeper tick failed: %s", exc)
