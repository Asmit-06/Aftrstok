from uuid import UUID

from sqlalchemy import select

from app.config import Settings
from app.core.context import RequestContext
from app.core.db import unit_of_work
from app.core.errors import AppError, ErrorCode
from app.core.security import sign_bin_id
from app.models.bin import Bin
from app.models.kitchen import Kitchen
from app.modules.kitchens.schemas import BinOut, KitchenBinsResponse, KitchenSummary


async def get_kitchen_bins(
    ctx: RequestContext,
    kitchen_id: UUID,
    settings: Settings,
) -> KitchenBinsResponse:
    # Read kitchen and its bins inside a read transaction and compute signed QR URLs
    async with unit_of_work(ctx, advisory_lock=False):
        kitchen = await ctx.session.scalar(
            select(Kitchen).where(Kitchen.id == kitchen_id)
        )
        if kitchen is None:
            raise AppError(
                ErrorCode.KITCHEN_NOT_FOUND,
                404,
                f"Kitchen {kitchen_id} not found",
            )

        bins = (
            await ctx.session.scalars(
                select(Bin)
                .where(Bin.kitchen_id == kitchen_id)
                .order_by(Bin.label.asc())
            )
        ).all()

    base_url = settings.public_frontend_url_clean
    bin_items = [
        BinOut(
            id=bin_row.id,
            label=bin_row.label,
            category=bin_row.category,
            state=bin_row.state,
            weight_kg=float(bin_row.weight_kg),
            purity_score=float(bin_row.purity_score) if bin_row.purity_score is not None else None,
            contaminants=[str(item) for item in (bin_row.contaminants or [])],
            grade=bin_row.grade,
            fix_hint=bin_row.fix_hint,
            verdict_source=bin_row.verdict_source,
            order_id=bin_row.order_id,
            qr_url=f"{base_url}/scan/{bin_row.id}?sig={sign_bin_id(bin_row.id, settings.QR_HMAC_SECRET)}",
            updated_at=bin_row.updated_at,
        )
        for bin_row in bins
    ]

    return KitchenBinsResponse(
        kitchen=KitchenSummary(
            id=kitchen.id,
            slug=kitchen.slug,
            name=kitchen.name,
            area=kitchen.area,
            pos_provider=kitchen.pos_provider,
        ),
        bins=bin_items,
    )
