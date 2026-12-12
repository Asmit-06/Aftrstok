from datetime import datetime
from decimal import Decimal
from uuid import UUID

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    Enum,
    ForeignKey,
    Index,
    Numeric,
    String,
    UniqueConstraint,
    Uuid,
    desc,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import Base
from app.models.enums import WalletTxnType


class WalletTransaction(Base):
    # Append-only payout and disposal-saving entries; wallet balance is always derived by SUM
    __tablename__ = "wallet_transactions"
    __table_args__ = (
        CheckConstraint("amount_inr >= 0", name="amount_nonneg"),
        UniqueConstraint("order_id", "bin_id", "type", name="uq_wallet_order_bin_type"),
        Index("ix_wallet_kitchen_created", "kitchen_id", desc("created_at")),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    kitchen_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("kitchens.id", ondelete="RESTRICT"),
        nullable=False,
    )
    order_id: Mapped[UUID | None] = mapped_column(
        Uuid,
        ForeignKey("orders.id", ondelete="RESTRICT"),
        nullable=True,
    )
    bin_id: Mapped[UUID | None] = mapped_column(
        Uuid,
        ForeignKey("bins.id", ondelete="RESTRICT"),
        nullable=True,
    )
    type: Mapped[WalletTxnType] = mapped_column(
        Enum(
            WalletTxnType,
            native_enum=False,
            create_constraint=True,
            length=20,
            name="wallettxntype",
        ),
        nullable=False,
    )
    amount_inr: Mapped[Decimal] = mapped_column(Numeric(12, 2), nullable=False)
    kg: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    note: Mapped[str | None] = mapped_column(String(120), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
