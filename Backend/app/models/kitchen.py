from datetime import datetime
from uuid import UUID

from sqlalchemy import CheckConstraint, DateTime, Double, String, Uuid, func
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import Base


class Kitchen(Base):
    # Commercial kitchen supplying waste bins (12 seeded in Bengaluru)
    __tablename__ = "kitchens"
    __table_args__ = (
        CheckConstraint("lat BETWEEN -90 AND 90", name="lat"),
        CheckConstraint("lng BETWEEN -180 AND 180", name="lng"),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    slug: Mapped[str] = mapped_column(String(60), unique=True, nullable=False)
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    area: Mapped[str] = mapped_column(String(80), nullable=False)
    lat: Mapped[float] = mapped_column(Double, nullable=False)
    lng: Mapped[float] = mapped_column(Double, nullable=False)
    pos_provider: Mapped[str] = mapped_column(
        String(60),
        nullable=False,
        default="Petpooja (simulated)",
        server_default="Petpooja (simulated)",
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
