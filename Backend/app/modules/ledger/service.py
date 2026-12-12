from datetime import datetime, timezone
import hashlib
import json
from typing import Any
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.audit import AuditLog
from app.models.enums import Actor, BinState

# Sentinel prev_hash for seq=1 genesis entries
GENESIS_PREV_HASH = "0" * 64


def canonical_json(data: dict[str, Any]) -> str:
    # Deterministic JSON serialization matching PostgreSQL verification expectations
    return json.dumps(data, sort_keys=True, separators=(",", ":"), ensure_ascii=True)


def _assert_safe_meta(meta: dict[str, Any]) -> dict[str, Any]:
    # Enforce string-only numeric values and block secret keys from entering audit_log.meta
    sanitized: dict[str, Any] = {}
    for key, value in meta.items():
        if key.lower() in {"sig", "qr_hmac_secret", "gemini_api_key", "database_url"}:
            raise ValueError(f"Refusing to write sensitive key {key!r} to audit_log.meta")
        if isinstance(value, float):
            raise ValueError(f"audit_log.meta must not contain floats (key={key!r})")
        sanitized[key] = value
    return sanitized


def compute_audit_hash(
    *,
    prev_hash: str,
    bin_id: UUID,
    seq: int,
    from_state: str | None,
    to_state: str,
    actor: str,
    meta: dict[str, Any],
    created_at: datetime,
) -> str:
    # Format UTC timestamp to microsecond precision so PostgreSQL TIMESTAMPTZ round-trips identically
    created_at_iso = created_at.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
    payload = "|".join(
        [
            prev_hash,
            str(bin_id).lower(),
            str(seq),
            from_state or "",
            to_state,
            actor,
            canonical_json(meta),
            created_at_iso,
        ]
    )
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


async def append_audit(
    session: AsyncSession,
    *,
    bin_id: UUID,
    from_state: BinState | None,
    to_state: BinState,
    actor: Actor,
    meta: dict[str, Any] | None = None,
) -> AuditLog:
    # Must be called under the bin row FOR UPDATE lock so seq assignment is race-free
    safe_meta = _assert_safe_meta(meta or {})

    last_row = (
        await session.execute(
            select(AuditLog.seq, AuditLog.hash)
            .where(AuditLog.bin_id == bin_id)
            .order_by(AuditLog.seq.desc())
            .limit(1)
        )
    ).first()

    seq = (last_row.seq + 1) if last_row else 1
    prev_hash = last_row.hash if last_row else GENESIS_PREV_HASH
    created_at = datetime.now(timezone.utc)

    digest = compute_audit_hash(
        prev_hash=prev_hash,
        bin_id=bin_id,
        seq=seq,
        from_state=from_state.value if from_state is not None else None,
        to_state=to_state.value,
        actor=actor.value,
        meta=safe_meta,
        created_at=created_at,
    )

    entry = AuditLog(
        bin_id=bin_id,
        seq=seq,
        from_state=from_state,
        to_state=to_state,
        actor=actor,
        meta=safe_meta,
        prev_hash=prev_hash,
        hash=digest,
        created_at=created_at,
    )
    session.add(entry)
    return entry


async def verify_bin_chain(
    session: AsyncSession,
    bin_id: UUID,
) -> tuple[bool, int, str | None, int | None]:
    # Walk the bin's audit rows in seq order and verify prev_hash linkage and SHA-256 digests
    rows = (
        await session.scalars(
            select(AuditLog)
            .where(AuditLog.bin_id == bin_id)
            .order_by(AuditLog.seq.asc())
        )
    ).all()

    expected_prev = GENESIS_PREV_HASH
    latest_hash: str | None = None

    for row in rows:
        if row.prev_hash != expected_prev:
            return False, len(rows), rows[-1].hash, row.seq

        recomputed = compute_audit_hash(
            prev_hash=row.prev_hash,
            bin_id=row.bin_id,
            seq=row.seq,
            from_state=row.from_state.value if row.from_state is not None else None,
            to_state=row.to_state.value,
            actor=row.actor.value,
            meta=row.meta,
            created_at=row.created_at,
        )
        if row.hash != recomputed:
            return False, len(rows), rows[-1].hash, row.seq

        expected_prev = row.hash
        latest_hash = row.hash

    return True, len(rows), latest_hash, None
