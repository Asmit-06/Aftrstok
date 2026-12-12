from uuid import UUID

from fastapi import APIRouter, Depends

from app.core.context import RequestContext
from app.core.db import get_request_context
from app.core.security import rate_limit
from app.modules.wallet import service
from app.modules.wallet.schemas import (
    EsgReportResponse,
    LedgerVerifyResponse,
    WalletResponse,
)

router = APIRouter(tags=["Ledger & Wallet"])


@router.get(
    "/kitchens/{kitchen_id}/wallet",
    response_model=WalletResponse,
    name="get_kitchen_wallet",
    summary="Get derived wallet balance, savings, and recent transactions for a kitchen",
    responses={404: {"description": "Kitchen not found"}, 429: {"description": "Rate limited"}},
)
async def get_kitchen_wallet(
    kitchen_id: UUID,
    _: None = Depends(rate_limit("default")),
    ctx: RequestContext = Depends(get_request_context),
) -> WalletResponse:
    return await service.get_kitchen_wallet(ctx, kitchen_id)


@router.get(
    "/kitchens/{kitchen_id}/esg-report",
    response_model=EsgReportResponse,
    name="get_kitchen_esg_report",
    summary="Get sample ESG compliance report data and per-bin ledger proofs",
    responses={404: {"description": "Kitchen not found"}, 429: {"description": "Rate limited"}},
)
async def get_kitchen_esg_report(
    kitchen_id: UUID,
    _: None = Depends(rate_limit("default")),
    ctx: RequestContext = Depends(get_request_context),
) -> EsgReportResponse:
    return await service.get_kitchen_esg_report(ctx, kitchen_id)


@router.get(
    "/bins/{bin_id}/ledger/verify",
    response_model=LedgerVerifyResponse,
    name="verify_bin_ledger",
    summary="Verify a bin's SHA-256 hash-chained audit ledger",
    responses={404: {"description": "Bin not found"}, 429: {"description": "Rate limited"}},
)
async def verify_bin_ledger(
    bin_id: UUID,
    _: None = Depends(rate_limit("default")),
    ctx: RequestContext = Depends(get_request_context),
) -> LedgerVerifyResponse:
    return await service.verify_bin_ledger(ctx, bin_id)
