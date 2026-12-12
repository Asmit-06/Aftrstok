from datetime import datetime, timezone
from decimal import Decimal
from uuid import UUID, uuid4, uuid5

from sqlalchemy import delete, func, select
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import RULES, SEED_NAMESPACE
from app.models.ai_cache import AiVerdictCache
from app.models.audit import AuditLog
from app.models.bin import Bin
from app.models.buyer import Buyer
from app.models.enums import Actor, BinCategory, BinState, BuyerIndustry, VerdictSource, WalletTxnType
from app.models.idempotency import IdempotencyKey
from app.models.kitchen import Kitchen
from app.models.order import Order, OrderRoute, OrderStop
from app.models.wallet import WalletTransaction
from app.modules.ledger.service import GENESIS_PREV_HASH, compute_audit_hash


def deterministic_kitchen_id(slug: str) -> UUID:
    return uuid5(SEED_NAMESPACE, f"kitchen:{slug}")


def deterministic_buyer_id(slug: str) -> UUID:
    return uuid5(SEED_NAMESPACE, f"buyer:{slug}")


def deterministic_bin_id(kitchen_slug: str, category: BinCategory) -> UUID:
    return uuid5(SEED_NAMESPACE, f"bin:{kitchen_slug}:{category.value}")


SEED_KITCHENS = [
    ("freshpressery-cafe", "FreshPressery Cafe", "Koramangala", 12.9352, 77.6245),
    ("zest-juice-bar", "Zest Juice Bar", "Indiranagar", 12.9784, 77.6408),
    ("pulp-and-co", "Pulp & Co. Juicery", "HSR Layout", 12.9116, 77.6474),
    ("citrus-lane-cafe", "Citrus Lane Cafe", "Jayanagar", 12.9250, 77.5938),
    ("bean-theory", "Bean Theory Roasters", "MG Road", 12.9756, 77.6068),
    ("daily-grind", "The Daily Grind", "Malleshwaram", 13.0035, 77.5646),
    ("third-wave-corner", "Third Wave Corner", "BTM Layout", 12.9166, 77.6101),
    ("brew-bunker", "Brew Bunker", "Bellandur", 12.9304, 77.6784),
    ("spice-route-kitchen", "Spice Route Kitchen", "Whitefield", 12.9698, 77.7500),
    ("dosa-junction", "Dosa Junction", "Basavanagudi", 12.9422, 77.5753),
    ("grand-hebbal-hotel", "Grand Hebbal Hotel", "Hebbal", 13.0358, 77.5970),
    ("techpark-canteen", "TechPark Canteen", "Electronic City", 12.8452, 77.6602),
]

SEED_BUYERS = [
    ("greenpeel-naturals", "GreenPeel Naturals", BuyerIndustry.COSMETICS, "Peenya", 13.0285, 77.5197),
    ("biofuel-bengaluru", "BioFuel Bengaluru", BuyerIndustry.BIODIESEL, "Hosur Road", 12.8399, 77.6770),
    ("myco-farms", "Myco Farms", BuyerIndustry.MUSHROOM_FARM, "Yelahanka", 13.1005, 77.5963),
]

