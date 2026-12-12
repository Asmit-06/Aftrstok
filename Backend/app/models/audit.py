from datetime import datetime
from typing import Any
from uuid import UUID

from sqlalchemy import (
    CHAR,
    BigInteger,
    DateTime,
    Enum,
    ForeignKey,
    Identity,
    Integer,
    UniqueConstraint,
    Uuid,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import Base
from app.models.enums import Actor, BinState


class AuditLog(Base):
    # Append-only hash-chained audit trail with one independent chain per bin
    __tablename__ = "audit_log"
    __table_args__ = (
        UniqueConstraint("bin_id", "seq", name="uq_audit_bin_seq"),
    )

    id: Mapped[int] = mapped_column(BigInteger, Identity(), primary_key=True)
    bin_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("bins.id", ondelete="RESTRICT"),
        nullable=False,
    )
    seq: Mapped[int] = mapped_column(Integer, nullable=False)
    from_state: Mapped[BinState | None] = mapped_column(
        Enum(
            BinState,
            native_enum=False,
            create_constraint=True,
            length=24,
            name="from_state",
        ),
        nullable=True,
    )
    to_state: Mapped[BinState] = mapped_column(
        Enum(
            BinState,
            native_enum=False,
            create_constraint=True,
            length=24,
            name="to_state",
        ),
        nullable=False,
    )
    actor: Mapped[Actor] = mapped_column(
        Enum(
            Actor,
            native_enum=False,
            create_constraint=True,
            length=20,
            name="actor",
        ),
        nullable=False,
    )
    # String-only numbers rule enforced by callers so JSONB round-tripping never alters hashes
    meta: Mapped[dict[str, Any]] = mapped_column(
        JSONB,
        nullable=False,
        default=dict,
        server_default=text("'{}'::jsonb"),
    )
    prev_hash: Mapped[str] = mapped_column(CHAR(64), nullable=False)
    hash: Mapped[str] = mapped_column(CHAR(64), nullable=False)
    # Set explicitly in Python because created_at is part of the SHA-256 payload
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
    )
