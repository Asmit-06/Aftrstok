from datetime import datetime, timezone
from decimal import Decimal
import os
from uuid import uuid4

from httpx import ASGITransport, AsyncClient
import pytest
from sqlalchemy import func, select, text
from sqlalchemy.exc import IntegrityError

from app.config import get_settings
from app.core.context import RequestContext
from app.core.db import dispose_engine, get_session_factory, unit_of_work
from app.core.security import sign_bin_id
from app.main import create_app
from app.models.audit import AuditLog
from app.models.bin import Bin
from app.models.buyer import Buyer
from app.models.enums import Actor, BinCategory, BinState, OrderStatus, WalletTxnType
from app.models.kitchen import Kitchen
from app.models.order import Order, OrderStop
from app.models.wallet import WalletTransaction
from app.modules.bins.state_machine import transition
from app.modules.ledger.service import verify_bin_chain
from app.modules.system.seed import deterministic_bin_id, deterministic_buyer_id, deterministic_kitchen_id, restore_seed_state

pytestmark = pytest.mark.skipif(
    os.getenv("RUN_PG_TESTS") != "1",
    reason="Set RUN_PG_TESTS=1 with a migrated PostgreSQL instance to run DB integration tests",
)


@pytest.mark.asyncio
async def test_postgres_seed_invariants_and_constraints() -> None:
    await dispose_engine()
    factory = get_session_factory()
    async with factory() as session:
        async with session.begin():
            await restore_seed_state(session)

        # Verify zero native Postgres enum types
        enum_types = (
            await session.execute(text("SELECT typname FROM pg_type WHERE typtype = 'e'"))
        ).fetchall()
        assert enum_types == []

        # Verify counts and derived pool totals
        assert await session.scalar(select(func.count()).select_from(Kitchen)) == 12
        assert await session.scalar(select(func.count()).select_from(Buyer)) == 3
        assert await session.scalar(select(func.count()).select_from(Bin)) == 16
        assert await session.scalar(select(func.count()).select_from(AuditLog)) == 16

        pool_rows = (
            await session.execute(
                select(Bin.category, func.sum(Bin.weight_kg), func.count())
                .where(Bin.state == BinState.VERIFIED_PURE)
                .group_by(Bin.category)
            )
        ).all()
        pool_map = {cat: (Decimal(str(kg)), cnt) for cat, kg, cnt in pool_rows}
        assert pool_map[BinCategory.CITRUS_PEEL] == (Decimal("35.00"), 3)
        assert pool_map[BinCategory.COFFEE_GROUNDS] == (Decimal("40.00"), 5)
        assert pool_map[BinCategory.USED_OIL] == (Decimal("65.50"), 2)

        # Verify every genesis audit chain round-trips cleanly
        bin_ids = (await session.scalars(select(Bin.id))).all()
        for bid in bin_ids:
            valid, count, latest_hash, broken = await verify_bin_chain(session, bid)
            assert valid is True
            assert count == 1
            assert latest_hash is not None
            assert broken is None

        # Verify CHECK constraint ck_bins_empty_has_no_weight rejects invalid state/weight
        k01_id = deterministic_kitchen_id("freshpressery-cafe")
        with pytest.raises(IntegrityError):
            async with session.begin_nested():
                session.add(
                    Bin(
                        id=uuid4(),
                        kitchen_id=k01_id,
                        category=BinCategory.CITRUS_PEEL,
                        label="Invalid",
                        state=BinState.EMPTY_SANITIZED,
                        weight_kg=Decimal("5.00"),
                    )
                )
                await session.flush()

    await dispose_engine()


