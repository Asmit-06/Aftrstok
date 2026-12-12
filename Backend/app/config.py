from dataclasses import dataclass
from decimal import Decimal
from functools import lru_cache
from typing import Literal
from uuid import UUID

from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


@dataclass(frozen=True)
class PriceConfig:
    # Buyer price, kitchen payout, and disposal fee saved in INR per kg
    buyer: Decimal
    kitchen_payout: Decimal
    disposal_fee_saved: Decimal


@dataclass(frozen=True)
class RulesConfig:
    # Minimum purity percentage required for automatic approval
    purity_threshold: Decimal
    # Per-category pricing rates in INR per kg
    prices: dict[str, PriceConfig]
    # BOM waste yield ratios mapping item_code to (category, kg_per_item)
    waste_ratios_kg_per_item: dict[str, tuple[str, Decimal]]
    # Approved grade label per bin category
    category_grades: dict[str, str]
    # Illustrative CO2 diversion and transport emission factors
    diversion_factor_kgco2_per_kg: Decimal
    transport_factor_kgco2_per_km: Decimal
    # Conversion factor used to normalize oil volume to kg
    oil_kg_per_litre: Decimal


# Global advisory lock constant shared between write transactions and exclusive demo reset
ADVISORY_KEY = 7420001

# Fixed UUIDv5 namespace ensuring seeded kitchens, buyers, and bins keep deterministic IDs
SEED_NAMESPACE = UUID("6f1d3c1e-8a52-4c3e-9d0b-2b7a9a1c4e10")

# Single source of truth for all business constants (PRD Section 6)
RULES = RulesConfig(
    purity_threshold=Decimal("95.00"),
    prices={
        "CITRUS_PEEL": PriceConfig(
            buyer=Decimal("20.00"),
            kitchen_payout=Decimal("15.00"),
            disposal_fee_saved=Decimal("4.00"),
        ),
        "COFFEE_GROUNDS": PriceConfig(
            buyer=Decimal("12.00"),
            kitchen_payout=Decimal("8.00"),
            disposal_fee_saved=Decimal("4.00"),
        ),
        "USED_OIL": PriceConfig(
            buyer=Decimal("50.00"),
            kitchen_payout=Decimal("40.00"),
            disposal_fee_saved=Decimal("5.00"),
        ),
    },
    waste_ratios_kg_per_item={
        "espresso_coffee": ("COFFEE_GROUNDS", Decimal("0.018")),
        "fresh_orange_juice": ("CITRUS_PEEL", Decimal("0.160")),
        "fried_item": ("USED_OIL", Decimal("0.025")),
    },
    category_grades={
        "CITRUS_PEEL": "COSMETIC_GRADE_A",
        "COFFEE_GROUNDS": "AGRI_GRADE_A",
        "USED_OIL": "BIODIESEL_GRADE_A",
    },
    diversion_factor_kgco2_per_kg=Decimal("1.20"),
    transport_factor_kgco2_per_km=Decimal("0.25"),
    oil_kg_per_litre=Decimal("0.92"),
)


class Settings(BaseSettings):
    # Environment mode controls CORS strictness, rate-limit test bypass, and reset availability
    APP_ENV: Literal["dev", "demo", "prod", "test"] = "demo"
    # Async PostgreSQL connection string using asyncpg driver
    DATABASE_URL: str = "postgresql+asyncpg://postgres:postgres@localhost:5432/loopkitchen"
    # Base URL of the Flutter web frontend used to build QR scan links
    PUBLIC_FRONTEND_URL: str = "http://localhost:3000"
    # Comma-separated list of allowed CORS and WebSocket Origin headers
    ALLOWED_ORIGINS: str = "http://localhost:3000,http://localhost:8080"
    # Required 32+ char secret for HMAC-SHA256 QR signatures
    QR_HMAC_SECRET: str = ""
    # Gemini API configuration (empty key runs in fallback-only mode)
    GEMINI_API_KEY: str = ""
    GEMINI_MODEL: str = "gemini-2.5-flash"
    AI_TIMEOUT_SECONDS: float = 3.5
    BREAKER_FAILURE_THRESHOLD: int = 3
    BREAKER_OPEN_SECONDS: int = 60
    # OSRM routing endpoint and timeout
    OSRM_BASE_URL: str = "https://router.project-osrm.org"
    OSRM_TIMEOUT_SECONDS: float = 2.0
    # Sweeper timeout for bins stuck in QC_PENDING
    QC_PENDING_TIMEOUT_SECONDS: int = 30
    # Image upload size cap in megabytes
    MAX_UPLOAD_MB: int = 5
    # Default per-minute per-IP rate limit per read route
    RATE_LIMIT_PER_MIN: int = 300
    # Toggle for POST /api/v1/system/reset-demo
    RESET_ENABLED: bool = True
    # Test switches to force fallback paths for AI and routing
    FORCE_AI_FALLBACK: bool = False
    FORCE_OSRM_FALLBACK: bool = False
    # Logging verbosity
    LOG_LEVEL: str = "INFO"

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    @field_validator("QR_HMAC_SECRET")
    @classmethod
    def validate_qr_hmac_secret(cls, value: str) -> str:
        # Refuse startup if QR_HMAC_SECRET is missing or shorter than 32 characters
        if not value or len(value) < 32:
            raise RuntimeError("QR_HMAC_SECRET must be set and at least 32 characters long")
        return value

    @property
    def allowed_origins_list(self) -> list[str]:
        # Split comma-separated origins and strip whitespace and trailing slashes
        return [
            origin.strip().rstrip("/")
            for origin in self.ALLOWED_ORIGINS.split(",")
            if origin.strip()
        ]

    @property
    def max_upload_bytes(self) -> int:
        # Convert configured megabyte limit to exact byte count
        return self.MAX_UPLOAD_MB * 1024 * 1024

    @property
    def public_frontend_url_clean(self) -> str:
        # Strip trailing slash so QR URL concatenation never produces double slashes
        return self.PUBLIC_FRONTEND_URL.rstrip("/")


@lru_cache
def get_settings() -> Settings:
    # Cache parsed settings for the process lifetime
    return Settings()


def mask_secret(value: str) -> str:
    # Redact secrets in startup logs while keeping only the last 4 characters when long enough
    if not value:
        return "<unset>"
    if len(value) <= 4:
        return "****"
    return f"****{value[-4:]}"
