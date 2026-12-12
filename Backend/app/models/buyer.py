from datetime import datetime
from uuid import UUID

from sqlalchemy import CheckConstraint, DateTime, Double, Enum, String, Uuid, func
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import Base
from app.models.enums import BuyerIndustry


class Buyer(Base):
    # Industrial buyer receiving pooled waste shipments (3 seeded in Bengaluru)
    __tablename__ = "buyers"
    __table_args__ = (
        CheckConstraint("lat BETWEEN -90 AND 90", name="lat"),
        CheckConstraint("lng BETWEEN -180 AND 180", name="lng"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    slug: Mapped[str] = mapped_column(String(60), unique=True, nullable=False)
    company_name: Mapped[str] = mapped_column(String(120), nullable=False)
    industry: Mapped[BuyerIndustry] = mapped_column(
        Enum(
            BuyerIndustry,
            native_enum=False,
            create_constraint=True,
            length=30,
            name="buyerindustry",
        ),
        nullable=False,
    )
    area: Mapped[str] = mapped_column(String(80), nullable=False)
    lat: Mapped[float] = mapped_column(Double, nullable=False)
    lng: Mapped[float] = mapped_column(Double, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
