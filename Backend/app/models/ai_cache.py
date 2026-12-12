from datetime import datetime
from decimal import Decimal
from typing import Any

from sqlalchemy import CHAR, DateTime, Integer, Numeric, String, Text, func, text
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import Base


class AiVerdictCache(Base):
    # Caches live Gemini purity verdicts keyed by original uploaded image SHA-256
    __tablename__ = "ai_verdict_cache"

    image_hash: Mapped[str] = mapped_column(CHAR(64), primary_key=True)
    detected_category: Mapped[str] = mapped_column(String(20), nullable=False)
    purity_score: Mapped[Decimal] = mapped_column(Numeric(5, 2), nullable=False)
    contaminants: Mapped[list[Any]] = mapped_column(
        JSONB,
        nullable=False,
        default=list,
        server_default=text("'[]'::jsonb"),
    )
    grade: Mapped[str | None] = mapped_column(String(40), nullable=True)
    fix_hint: Mapped[str | None] = mapped_column(Text, nullable=True)
    model: Mapped[str] = mapped_column(String(60), nullable=False)
    latency_ms: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=func.now(),
    )
