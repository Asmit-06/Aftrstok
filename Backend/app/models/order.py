from datetime import datetime
from decimal import Decimal
from typing import Any
from uuid import UUID

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    Enum,
    ForeignKey,
    Index,
    Integer,
    Numeric,
    UniqueConstraint,
    Uuid,
    desc,
    func,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import Base
from app.models.enums import BinCategory, OrderStatus, RouteSource


class Order(Base):
    # Bulk buyer order with snapshotted per-kg pricing
    __tablename__ = "orders"
    __table_args__ = (
        CheckConstraint("required_kg > 0", name="required_positive"),
        CheckConstraint("pooled_kg >= required_kg", name="pooled_covers_required"),
        CheckConstraint("bin_count >= 1", name="bins_positive"),
        Index("ix_orders_buyer_created", "buyer_id", desc("created_at")),
        Index("ix_orders_status", "status"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    buyer_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("buyers.id", ondelete="RESTRICT"),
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
    required_kg: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    pooled_kg: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    bin_count: Mapped[int] = mapped_column(Integer, nullable=False)
    status: Mapped[OrderStatus] = mapped_column(
        Enum(
            OrderStatus,
            native_enum=False,
            create_constraint=True,
            length=20,
            name="orderstatus",
        ),
        nullable=False,
    )
    buyer_price_per_kg: Mapped[Decimal] = mapped_column(Numeric(8, 2), nullable=False)
    kitchen_payout_per_kg: Mapped[Decimal] = mapped_column(Numeric(8, 2), nullable=False)
    disposal_fee_per_kg: Mapped[Decimal] = mapped_column(Numeric(8, 2), nullable=False)
    buyer_total_inr: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    kitchen_payout_total_inr: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    telemetry: Mapped[dict[str, Any]] = mapped_column(
        JSONB,
        nullable=False,
        default=dict,
        server_default=text("'{}'::jsonb"),
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
    routed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    completed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )


class OrderStop(Base):
    # Permanent stop history for an order (retained after bins reset to EMPTY_SANITIZED)
    __tablename__ = "order_stops"
    __table_args__ = (
        UniqueConstraint("order_id", "bin_id", name="uq_order_stops_order_bin"),
        UniqueConstraint("order_id", "sequence_no", name="uq_order_stops_order_seq"),
        Index("ix_order_stops_bin", "bin_id"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    order_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("orders.id", ondelete="CASCADE"),
        nullable=False,
    )
    bin_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("bins.id", ondelete="RESTRICT"),
        nullable=False,
    )
    kitchen_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("kitchens.id", ondelete="RESTRICT"),
        nullable=False,
    )
    weight_kg: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    sequence_no: Mapped[int | None] = mapped_column(Integer, nullable=True)
    picked_up_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    out_of_sequence: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=False,
        server_default=text("false"),
    )


class OrderRoute(Base):
    # 1:1 planned collection route and CO2 diversion estimate for an order
    __tablename__ = "order_routes"

    order_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("orders.id", ondelete="CASCADE"),
        primary_key=True,
    )
    source: Mapped[RouteSource] = mapped_column(
        Enum(
            RouteSource,
            native_enum=False,
            create_constraint=True,
            length=20,
            name="routesource",
        ),
        nullable=False,
    )
    distance_km: Mapped[Decimal] = mapped_column(Numeric(8, 2), nullable=False)
    duration_min: Mapped[Decimal] = mapped_column(Numeric(8, 1), nullable=False)
    geometry: Mapped[dict[str, Any]] = mapped_column(JSONB, nullable=False)
    diversion_co2_kg: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    transport_co2_kg: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    co2_saved_kg_estimated: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
