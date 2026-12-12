from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import BinState, VerdictSource


class GeminiVerdictSchema(BaseModel):
    # Strict structured JSON contract returned by Gemini Vision
    detected_category: Literal["CITRUS_PEEL", "COFFEE_GROUNDS", "USED_OIL", "UNKNOWN"]
    purity_score: float = Field(..., ge=0.0, le=100.0)
    contaminants: list[str] = Field(default_factory=list)
    grade: str | None = None
    fix_hint: str | None = None


class VerifyResponse(BaseModel):
    # API response returned by POST /api/v1/scan/{bin_id}/verify
    model_config = ConfigDict(
        json_schema_extra={
            "example": {
                "bin_id": "7f3a1b2c-0000-0000-0000-000000000000",
                "state": "VERIFIED_PURE",
                "approved": True,
                "purity_score": 98.4,
                "contaminants": [],
                "grade": "COSMETIC_GRADE_A",
                "fix_hint": None,
                "source": "LIVE",
                "replayed": False,
            }
        }
    )

    bin_id: UUID
    state: BinState
    approved: bool
    purity_score: float
    contaminants: list[str]
    grade: str | None
    fix_hint: str | None
    source: VerdictSource
    replayed: bool
