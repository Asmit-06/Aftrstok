from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from uuid import UUID, uuid4

from sqlalchemy import case, func, select

from app.config import RULES
from app.core.context import RequestContext
from app.core.db import unit_of_work
from app.core.errors import AppError, ErrorCode
from app.core.telemetry import telemetry
from app.models.bin import Bin
from app.models.enums import WalletTxnType
from app.models.kitchen import Kitchen
from app.models.order import Order, OrderStop
from app.models.wallet import WalletTransaction
from app.modules.ledger import service as ledger_service
from app.modules.wallet.schemas import (
    EsgBinProofOut,
    EsgReportResponse,
    LedgerVerifyResponse,
    WalletResponse,
    WalletTransactionOut,
)


def _round_money(value: Decimal) -> Decimal:
    # Round INR amounts consistently using ROUND_HALF_UP
    return value.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


async def credit_order_payouts(
    ctx: RequestContext,
    order: Order,
    order_stops: list[OrderStop],
) -> None:
    # Credit PAYOUT and DISPOSAL_SAVING per stop using snapshotted order rates
    total_payout = Decimal("0.00")
    credited_kitchens: set[UUID] = set()

    for stop in order_stops:
        payout_inr = _round_money(stop.weight_kg * order.kitchen_payout_per_kg)
        saving_inr = _round_money(stop.weight_kg * order.disposal_fee_per_kg)
        total_payout += payout_inr
        credited_kitchens.add(stop.kitchen_id)

        ctx.session.add_all(
            [
                WalletTransaction(
                    id=uuid4(),
                    kitchen_id=stop.kitchen_id,
                    order_id=order.id,
                    bin_id=stop.bin_id,
                    type=WalletTxnType.PAYOUT,
                    amount_inr=payout_inr,
                    kg=stop.weight_kg,
                    note=None,
                ),
                WalletTransaction(
                    id=uuid4(),
                    kitchen_id=stop.kitchen_id,
                    order_id=order.id,
                    bin_id=stop.bin_id,
                    type=WalletTxnType.DISPOSAL_SAVING,
                    amount_inr=saving_inr,
                    kg=stop.weight_kg,
                    note=None,
                ),
            ]
        )

    # Flush so derived balance queries include the new rows within this transaction
    await ctx.session.flush()

    for kitchen_id in sorted(credited_kitchens):
        balance = await ctx.session.scalar(
            select(func.coalesce(func.sum(WalletTransaction.amount_inr), 0)).where(
                WalletTransaction.kitchen_id == kitchen_id,
                WalletTransaction.type == WalletTxnType.PAYOUT,
            )
        )
        ctx.events.add(
            "WALLET_UPDATED",
            {
                "kitchen_id": str(kitchen_id),
                "balance_inr": float(balance or Decimal("0.00")),
            },
        )

    telemetry.emit(
        "WALLET",
        f"credited order {str(order.id)[:8]} total payout Rs.{total_payout:.2f} across {len(order_stops)} bins",
    )


async def _fetch_wallet_aggregates(
    ctx: RequestContext,
    kitchen_id: UUID,
) -> tuple[Decimal, Decimal, Decimal]:
    # Compute balance, disposal savings, and diverted kg strictly from wallet_transactions
    row = (
        await ctx.session.execute(
            select(
                func.coalesce(
                    func.sum(
                        case(
                            (WalletTransaction.type == WalletTxnType.PAYOUT, WalletTransaction.amount_inr),
                            else_=Decimal("0.00"),
                        )
                    ),
                    Decimal("0.00"),
                ).label("balance_inr"),
                func.coalesce(
                    func.sum(
                        case(
                            (WalletTransaction.type == WalletTxnType.DISPOSAL_SAVING, WalletTransaction.amount_inr),
                            else_=Decimal("0.00"),
                        )
                    ),
                    Decimal("0.00"),
                ).label("disposal_fees_saved_inr"),
                func.coalesce(
                    func.sum(
                        case(
                            (WalletTransaction.type == WalletTxnType.PAYOUT, WalletTransaction.kg),
                            else_=Decimal("0.00"),
                        )
                    ),
                    Decimal("0.00"),
                ).label("kg_diverted_total"),
            ).where(WalletTransaction.kitchen_id == kitchen_id)
        )
    ).one()

    return (
        _round_money(Decimal(str(row.balance_inr))),
        _round_money(Decimal(str(row.disposal_fees_saved_inr))),
        Decimal(str(row.kg_diverted_total)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP),
    )


