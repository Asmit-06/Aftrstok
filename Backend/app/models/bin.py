from datetime import datetime
from decimal import Decimal
from typing import Any
from uuid import UUID

from sqlalchemy import (
    CHAR,
    CheckConstraint,
    DateTime,
    Enum,
    ForeignKey,
    Index,
    Integer,
    Numeric,
    String,
    Text,
    UniqueConstraint,
    Uuid,
    func,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import Base
from app.models.enums import BinCategory, BinState, VerdictSource


class Bin(Base):
    # Digital twin of a physical smart bin (unique per kitchen and category)
    __tablename__ = "bins"
    __table_args__ = (
        CheckConstraint("weight_kg >= 0", name="weight_nonneg"),
        CheckConstraint(
            "state <> 'EMPTY_SANITIZED' OR weight_kg = 0",
            name="empty_has_no_weight",
        ),
        CheckConstraint(
            "(state IN ('LOCKED_IN_POOL', 'IN_TRANSIT')) = (order_id IS NOT NULL)",
            name="order_iff_locked",
        ),
        CheckConstraint(
            "state NOT IN ('LOCKED_IN_POOL', 'IN_TRANSIT') OR locked_weight_kg IS NOT NULL",
            name="locked_has_locked_weight",
        ),
        CheckConstraint(
            "state NOT IN ('VERIFIED_PURE', 'LOCKED_IN_POOL', 'IN_TRANSIT') OR purity_score IS NOT NULL",
            name="sellable_has_purity",
        ),
        CheckConstraint(
            "state <> 'QC_PENDING' OR (qc_started_at IS NOT NULL AND qc_prev_state IS NOT NULL)",
            name="qc_has_timer",
        ),
        UniqueConstraint("kitchen_id", "category", name="uq_bins_kitchen_category"),
        Index("ix_bins_state_category", "state", "category"),
        Index(
            "ix_bins_pool",
            "category",
            "kitchen_id",
            postgresql_where=text("state = 'VERIFIED_PURE'"),
        ),
        Index(
            "ix_bins_qc_sweep",
            "qc_started_at",
            postgresql_where=text("state = 'QC_PENDING'"),
        ),
        Index(
            "ix_bins_order",
            "order_id",
            postgresql_where=text("order_id IS NOT NULL"),
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    kitchen_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("kitchens.id", ondelete="RESTRICT"),
        nullable=False,
    )
    category: Mapped[BinCategory] = mapped_column(
        Enum(
            BinCategory,
            native_enum=False,
            create_constraint=True,
            length=20,
            name="bincategory",
        ),
        nullable=False,
    )
    label: Mapped[str] = mapped_column(String(40), nullable=False)
    state: Mapped[BinState] = mapped_column(
        Enum(
            BinState,
            native_enum=False,
            create_constraint=True,
            length=24,
            name="binstate",
        ),
        nullable=False,
        default=BinState.EMPTY_SANITIZED,
        server_default=BinState.EMPTY_SANITIZED.value,
    )
    weight_kg: Mapped[Decimal] = mapped_column(
        Numeric(10, 2),
        nullable=False,
        default=Decimal("0.00"),
        server_default="0",
    )
    purity_score: Mapped[Decimal | None] = mapped_column(Numeric(5, 2), nullable=True)
    contaminants: Mapped[list[Any]] = mapped_column(
        JSONB,
        nullable=False,
        default=list,
        server_default=text("'[]'::jsonb"),
    )
    grade: Mapped[str | None] = mapped_column(String(40), nullable=True)
    fix_hint: Mapped[str | None] = mapped_column(Text, nullable=True)
    verdict_source: Mapped[VerdictSource | None] = mapped_column(
        Enum(
            VerdictSource,
            native_enum=False,
            create_constraint=True,
            length=20,
            name="verdictsource",
        ),
        nullable=True,
    )
    last_image_hash: Mapped[str | None] = mapped_column(CHAR(64), nullable=True)
    last_verified_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    qc_started_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    qc_prev_state: Mapped[BinState | None] = mapped_column(
        Enum(
            BinState,
            native_enum=False,
            create_constraint=True,
            length=24,
            name="qc_prev_state",
        ),
        nullable=True,
    )
    order_id: Mapped[UUID | None] = mapped_column(
        Uuid,
        ForeignKey("orders.id", ondelete="RESTRICT"),
        nullable=True,
    )
    locked_weight_kg: Mapped[Decimal | None] = mapped_column(
        Numeric(10, 2),
        nullable=True,
    )
    # Optimistic concurrency guard managed explicitly inside state_machine.transition()
    version: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=1,
        server_default="1",
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
