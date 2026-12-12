from sqlalchemy import distinct, func, select

from app.core.context import RequestContext
from app.core.db import unit_of_work
from app.models.bin import Bin
from app.models.enums import BinCategory, BinState
from app.modules.pool.schemas import PoolCategorySummary, PoolSummaryResponse


async def get_pool_summary(ctx: RequestContext) -> PoolSummaryResponse:
    # Always derive live supply from VERIFIED_PURE bins rather than a stored counter
    async with unit_of_work(ctx, advisory_lock=False):
        rows = (
            await ctx.session.execute(
                select(
                    Bin.category,
                    func.sum(Bin.weight_kg).label("available_kg"),
                    func.count(Bin.id).label("bin_count"),
                    func.count(distinct(Bin.kitchen_id)).label("kitchen_count"),
                    func.max(Bin.updated_at).label("updated_at"),
                )
                .where(Bin.state == BinState.VERIFIED_PURE)
                .group_by(Bin.category)
            )
        ).all()

    by_category = {row.category: row for row in rows}
    categories: list[PoolCategorySummary] = []

    for cat in BinCategory:
        row = by_category.get(cat)
        if row is None:
            categories.append(
                PoolCategorySummary(
                    category=cat,
                    available_kg=0.0,
                    bin_count=0,
                    kitchen_count=0,
                    updated_at=None,
                )
            )
        else:
            categories.append(
                PoolCategorySummary(
                    category=cat,
                    available_kg=float(row.available_kg or 0),
                    bin_count=int(row.bin_count or 0),
                    kitchen_count=int(row.kitchen_count or 0),
                    updated_at=row.updated_at,
                )
            )

    return PoolSummaryResponse(categories=categories)
