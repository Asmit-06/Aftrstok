from datetime import datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict

from app.models.enums import BinCategory, WalletTxnType


class LedgerVerifyResponse(BaseModel):
    # Verification result for a bin's SHA-256 audit hash chain
    model_config = ConfigDict(
        json_schema_extra={
            "example": {
                "bin_id": "7f3a1b2c-0000-0000-0000-000000000000",
                "valid": True,
                "entry_count": 6,
                "latest_hash": "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08",
                "broken_at_seq": None,
                "note": "Tamper-evident hash chain (not a blockchain; proves integrity against a trusted latest hash).",
            }
        }
    )

    bin_id: UUID
    valid: bool
    entry_count: int
    latest_hash: str | None
    broken_at_seq: int | None
    note: str = (
        "Tamper-evident hash chain (not a blockchain; proves integrity against a trusted latest hash)."
    )


class WalletTransactionOut(BaseModel):
    # Single wallet credit or disposal-saving entry
    id: UUID
    order_id: UUID | None
    bin_id: UUID | None
    type: WalletTxnType
    amount_inr: float
    kg: float
    note: str | None
    created_at: datetime


class WalletResponse(BaseModel):
    # Derived wallet summary for GET /api/v1/kitchens/{kitchen_id}/wallet
    kitchen_id: UUID
    balance_inr: float
    total_earned_inr: float
    disposal_fees_saved_inr: float
    kg_diverted_total: float
    transactions: list[WalletTransactionOut]


class EsgBinProofOut(BaseModel):
    # Per-bin ledger chain status embedded in the sample ESG report
    bin_id: UUID
    label: str
    category: BinCategory
    entry_count: int
    latest_hash: str | None
    valid: bool


class EsgReportResponse(BaseModel):
    # Structured sample compliance data for frontend PDF generation
    document_label: str = "SAMPLE"
    disclaimer: str
    generated_at: datetime
    kitchen_id: UUID
    kitchen_name: str
    area: str
    kg_diverted_total: float
    total_earned_inr: float
    disposal_fees_saved_inr: float
    co2_diverted_kg_estimated: float
    bins: list[EsgBinProofOut]