@pytest.mark.asyncio
async def test_postgres_phase1_transitions_scan_and_pickup_e2e() -> None:
    await dispose_engine()
    settings = get_settings()
    factory = get_session_factory()
    k01_id = deterministic_kitchen_id("freshpressery-cafe")
    bin01_id = deterministic_bin_id("freshpressery-cafe", BinCategory.CITRUS_PEEL)
    buyer_id = deterministic_buyer_id("greenpeel-naturals")

    async with factory() as session:
        async with session.begin():
            await restore_seed_state(session)

        # Simulate POS -> QC_PENDING -> VERIFIED_PURE -> LOCKED_IN_POOL via state_machine.transition()
        ctx = RequestContext(session=session, request_id="pg-e2e-1")
        async with unit_of_work(ctx, advisory_lock=True):
            bin_row = await session.scalar(
                select(Bin).where(Bin.id == bin01_id).with_for_update()
            )
            await transition(
                ctx,
                bin_row,
                BinState.FILLING,
                Actor.POS_WEBHOOK,
                meta={"weight_kg": "15.04"},
                updates={"weight_kg": Decimal("15.04")},
            )
            await transition(
                ctx,
                bin_row,
                BinState.QC_PENDING,
                Actor.KITCHEN_SCAN,
                meta={"image_hash": "abc123"},
            )
            await transition(
                ctx,
                bin_row,
                BinState.VERIFIED_PURE,
                Actor.AI_GATEKEEPER,
                meta={"purity_score": "98.40"},
                updates={
                    "purity_score": Decimal("98.40"),
                    "grade": "COSMETIC_GRADE_A",
                    "last_verified_at": datetime.now(timezone.utc),
                },
            )

            order_id = uuid4()
            order = Order(
                id=order_id,
                buyer_id=buyer_id,
                category=BinCategory.CITRUS_PEEL,
                required_kg=Decimal("15.00"),
                pooled_kg=Decimal("15.04"),
                bin_count=1,
                status=OrderStatus.ROUTED,
                buyer_price_per_kg=Decimal("20.00"),
                kitchen_payout_per_kg=Decimal("15.00"),
                disposal_fee_per_kg=Decimal("4.00"),
                buyer_total_inr=Decimal("300.80"),
                kitchen_payout_total_inr=Decimal("225.60"),
                telemetry={"bins_considered": 1, "bins_locked": 1, "radius_km": 10.0, "lock_ms": 1},
            )
            session.add(order)
            await session.flush()

            await transition(
                ctx,
                bin_row,
                BinState.LOCKED_IN_POOL,
                Actor.BUYER_ORDER,
                meta={"order_id": str(order_id), "locked_weight_kg": "15.04"},
                updates={"order_id": order_id, "locked_weight_kg": Decimal("15.04")},
            )
            session.add(
                OrderStop(
                    id=uuid4(),
                    order_id=order_id,
                    bin_id=bin01_id,
                    kitchen_id=k01_id,
                    weight_kg=Decimal("15.04"),
                    sequence_no=1,
                    out_of_sequence=False,
                )
            )

    # Exercise HTTP endpoints against real PostgreSQL
    app = create_app()
    sig = sign_bin_id(bin01_id, settings.QR_HMAC_SECRET)
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        health_resp = await client.get("/api/v1/system/health")
        assert health_resp.status_code == 200
        assert health_resp.json()["db"] == "ok"

        bins_resp = await client.get(f"/api/v1/kitchens/{k01_id}/bins")
        assert bins_resp.status_code == 200
        assert len(bins_resp.json()["bins"]) == 3

        scan_resp = await client.get(f"/api/v1/scan/{bin01_id}?sig={sig}")
        assert scan_resp.status_code == 200
        assert scan_resp.json()["action"] == "CONFIRM_PICKUP"

        pickup_resp = await client.post(f"/api/v1/scan/{bin01_id}/pickup?sig={sig}")
        assert pickup_resp.status_code == 200
        assert pickup_resp.json()["order_status"] == "COMPLETED"
        assert pickup_resp.json()["remaining_stops"] == 0

    # Verify audit chain and wallet payout persisted cleanly in PostgreSQL
    async with factory() as session:
        valid, count, _, broken = await verify_bin_chain(session, bin01_id)
        assert valid is True
        assert count == 7
        assert broken is None

        payout_sum = await session.scalar(
            select(func.sum(WalletTransaction.amount_inr)).where(
                WalletTransaction.kitchen_id == k01_id,
                WalletTransaction.type == WalletTxnType.PAYOUT,
            )
        )
        assert Decimal(str(payout_sum)) == Decimal("1470.60")

        bin_after = await session.scalar(select(Bin).where(Bin.id == bin01_id))
        assert bin_after.state == BinState.EMPTY_SANITIZED
        assert bin_after.weight_kg == Decimal("0.00")
        assert bin_after.order_id is None

    await dispose_engine()
