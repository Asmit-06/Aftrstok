from dataclasses import dataclass
from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
import json
import math
from pathlib import Path
import re
from uuid import UUID

from fastapi import UploadFile
from sqlalchemy import func, select
from sqlalchemy.dialects.postgresql import insert as pg_insert

from app.config import RULES, Settings
from app.core.context import RequestContext
from app.core.db import unit_of_work
from app.core.errors import AppError, ErrorCode
from app.core.resilience import ai_breaker
from app.core.security import validate_and_reencode_image
from app.core.telemetry import telemetry
from app.models.ai_cache import AiVerdictCache
from app.models.bin import Bin
from app.models.enums import Actor, BinCategory, BinState, VerdictSource
from app.modules.bins.state_machine import transition
from app.modules.purity.gemini_client import analyze_bin_image
from app.modules.purity.schemas import GeminiVerdictSchema, VerifyResponse

SAMPLES_DIR = Path(__file__).resolve().parents[2] / "assets" / "samples"
MANIFEST_PATH = SAMPLES_DIR / "manifest.json"
SAMPLE_ID_PATTERN = re.compile(r"^[a-z0-9_-]{1,40}$")
CONTAMINANT_PATTERN = re.compile(r"^[a-z0-9_ -]{1,40}$")
ALLOWED_DETECTED_CATEGORIES = {c.value for c in BinCategory} | {"UNKNOWN"}


@dataclass(frozen=True)
class SampleEntry:
    # Pre-loaded demo sample metadata and bytes kept in memory across DB resets
    sample_id: str
    image_hash: str
    image_bytes: bytes
    verdict: GeminiVerdictSchema


_samples_by_id: dict[str, SampleEntry] = {}
_samples_by_hash: dict[str, SampleEntry] = {}


def load_sample_manifest() -> None:
    # Load the 4 allow-listed demo samples into memory once at startup
    _samples_by_id.clear()
    _samples_by_hash.clear()
    raw_manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    for sample_id, item in raw_manifest.items():
        # Filename comes strictly from the repo-committed manifest, never from user input
        img_path = SAMPLES_DIR / item["filename"]
        img_bytes = img_path.read_bytes()
        verdict = GeminiVerdictSchema(
            detected_category=item["detected_category"],
            purity_score=float(item["purity_score"]),
            contaminants=list(item.get("contaminants") or []),
            grade=item.get("grade"),
            fix_hint=item.get("fix_hint"),
        )
        entry = SampleEntry(
            sample_id=sample_id,
            image_hash=item["image_hash"],
            image_bytes=img_bytes,
            verdict=verdict,
        )
        _samples_by_id[sample_id] = entry
        _samples_by_hash[item["image_hash"]] = entry


def _ensure_manifest_loaded() -> None:
    if not _samples_by_id:
        load_sample_manifest()


def _sanitize_verdict(verdict: GeminiVerdictSchema) -> tuple[str, Decimal, list[str], str | None]:
    # Apply post-validation clamps and HTML sanitization (file 05 section 7)
    if verdict.detected_category not in ALLOWED_DETECTED_CATEGORIES:
        raise ValueError("Invalid detected_category")
    if math.isnan(verdict.purity_score) or math.isinf(verdict.purity_score):
        raise ValueError("Non-finite purity_score")
    if not (0.0 <= verdict.purity_score <= 100.0):
        raise ValueError("purity_score out of 0..100 range")

    purity_decimal = Decimal(str(verdict.purity_score)).quantize(
        Decimal("0.01"),
        rounding=ROUND_HALF_UP,
    )

    clean_contaminants: list[str] = []
    for item in verdict.contaminants[:10]:
        normalized = item.strip().lower()
        if CONTAMINANT_PATTERN.match(normalized):
            clean_contaminants.append(normalized)

    clean_fix_hint: str | None = None
    if verdict.fix_hint:
        stripped = verdict.fix_hint.replace("<", "").replace(">", "").strip()
        if stripped:
            clean_fix_hint = stripped[:200]

    return verdict.detected_category, purity_decimal, clean_contaminants, clean_fix_hint


def _resolve_sample_input(sample_id: str) -> tuple[str, bytes]:
    _ensure_manifest_loaded()
    cleaned = sample_id.strip()
    if not SAMPLE_ID_PATTERN.match(cleaned) or cleaned not in _samples_by_id:
        raise AppError(
            ErrorCode.VALIDATION_ERROR,
            422,
            f"Unknown sample_id {sample_id!r}",
        )
    entry = _samples_by_id[cleaned]
    return entry.image_hash, entry.image_bytes


