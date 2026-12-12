from enum import Enum


class BinCategory(str, Enum):
    # Supported waste streams across Mode 1 and Mode 2
    CITRUS_PEEL = "CITRUS_PEEL"
    COFFEE_GROUNDS = "COFFEE_GROUNDS"
    USED_OIL = "USED_OIL"


class BinState(str, Enum):
    # Digital twin lifecycle states for a physical smart bin
    EMPTY_SANITIZED = "EMPTY_SANITIZED"
    FILLING = "FILLING"
    QC_PENDING = "QC_PENDING"
    VERIFIED_PURE = "VERIFIED_PURE"
    CONTAMINATED_LOCKED = "CONTAMINATED_LOCKED"
    LOCKED_IN_POOL = "LOCKED_IN_POOL"
    IN_TRANSIT = "IN_TRANSIT"


class OrderStatus(str, Enum):
    # Bulk buyer order progression states
    POOLED = "POOLED"
    ROUTED = "ROUTED"
    IN_TRANSIT = "IN_TRANSIT"
    COMPLETED = "COMPLETED"


class Actor(str, Enum):
    # Actors recorded on append-only audit_log rows
    POS_WEBHOOK = "POS_WEBHOOK"
    KITCHEN_SCAN = "KITCHEN_SCAN"
    AI_GATEKEEPER = "AI_GATEKEEPER"
    BUYER_ORDER = "BUYER_ORDER"
    DRIVER_SCAN = "DRIVER_SCAN"
    SYSTEM = "SYSTEM"


class WalletTxnType(str, Enum):
    # Wallet entry types: PAYOUT adds to balance; DISPOSAL_SAVING tracks avoided cost
    PAYOUT = "PAYOUT"
    DISPOSAL_SAVING = "DISPOSAL_SAVING"


class RouteSource(str, Enum):
    # Origin of an order's milk-run route calculation
    OSRM = "OSRM"
    LOCAL_FALLBACK = "LOCAL_FALLBACK"


class VerdictSource(str, Enum):
    # Origin of an AI purity verdict
    LIVE = "LIVE"
    FALLBACK_CACHE = "FALLBACK_CACHE"


class BuyerIndustry(str, Enum):
    # Informational industry label for bulk buyers
    COSMETICS = "COSMETICS"
    BIODIESEL = "BIODIESEL"
    MUSHROOM_FARM = "MUSHROOM_FARM"
