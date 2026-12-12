import hashlib
import json
from typing import Any

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.errors import AppError, ErrorCode
from app.models.idempotency import IdempotencyKey


def hash_request_payload(payload: dict[str, Any]) -> str:
    # Compute deterministic SHA-256 digest of a canonical JSON request body
    canonical = json.dumps(payload, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


async def check_idempotency(
    session: AsyncSession,
    *,
    key: str,
    endpoint: str,
    request_hash: str,
) -> dict[str, Any] | None:
    # Return stored response JSON on matching replay, or raise 422 on payload mismatch
    existing = await session.scalar(
        select(IdempotencyKey).where(
            IdempotencyKey.key == key,
            IdempotencyKey.endpoint == endpoint,
        )
    )
    if existing is None:
        return None
    if existing.request_hash != request_hash:
        raise AppError(
            ErrorCode.IDEMPOTENCY_KEY_REUSED,
            422,
            "Idempotency-Key was already used with a different request payload",
        )
    return dict(existing.response_json)


def store_idempotency(
    session: AsyncSession,
    *,
    key: str,
    endpoint: str,
    request_hash: str,
    status_code: int,
    response_json: dict[str, Any],
) -> None:
    # Persist idempotency snapshot inside the same transaction as the business mutation
    session.add(
        IdempotencyKey(
            key=key,
            endpoint=endpoint,
            request_hash=request_hash,
            status_code=status_code,
            response_json=response_json,
        )
    )