async def get_kitchen_wallet(
    ctx: RequestContext,
    kitchen_id: UUID,
) -> WalletResponse:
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

        balance_inr, savings_inr, kg_total = await _fetch_wallet_aggregates(
            ctx,
            kitchen_id,
        )
        txns = (
            await ctx.session.scalars(
                select(WalletTransaction)
                .where(WalletTransaction.kitchen_id == kitchen_id)
                .order_by(WalletTransaction.created_at.desc(), WalletTransaction.id.desc())
                .limit(20)
            )
        ).all()

    return WalletResponse(
        kitchen_id=kitchen_id,
        balance_inr=float(balance_inr),
        total_earned_inr=float(balance_inr),
        disposal_fees_saved_inr=float(savings_inr),
        kg_diverted_total=float(kg_total),
        transactions=[
            WalletTransactionOut(
                id=t.id,
                order_id=t.order_id,
                bin_id=t.bin_id,
                type=t.type,
                amount_inr=float(t.amount_inr),
                kg=float(t.kg),
                note=t.note,
                created_at=t.created_at,
            )
            for t in txns
        ],
    )


async def get_kitchen_esg_report(
    ctx: RequestContext,
    kitchen_id: UUID,
) -> EsgReportResponse:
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

        balance_inr, savings_inr, kg_total = await _fetch_wallet_aggregates(
            ctx,
            kitchen_id,
        )
        co2_diverted = (kg_total * RULES.diversion_factor_kgco2_per_kg).quantize(
            Decimal("0.01"),
            rounding=ROUND_HALF_UP,
        )

        bins = (
            await ctx.session.scalars(
                select(Bin)
                .where(Bin.kitchen_id == kitchen_id)
                .order_by(Bin.label.asc())
            )
        ).all()

        proofs: list[EsgBinProofOut] = []
        for bin_row in bins:
            valid, entry_count, latest_hash, _ = await ledger_service.verify_bin_chain(
                ctx.session,
                bin_row.id,
            )
            proofs.append(
                EsgBinProofOut(
                    bin_id=bin_row.id,
                    label=bin_row.label,
                    category=bin_row.category,
                    entry_count=entry_count,
                    latest_hash=latest_hash,
                    valid=valid,
                )
            )

    return EsgReportResponse(
        document_label="SAMPLE",
        disclaimer=(
            "SAMPLE DOCUMENT: For demonstration only. CO2 figures are illustrative estimates "
            "and this report is not an official FSSAI or government compliance certificate."
        ),
        generated_at=datetime.now(timezone.utc),
        kitchen_id=kitchen.id,
        kitchen_name=kitchen.name,
        area=kitchen.area,
        kg_diverted_total=float(kg_total),
        total_earned_inr=float(balance_inr),
        disposal_fees_saved_inr=float(savings_inr),
        co2_diverted_kg_estimated=float(co2_diverted),
        bins=proofs,
    )


async def verify_bin_ledger(
    ctx: RequestContext,
    bin_id: UUID,
) -> LedgerVerifyResponse:
    async with unit_of_work(ctx, advisory_lock=False):
        bin_row = await ctx.session.scalar(select(Bin).where(Bin.id == bin_id))
        if bin_row is None:
            raise AppError(ErrorCode.BIN_NOT_FOUND, 404, f"Bin {bin_id} not found")

        valid, entry_count, latest_hash, broken_at_seq = await ledger_service.verify_bin_chain(
            ctx.session,
            bin_id,
        )

    telemetry.emit(
        "LEDGER",
        f"verified bin {str(bin_id)[:8]} valid={valid} entries={entry_count}",
    )

    return LedgerVerifyResponse(
        bin_id=bin_id,
        valid=valid,
        entry_count=entry_count,
        latest_hash=latest_hash,
        broken_at_seq=broken_at_seq,
    )
