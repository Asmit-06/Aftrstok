from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, UploadFile

from app.config import Settings, get_settings
from app.core.context import RequestContext
from app.core.db import get_request_context
from app.core.security import rate_limit, require_valid_qr_sig
from app.modules.purity import service
from app.modules.purity.schemas import VerifyResponse

router = APIRouter(prefix="/scan", tags=["Bins & Scan"])


@router.post(
    "/{bin_id}/verify",
    response_model=VerifyResponse,
    name="verify_bin_purity",
    summary="Run AI purity check on a bin photo or demo sample",
    description="Validates HMAC and image bytes, transitions bin to QC_PENDING, runs Gemini outside DB locks, and persists the verdict.",
    responses={
        403: {"description": "Invalid or missing QR signature"},
        404: {"description": "Bin not found"},
        409: {"description": "Illegal bin state, stale verification, or category mismatch"},
        413: {"description": "Uploaded image exceeds size cap"},
        415: {"description": "Unsupported image type"},
        422: {"description": "Validation error"},
        429: {"description": "Rate limited"},
        503: {"description": "AI unavailable and no fallback cache hit"},
    },
)
async def verify_bin_purity(
    bin_id: UUID = Depends(require_valid_qr_sig),
    _: None = Depends(rate_limit("verify")),
    sample_id: str | None = Form(default=None),
    image: UploadFile | None = File(default=None),
    ctx: RequestContext = Depends(get_request_context),
    settings: Settings = Depends(get_settings),
) -> VerifyResponse:
    return await service.verify_bin_purity(
        ctx,
        bin_id,
        settings,
        sample_id=sample_id,
        image=image,
    )
