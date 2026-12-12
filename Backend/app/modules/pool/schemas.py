from datetime import datetime

from pydantic import BaseModel, ConfigDict

from app.models.enums import BinCategory


class PoolCategorySummary(BaseModel):
    # Derived live supply metrics for a single waste category
    category: BinCategory
    available_kg: float
    bin_count: int
    kitchen_count: int
    updated_at: datetime | None


class PoolSummaryResponse(BaseModel):
    # Response envelope for GET /api/v1/pool/summary (always lists all 3 categories)
    model_config = ConfigDict(
        json_schema_extra={
            "example": {
                "categories": [
                    {
                        "category": "CITRUS_PEEL",
                        "available_kg": 35.0,
                        "bin_count": 3,
                        "kitchen_count": 3,
                        "updated_at": "2026-01-01T12:00:00Z",
                    }
                ]
            }
        }
    )

    categories: list[PoolCategorySummary]
