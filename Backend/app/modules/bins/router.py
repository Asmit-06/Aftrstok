from uuid import UUID

from fastapi import APIRouter, Depends

from app.core.context import RequestContext
from app.core.db import get_request_context
from app.core.security import rate_limit, require_valid_qr_sig
from app.modules.bins import service
from app.modules.bins.schemas import PickupResponse, ScanResponse

router = APIRouter(prefix="/scan", tags=["Bins & Scan"])


@router.get(
    "/{bin_id}",
    response_model=ScanResponse,
    name="scan_bin",
    summary="Inspect a bin via its signed QR link",
    description="Validates the HMAC signature before DB lookup and returns the state-driven UI action.",
    responses={
        403: {"description": "Invalid or missing QR signature"},
        404: {"description": "Bin not found"},
        429: {"description": "Rate limited"},
    },
)
async def scan_bin(
    bin_id: UUID = Depends(require_valid_qr_sig),
    _: None = Depends(rate_limit("default")),
    ctx: RequestContext = Depends(get_request_context),
) -> ScanResponse:
    return await service.scan_bin(ctx, bin_id)


@router.post(
    "/{bin_id}/pickup",
    response_model=PickupResponse,
    name="confirm_bin_pickup",
    summary="Confirm driver pickup for a locked bin",
    description="Transitions LOCKED_IN_POOL -> IN_TRANSIT idempotently and completes the order on the final stop.",
    responses={
        403: {"description": "Invalid or missing QR signature"},
        404: {"description": "Bin not found"},
        409: {"description": "Illegal bin state transition"},
        429: {"description": "Rate limited"},
    },
)
async def confirm_bin_pickup(
    bin_id: UUID = Depends(require_valid_qr_sig),
    _: None = Depends(rate_limit("default")),
    ctx: RequestContext = Depends(get_request_context),
) -> PickupResponse:
    return await service.confirm_bin_pickup(ctx, bin_id)