SEED_BINS = [
    ("Bin #01", "freshpressery-cafe", BinCategory.CITRUS_PEEL, BinState.EMPTY_SANITIZED, Decimal("0.00"), None, [], None, None, None),
    ("Bin #02", "freshpressery-cafe", BinCategory.COFFEE_GROUNDS, BinState.EMPTY_SANITIZED, Decimal("0.00"), None, [], None, None, None),
    ("Bin #03", "freshpressery-cafe", BinCategory.USED_OIL, BinState.EMPTY_SANITIZED, Decimal("0.00"), None, [], None, None, None),
    ("Bin #04", "zest-juice-bar", BinCategory.CITRUS_PEEL, BinState.VERIFIED_PURE, Decimal("12.00"), Decimal("98.50"), [], RULES.category_grades["CITRUS_PEEL"], None, None),
    ("Bin #05", "pulp-and-co", BinCategory.CITRUS_PEEL, BinState.VERIFIED_PURE, Decimal("11.00"), Decimal("97.80"), [], RULES.category_grades["CITRUS_PEEL"], None, None),
    ("Bin #06", "citrus-lane-cafe", BinCategory.CITRUS_PEEL, BinState.VERIFIED_PURE, Decimal("12.00"), Decimal("99.10"), [], RULES.category_grades["CITRUS_PEEL"], None, None),
    ("Bin #07", "citrus-lane-cafe", BinCategory.COFFEE_GROUNDS, BinState.VERIFIED_PURE, Decimal("7.00"), Decimal("98.00"), [], RULES.category_grades["COFFEE_GROUNDS"], None, None),
    ("Bin #08", "bean-theory", BinCategory.COFFEE_GROUNDS, BinState.VERIFIED_PURE, Decimal("8.00"), Decimal("97.50"), [], RULES.category_grades["COFFEE_GROUNDS"], None, None),
    ("Bin #09", "daily-grind", BinCategory.COFFEE_GROUNDS, BinState.VERIFIED_PURE, Decimal("9.00"), Decimal("99.00"), [], RULES.category_grades["COFFEE_GROUNDS"], None, None),
    ("Bin #10", "third-wave-corner", BinCategory.COFFEE_GROUNDS, BinState.VERIFIED_PURE, Decimal("8.50"), Decimal("98.20"), [], RULES.category_grades["COFFEE_GROUNDS"], None, None),
    ("Bin #11", "brew-bunker", BinCategory.COFFEE_GROUNDS, BinState.VERIFIED_PURE, Decimal("7.50"), Decimal("96.80"), [], RULES.category_grades["COFFEE_GROUNDS"], None, None),
    ("Bin #12", "spice-route-kitchen", BinCategory.USED_OIL, BinState.VERIFIED_PURE, Decimal("38.00"), Decimal("98.90"), [], RULES.category_grades["USED_OIL"], None, None),
    ("Bin #13", "dosa-junction", BinCategory.USED_OIL, BinState.VERIFIED_PURE, Decimal("27.50"), Decimal("97.00"), [], RULES.category_grades["USED_OIL"], None, None),
    ("Bin #14", "grand-hebbal-hotel", BinCategory.USED_OIL, BinState.FILLING, Decimal("22.00"), None, [], None, None, None),
    ("Bin #15", "grand-hebbal-hotel", BinCategory.COFFEE_GROUNDS, BinState.FILLING, Decimal("5.40"), None, [], None, None, None),
    ("Bin #16", "techpark-canteen", BinCategory.CITRUS_PEEL, BinState.CONTAMINATED_LOCKED, Decimal("9.50"), Decimal("82.00"), ["plastic_wrapper"], None, "Remove the plastic wrapper and rescan", VerdictSource.FALLBACK_CACHE),
]