async def verify_bin_purity(
    ctx: RequestContext,
    bin_id: UUID,
    settings: Settings,
    *,
    sample_id: str | None = None,
    image: UploadFile | None = None,
) -> VerifyResponse:
    _ensure_manifest_loaded()

    # Step 1: resolve and validate image input before opening any DB transaction
    if sample_id is not None and sample_id.strip():
        image_hash, sanitized_bytes = _resolve_sample_input(sample_id)
    elif image is not None:
        image_hash, sanitized_bytes = await validate_and_reencode_image(
            image,
            settings.max_upload_bytes,
        )
    else:
        raise AppError(
            ErrorCode.VALIDATION_ERROR,
            422,
            "Either sample_id or image must be provided",
        )

    # Step 2 (tx1): lock bin, check idempotency, and enter QC_PENDING
    async with unit_of_work(ctx, advisory_lock=True):
        # Expire cached tx1 objects so sweeper/reset changes are never masked by identity map
        ctx.session.expire_all()
        bin_row = await ctx.session.scalar(
            select(Bin).where(Bin.id == bin_id).with_for_update()
        )
        if bin_row is None:
            raise AppError(ErrorCode.BIN_NOT_FOUND, 404, f"Bin {bin_id} not found")

        if bin_row.last_image_hash == image_hash and bin_row.state in (
            BinState.VERIFIED_PURE,
            BinState.CONTAMINATED_LOCKED,
        ):
            approved = bin_row.state == BinState.VERIFIED_PURE
            return VerifyResponse(
                bin_id=bin_row.id,
                state=bin_row.state,
                approved=approved,
                purity_score=float(bin_row.purity_score or Decimal("0.00")),
                contaminants=[str(c) for c in (bin_row.contaminants or [])],
                grade=bin_row.grade,
                fix_hint=bin_row.fix_hint,
                source=bin_row.verdict_source or VerdictSource.FALLBACK_CACHE,
                replayed=True,
            )

        if bin_row.state not in (BinState.FILLING, BinState.CONTAMINATED_LOCKED):
            raise AppError(
                ErrorCode.ILLEGAL_STATE_TRANSITION,
                409,
                f"Cannot verify bin in state {bin_row.state.value}",
                details={"from": bin_row.state.value, "to": BinState.QC_PENDING.value},
            )
        if bin_row.weight_kg <= Decimal("0.00"):
            raise AppError(
                ErrorCode.ILLEGAL_STATE_TRANSITION,
                409,
                "Cannot verify an empty bin with zero weight",
                details={"from": bin_row.state.value, "to": BinState.QC_PENDING.value},
            )

        await transition(
            ctx,
            bin_row,
            BinState.QC_PENDING,
            Actor.KITCHEN_SCAN,
            meta={"image_hash": image_hash[:12]},
        )
        version_after_tx1 = bin_row.version
        expected_category = bin_row.category

    # Step 3 (no DB transaction open): run live Gemini -> manifest -> DB cache
    verdict_source: VerdictSource | None = None
    raw_verdict: GeminiVerdictSchema | None = None
    latency_ms = 0

    live_verdict, latency_ms = await analyze_bin_image(
        image_bytes=sanitized_bytes,
        expected_category=expected_category,
        settings=settings,
    )
    # Discard image bytes immediately after AI analysis
    sanitized_bytes = b""

    if live_verdict is not None:
        try:
            _sanitize_verdict(live_verdict)
            raw_verdict = live_verdict
            verdict_source = VerdictSource.LIVE
        except ValueError:
            ai_breaker.record_failure()
            raw_verdict = None

    if raw_verdict is None:
        manifest_hit = _samples_by_hash.get(image_hash)
        if manifest_hit is not None:
            raw_verdict = manifest_hit.verdict
            verdict_source = VerdictSource.FALLBACK_CACHE
            telemetry.emit(
                "AI-CACHE",
                f"manifest cache hit for bin {str(bin_id)[:8]} source=FALLBACK_CACHE",
            )

    if raw_verdict is None:
        async with unit_of_work(ctx, advisory_lock=False):
            cached = await ctx.session.scalar(
                select(AiVerdictCache).where(AiVerdictCache.image_hash == image_hash)
            )
        if cached is not None:
            raw_verdict = GeminiVerdictSchema(
                detected_category=cached.detected_category,  # type: ignore[arg-type]
                purity_score=float(cached.purity_score),
                contaminants=list(cached.contaminants or []),
                grade=cached.grade,
                fix_hint=cached.fix_hint,
            )
            verdict_source = VerdictSource.FALLBACK_CACHE
            telemetry.emit(
                "AI-CACHE",
                f"db cache hit for bin {str(bin_id)[:8]} source=FALLBACK_CACHE",
            )

    if raw_verdict is None or verdict_source is None:
        # Revert QC_PENDING back to qc_prev_state before returning 503
        async with unit_of_work(ctx, advisory_lock=True):
            # Expire cached tx1 objects so we read the latest DB state after external wait
            ctx.session.expire_all()
            revert_bin = await ctx.session.scalar(
                select(Bin).where(Bin.id == bin_id).with_for_update()
            )
            if (
                revert_bin is not None
                and revert_bin.state == BinState.QC_PENDING
                and revert_bin.version == version_after_tx1
                and revert_bin.qc_prev_state is not None
            ):
                await transition(
                    ctx,
                    revert_bin,
                    revert_bin.qc_prev_state,
                    Actor.SYSTEM,
                    meta={"reason": "ai_unavailable"},
                )
        raise AppError(
            ErrorCode.AI_UNAVAILABLE,
            503,
            "AI purity check is temporarily unavailable and no cached verdict exists",
            details={"retry_after": ai_breaker.retry_after_seconds},
        )

    detected_category, purity_decimal, clean_contaminants, clean_fix_hint = _sanitize_verdict(
        raw_verdict
    )

    # Step 4 (tx2): revalidate state & version, handle mismatch, and store verdict
    mismatch_details: dict[str, str] | None = None
    response_obj: VerifyResponse | None = None

    async with unit_of_work(ctx, advisory_lock=True):
        # Expire cached tx1 objects so sweeper/reset changes are never masked by identity map
        ctx.session.expire_all()
        bin_row = await ctx.session.scalar(
            select(Bin).where(Bin.id == bin_id).with_for_update()
        )
        if (
            bin_row is None
            or bin_row.state != BinState.QC_PENDING
            or bin_row.version != version_after_tx1
        ):
            raise AppError(
                ErrorCode.STALE_VERIFICATION,
                409,
                "Bin verification expired or was superseded before result arrived",
            )

        if detected_category != bin_row.category.value:
            revert_to = bin_row.qc_prev_state or BinState.FILLING
            await transition(
                ctx,
                bin_row,
                revert_to,
                Actor.SYSTEM,
                meta={
                    "reason": "category_mismatch",
                    "detected": detected_category,
                },
            )
            mismatch_details = {
                "expected": bin_row.category.value,
                "detected": detected_category,
            }
        else:
            approved = (
                purity_decimal >= RULES.purity_threshold
                and len(clean_contaminants) == 0
            )
            target_state = (
                BinState.VERIFIED_PURE if approved else BinState.CONTAMINATED_LOCKED
            )
            grade = (
                RULES.category_grades[bin_row.category.value] if approved else None
            )
            fix_hint = (
                None
                if approved
                else (clean_fix_hint or "Remove visible contaminants and rescan.")
            )
            now_utc = datetime.now(timezone.utc)

            await transition(
                ctx,
                bin_row,
                target_state,
                Actor.AI_GATEKEEPER,
                meta={
                    "purity_score": f"{purity_decimal:.2f}",
                    "source": verdict_source.value,
                    "image_hash": image_hash[:12],
                },
                updates={
                    "purity_score": purity_decimal,
                    "contaminants": clean_contaminants,
                    "grade": grade,
                    "fix_hint": fix_hint,
                    "verdict_source": verdict_source,
                    "last_image_hash": image_hash,
                    "last_verified_at": now_utc,
                },
            )

            if verdict_source == VerdictSource.LIVE:
                cache_stmt = pg_insert(AiVerdictCache).values(
                    image_hash=image_hash,
                    detected_category=detected_category,
                    purity_score=purity_decimal,
                    contaminants=clean_contaminants,
                    grade=grade,
                    fix_hint=fix_hint,
                    model=settings.GEMINI_MODEL,
                    latency_ms=latency_ms,
                )
                cache_stmt = cache_stmt.on_conflict_do_update(
                    index_elements=[AiVerdictCache.image_hash],
                    set_={
                        "detected_category": cache_stmt.excluded.detected_category,
                        "purity_score": cache_stmt.excluded.purity_score,
                        "contaminants": cache_stmt.excluded.contaminants,
                        "grade": cache_stmt.excluded.grade,
                        "fix_hint": cache_stmt.excluded.fix_hint,
                        "model": cache_stmt.excluded.model,
                        "latency_ms": cache_stmt.excluded.latency_ms,
                    },
                )
                await ctx.session.execute(cache_stmt)

            ctx.events.add(
                "QC_COMPLETED",
                {
                    "bin_id": str(bin_row.id),
                    "approved": approved,
                    "purity": float(purity_decimal),
                    "contaminants": clean_contaminants,
                    "source": verdict_source.value,
                },
            )

            if approved:
                await ctx.session.flush()
                available_kg = await ctx.session.scalar(
                    select(func.coalesce(func.sum(Bin.weight_kg), 0)).where(
                        Bin.state == BinState.VERIFIED_PURE,
                        Bin.category == bin_row.category,
                    )
                )
                ctx.events.add(
                    "POOL_UPDATED",
                    {
                        "category": bin_row.category.value,
                        "available_kg": float(available_kg or Decimal("0.00")),
                    },
                )

            telemetry.emit(
                "GEMINI-VISION" if verdict_source == VerdictSource.LIVE else "AI-CACHE",
                f"purity={float(purity_decimal)} grade={grade} source={verdict_source.value}",
                duration_ms=latency_ms if verdict_source == VerdictSource.LIVE else None,
            )

            response_obj = VerifyResponse(
                bin_id=bin_row.id,
                state=bin_row.state,
                approved=approved,
                purity_score=float(purity_decimal),
                contaminants=clean_contaminants,
                grade=grade,
                fix_hint=fix_hint,
                source=verdict_source,
                replayed=False,
            )

    # Raise after tx2 commits so the bin revert is persisted
    if mismatch_details is not None:
        raise AppError(
            ErrorCode.CATEGORY_MISMATCH,
            409,
            f"Uploaded photo shows {mismatch_details['detected']} instead of {mismatch_details['expected']}",
            details=mismatch_details,
        )

    assert response_obj is not None
    return response_obj