async def restore_seed_state(session: AsyncSession) -> None:
    # Restore all transactional and reference rows inside the caller's transaction
    now_utc = datetime.now(timezone.utc)

    # Step 1: clear transactional child tables first to satisfy foreign keys
    await session.execute(delete(WalletTransaction))
    await session.execute(delete(OrderStop))
    await session.execute(delete(OrderRoute))
    await session.execute(delete(AuditLog))
    await session.execute(delete(IdempotencyKey))
    await session.execute(delete(AiVerdictCache))

    # Step 2: upsert the 12 kitchens with deterministic UUIDs
    for slug, name, area, lat, lng in SEED_KITCHENS:
        stmt = pg_insert(Kitchen).values(
            id=deterministic_kitchen_id(slug),
            slug=slug,
            name=name,
            area=area,
            lat=lat,
            lng=lng,
            pos_provider="Petpooja (simulated)",
        )
        stmt = stmt.on_conflict_do_update(
            index_elements=[Kitchen.id],
            set_={
                "slug": stmt.excluded.slug,
                "name": stmt.excluded.name,
                "area": stmt.excluded.area,
                "lat": stmt.excluded.lat,
                "lng": stmt.excluded.lng,
                "pos_provider": stmt.excluded.pos_provider,
            },
        )
        await session.execute(stmt)

    # Step 3: upsert the 3 buyers with deterministic UUIDs
    for slug, company_name, industry, area, lat, lng in SEED_BUYERS:
        stmt = pg_insert(Buyer).values(
            id=deterministic_buyer_id(slug),
            slug=slug,
            company_name=company_name,
            industry=industry,
            area=area,
            lat=lat,
            lng=lng,
        )
        stmt = stmt.on_conflict_do_update(
            index_elements=[Buyer.id],
            set_={
                "slug": stmt.excluded.slug,
                "company_name": stmt.excluded.company_name,
                "industry": stmt.excluded.industry,
                "area": stmt.excluded.area,
                "lat": stmt.excluded.lat,
                "lng": stmt.excluded.lng,
            },
        )
        await session.execute(stmt)

    # Step 4: upsert the 16 bins, clearing order_id and resetting version=1
    for label, kitchen_slug, category, state, weight_kg, purity_score, contaminants, grade, fix_hint, verdict_source in SEED_BINS:
        bin_id = deterministic_bin_id(kitchen_slug, category)
        kitchen_id = deterministic_kitchen_id(kitchen_slug)
        last_verified_at = now_utc if state in (BinState.VERIFIED_PURE, BinState.CONTAMINATED_LOCKED) else None
        stmt = pg_insert(Bin).values(
            id=bin_id,
            kitchen_id=kitchen_id,
            category=category,
            label=label,
            state=state,
            weight_kg=weight_kg,
            purity_score=purity_score,
            contaminants=contaminants,
            grade=grade,
            fix_hint=fix_hint,
            verdict_source=verdict_source,
            last_image_hash=None,
            last_verified_at=last_verified_at,
            qc_started_at=None,
            qc_prev_state=None,
            order_id=None,
            locked_weight_kg=None,
            version=1,
            updated_at=now_utc,
        )
        stmt = stmt.on_conflict_do_update(
            index_elements=[Bin.id],
            set_={
                "kitchen_id": stmt.excluded.kitchen_id,
                "category": stmt.excluded.category,
                "label": stmt.excluded.label,
                "state": stmt.excluded.state,
                "weight_kg": stmt.excluded.weight_kg,
                "purity_score": stmt.excluded.purity_score,
                "contaminants": stmt.excluded.contaminants,
                "grade": stmt.excluded.grade,
                "fix_hint": stmt.excluded.fix_hint,
                "verdict_source": stmt.excluded.verdict_source,
                "last_image_hash": None,
                "last_verified_at": stmt.excluded.last_verified_at,
                "qc_started_at": None,
                "qc_prev_state": None,
                "order_id": None,
                "locked_weight_kg": None,
                "version": 1,
                "updated_at": now_utc,
            },
        )
        await session.execute(stmt)

    # Step 5: delete orders after bins no longer reference any order_id
    await session.execute(delete(Order))

    # Step 6: insert genesis audit_log entries for all 16 bins
    for _, kitchen_slug, category, state, weight_kg, *_ in SEED_BINS:
        bin_id = deterministic_bin_id(kitchen_slug, category)
        meta = {"seed": "true", "weight_kg": f"{weight_kg:.2f}"}
        digest = compute_audit_hash(
            prev_hash=GENESIS_PREV_HASH,
            bin_id=bin_id,
            seq=1,
            from_state=None,
            to_state=state.value,
            actor=Actor.SYSTEM.value,
            meta=meta,
            created_at=now_utc,
        )
        session.add(
            AuditLog(
                bin_id=bin_id,
                seq=1,
                from_state=None,
                to_state=state,
                actor=Actor.SYSTEM,
                meta=meta,
                prev_hash=GENESIS_PREV_HASH,
                hash=digest,
                created_at=now_utc,
            )
        )

    # Step 7: insert K01 FreshPressery Cafe historical wallet rows
    k01_id = deterministic_kitchen_id("freshpressery-cafe")
    session.add_all(
        [
            WalletTransaction(
                id=uuid4(),
                kitchen_id=k01_id,
                order_id=None,
                bin_id=None,
                type=WalletTxnType.PAYOUT,
                amount_inr=Decimal("1245.00"),
                kg=Decimal("83.00"),
                note="seed history",
                created_at=now_utc,
            ),
            WalletTransaction(
                id=uuid4(),
                kitchen_id=k01_id,
                order_id=None,
                bin_id=None,
                type=WalletTxnType.DISPOSAL_SAVING,
                amount_inr=Decimal("332.00"),
                kg=Decimal("83.00"),
                note="seed history",
                created_at=now_utc,
            ),
        ]
    )


async def seed_if_empty(session: AsyncSession) -> bool:
    # Run restore_seed_state only when the kitchens table has zero rows
    kitchen_count = await session.scalar(select(func.count()).select_from(Kitchen))
    if kitchen_count == 0:
        await restore_seed_state(session)
        return True
    return False
