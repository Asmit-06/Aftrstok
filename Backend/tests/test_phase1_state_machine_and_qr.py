from datetime import datetime, timezone
from decimal import Decimal
import os
from unittest.mock import AsyncMock, MagicMock
from uuid import UUID, uuid4

from fastapi import FastAPI
from httpx import ASGITransport, AsyncClient
import pytest

# Provide deterministic test settings before importing app modules
os.environ.setdefault("APP_ENV", "test")
os.environ.setdefault("QR_HMAC_SECRET", "test-secret-key-with-at-least-32-characters")
os.environ.setdefault("PUBLIC_FRONTEND_URL", "https://loopkitchen.test")

from app.config import get_settings
from app.core.context import RequestContext
from app.core.db import get_request_context
from app.core.errors import AppError, ErrorCode
from app.core.security import sign_bin_id
from app.main import create_app
from app.models.bin import Bin
from app.models.enums import Actor, BinCategory, BinState, OrderStatus
from app.models.kitchen import Kitchen
from app.models.order import Order, OrderStop
from app.modules.bins.state_machine import ALLOWED_TRANSITIONS, reset_to_empty, transition


def _make_bin(
    *,
    state: BinState = BinState.EMPTY_SANITIZED,
    weight_kg: Decimal = Decimal("0.00"),
    purity_score: Decimal | None = None,
    qc_prev_state: BinState | None = None,
    order_id: UUID | None = None,
    locked_weight_kg: Decimal | None = None,
    version: int = 1,
) -> Bin:
    return Bin(
        id=uuid4(),
        kitchen_id=uuid4(),
        category=BinCategory.CITRUS_PEEL,
        label="Bin #01",
        state=state,
        weight_kg=weight_kg,
        purity_score=purity_score,
        contaminants=[],
        grade="COSMETIC_GRADE_A" if purity_score and purity_score >= Decimal("95") else None,
        fix_hint="Remove plastic" if state == BinState.CONTAMINATED_LOCKED else None,
        qc_started_at=datetime.now(timezone.utc) if state == BinState.QC_PENDING else None,
        qc_prev_state=qc_prev_state,
        order_id=order_id,
        locked_weight_kg=locked_weight_kg,
        version=version,
        updated_at=datetime.now(timezone.utc),
    )


def _mock_ctx(rowcount: int = 1) -> RequestContext:
    session = MagicMock()
    exec_result = MagicMock()
    exec_result.rowcount = rowcount
    session.execute = AsyncMock(return_value=exec_result)
    return RequestContext(session=session, request_id="test-req-1")


EXPECTED_TRANSITIONS: dict[tuple[BinState, BinState], set[Actor]] = {
    (BinState.EMPTY_SANITIZED, BinState.FILLING): {Actor.POS_WEBHOOK},
    (BinState.FILLING, BinState.FILLING): {Actor.POS_WEBHOOK},
    (BinState.FILLING, BinState.QC_PENDING): {Actor.KITCHEN_SCAN},
    (BinState.CONTAMINATED_LOCKED, BinState.QC_PENDING): {Actor.KITCHEN_SCAN},
    (BinState.QC_PENDING, BinState.VERIFIED_PURE): {Actor.AI_GATEKEEPER},
    (BinState.QC_PENDING, BinState.CONTAMINATED_LOCKED): {Actor.AI_GATEKEEPER, Actor.SYSTEM},
    (BinState.QC_PENDING, BinState.FILLING): {Actor.SYSTEM},
    (BinState.VERIFIED_PURE, BinState.LOCKED_IN_POOL): {Actor.BUYER_ORDER},
    (BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT): {Actor.DRIVER_SCAN},
    (BinState.IN_TRANSIT, BinState.EMPTY_SANITIZED): {Actor.SYSTEM},
}


def test_allowed_transitions_matches_expected_matrix() -> None:
    assert ALLOWED_TRANSITIONS == EXPECTED_TRANSITIONS


@pytest.mark.asyncio
async def test_all_legal_transitions_succeed_and_bump_version(monkeypatch: pytest.MonkeyPatch) -> None:
    audit_calls: list[dict] = []

    async def fake_append_audit(session, **kwargs):
        audit_calls.append(kwargs)
        return MagicMock()

    monkeypatch.setattr("app.modules.ledger.service.append_audit", fake_append_audit)

    for (from_state, to_state), actors in EXPECTED_TRANSITIONS.items():
        for actor in actors:
            qc_prev = None
            if from_state == BinState.QC_PENDING:
                qc_prev = (
                    to_state
                    if actor == Actor.SYSTEM
                    else BinState.FILLING
                )
            bin_row = _make_bin(
                state=from_state,
                weight_kg=Decimal("0.00") if from_state == BinState.EMPTY_SANITIZED else Decimal("15.04"),
                purity_score=Decimal("98.40") if from_state in {BinState.VERIFIED_PURE, BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT} else None,
                qc_prev_state=qc_prev,
                order_id=uuid4() if from_state in {BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT} else None,
                locked_weight_kg=Decimal("15.04") if from_state in {BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT} else None,
                version=3,
            )
            ctx = _mock_ctx(rowcount=1)
            updated = await transition(ctx, bin_row, to_state, actor, meta={"step": "test"})

            assert updated.state == to_state
            assert updated.version == 4
            assert ctx.events.pending[-1].event == "BIN_STATE_CHANGED"
            assert audit_calls[-1]["from_state"] == from_state
            assert audit_calls[-1]["to_state"] == to_state
            assert audit_calls[-1]["actor"] == actor


@pytest.mark.asyncio
async def test_all_illegal_transitions_raise_409() -> None:
    all_states = list(BinState)
    all_actors = list(Actor)

    for from_state in all_states:
        for to_state in all_states:
            allowed_actors = EXPECTED_TRANSITIONS.get((from_state, to_state), set())
            for actor in all_actors:
                if actor in allowed_actors:
                    continue
                bin_row = _make_bin(
                    state=from_state,
                    qc_prev_state=BinState.FILLING if from_state == BinState.QC_PENDING else None,
                )
                ctx = _mock_ctx()
                with pytest.raises(AppError) as exc_info:
                    await transition(ctx, bin_row, to_state, actor)
                assert exc_info.value.code == ErrorCode.ILLEGAL_STATE_TRANSITION
                assert exc_info.value.status_code == 409
                assert exc_info.value.details == {
                    "from": from_state.value,
                    "to": to_state.value,
                }


@pytest.mark.asyncio
async def test_qc_pending_revert_must_match_qc_prev_state() -> None:
    bin_row = _make_bin(
        state=BinState.QC_PENDING,
        weight_kg=Decimal("9.50"),
        qc_prev_state=BinState.CONTAMINATED_LOCKED,
    )
    ctx = _mock_ctx()
    with pytest.raises(AppError) as exc_info:
        await transition(ctx, bin_row, BinState.FILLING, Actor.SYSTEM)
    assert exc_info.value.code == ErrorCode.ILLEGAL_STATE_TRANSITION
    assert exc_info.value.status_code == 409


@pytest.mark.asyncio
async def test_version_guard_raises_stale_state() -> None:
    bin_row = _make_bin(state=BinState.EMPTY_SANITIZED, version=2)
    ctx = _mock_ctx(rowcount=0)
    with pytest.raises(AppError) as exc_info:
        await transition(
            ctx,
            bin_row,
            BinState.FILLING,
            Actor.POS_WEBHOOK,
            updates={"weight_kg": Decimal("15.04")},
        )
    assert exc_info.value.code == ErrorCode.STALE_STATE
    assert exc_info.value.status_code == 409


@pytest.mark.asyncio
async def test_reset_to_empty_clears_dependent_fields(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr("app.modules.ledger.service.append_audit", AsyncMock())
    order_id = uuid4()
    bin_row = _make_bin(
        state=BinState.IN_TRANSIT,
        weight_kg=Decimal("15.04"),
        purity_score=Decimal("98.40"),
        order_id=order_id,
        locked_weight_kg=Decimal("15.04"),
    )
    ctx = _mock_ctx(rowcount=1)
    updated = await reset_to_empty(ctx, bin_row, order_id)

    assert updated.state == BinState.EMPTY_SANITIZED
    assert updated.weight_kg == Decimal("0.00")
    assert updated.purity_score is None
    assert updated.contaminants == []
    assert updated.grade is None
    assert updated.order_id is None
    assert updated.locked_weight_kg is None


@pytest.mark.asyncio
async def test_scan_rejects_bad_and_missing_sig_before_db_lookup() -> None:
    app: FastAPI = create_app()
    db_called = False

    async def fail_if_db_touched():
        nonlocal db_called
        db_called = True
        raise AssertionError("DB should never be queried when signature is invalid")

    app.dependency_overrides[get_request_context] = fail_if_db_touched
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        real_looking_id = uuid4()
        r1 = await client.get(f"/api/v1/scan/{real_looking_id}?sig=invalid")
        r2 = await client.get(f"/api/v1/scan/{real_looking_id}")
        r3 = await client.post(f"/api/v1/scan/{real_looking_id}/pickup?sig=invalid")

    assert db_called is False
    for resp in (r1, r2, r3):
        assert resp.status_code == 403
        body = resp.json()
        assert body["error"]["code"] == "INVALID_QR_SIGNATURE"
        assert "request_id" in body["error"]
        assert resp.headers["Referrer-Policy"] == "no-referrer"
        assert resp.headers["X-Content-Type-Options"] == "nosniff"
        assert resp.headers["X-Frame-Options"] == "DENY"


@pytest.mark.asyncio
async def test_scan_decision_table_all_7_states(monkeypatch: pytest.MonkeyPatch) -> None:
    settings = get_settings()
    app = create_app()
    kitchen = Kitchen(
        id=uuid4(),
        slug="freshpressery-cafe",
        name="FreshPressery Cafe",
        area="Koramangala",
        lat=12.9352,
        lng=77.6245,
        pos_provider="Petpooja (simulated)",
    )
    order_id = uuid4()

    expected = [
        (BinState.EMPTY_SANITIZED, "NONE", {}),
        (BinState.FILLING, "UPLOAD_PHOTO", {"predicted_kg": 15.04}),
        (BinState.QC_PENDING, "WAIT", {}),
        (BinState.CONTAMINATED_LOCKED, "UPLOAD_PHOTO", {"purity_score": 82.0, "contaminants": [], "fix_hint": "Remove plastic"}),
        (BinState.VERIFIED_PURE, "VIEW_STATUS", {"weight_kg": 15.04, "purity_score": 98.4, "grade": "COSMETIC_GRADE_A"}),
        (BinState.LOCKED_IN_POOL, "CONFIRM_PICKUP", {"order_id": str(order_id), "stop_no": 2, "weight_kg": 15.04, "kitchen_name": "FreshPressery Cafe"}),
        (BinState.IN_TRANSIT, "NONE", {"order_id": str(order_id)}),
    ]

    for state, expected_action, expected_ctx in expected:
        bin_row = _make_bin(
            state=state,
            weight_kg=Decimal("0.00") if state == BinState.EMPTY_SANITIZED else Decimal("15.04"),
            purity_score=Decimal("82.00") if state == BinState.CONTAMINATED_LOCKED else (Decimal("98.40") if state in {BinState.VERIFIED_PURE, BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT} else None),
            qc_prev_state=BinState.FILLING if state == BinState.QC_PENDING else None,
            order_id=order_id if state in {BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT} else None,
            locked_weight_kg=Decimal("15.04") if state in {BinState.LOCKED_IN_POOL, BinState.IN_TRANSIT} else None,
        )
        bin_row.kitchen_id = kitchen.id

        stop = OrderStop(
            id=uuid4(),
            order_id=order_id,
            bin_id=bin_row.id,
            kitchen_id=kitchen.id,
            weight_kg=Decimal("15.04"),
            sequence_no=2,
            out_of_sequence=False,
        )

        class FakeSession:
            def begin(self):
                class Tx:
                    async def __aenter__(self_tx):
                        return self

                    async def __aexit__(self_tx, exc_type, exc, tb):
                        return False

                return Tx()

            async def execute(self, stmt):
                class Res:
                    def first(self_res):
                        return (bin_row, kitchen)

                return Res()

            async def scalar(self, stmt):
                return stop

        async def override_ctx():
            yield RequestContext(session=FakeSession(), request_id="scan-test")

        app.dependency_overrides[get_request_context] = override_ctx
        monkeypatch.setattr("app.core.hub.hub.broadcast_event", AsyncMock())

        sig = sign_bin_id(bin_row.id, settings.QR_HMAC_SECRET)
        transport = ASGITransport(app=app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            resp = await client.get(f"/api/v1/scan/{bin_row.id}?sig={sig}")

        assert resp.status_code == 200
        data = resp.json()
        assert data["state"] == state.value
        assert data["action"] == expected_action
        assert data["context"] == expected_ctx
        assert sig not in str(data)


@pytest.mark.asyncio
async def test_pickup_idempotency_out_of_sequence_and_completion(monkeypatch: pytest.MonkeyPatch) -> None:
    settings = get_settings()
    app = create_app()
    order_id = uuid4()
    kitchen_id = uuid4()
    bin1 = _make_bin(
        state=BinState.LOCKED_IN_POOL,
        weight_kg=Decimal("12.00"),
        purity_score=Decimal("98.50"),
        order_id=order_id,
        locked_weight_kg=Decimal("12.00"),
    )
    bin1.kitchen_id = kitchen_id
    bin2 = _make_bin(
        state=BinState.LOCKED_IN_POOL,
        weight_kg=Decimal("15.04"),
        purity_score=Decimal("98.40"),
        order_id=order_id,
        locked_weight_kg=Decimal("15.04"),
    )
    bin2.kitchen_id = kitchen_id
    if bin1.id > bin2.id:
        bin1, bin2 = bin2, bin1

    order = Order(
        id=order_id,
        buyer_id=uuid4(),
        category=BinCategory.CITRUS_PEEL,
        required_kg=Decimal("25.00"),
        pooled_kg=Decimal("27.04"),
        bin_count=2,
        status=OrderStatus.ROUTED,
        buyer_price_per_kg=Decimal("20.00"),
        kitchen_payout_per_kg=Decimal("15.00"),
        disposal_fee_per_kg=Decimal("4.00"),
        buyer_total_inr=Decimal("540.80"),
        kitchen_payout_total_inr=Decimal("405.60"),
        telemetry={},
    )
    stop1 = OrderStop(
        id=uuid4(),
        order_id=order_id,
        bin_id=bin1.id,
        kitchen_id=kitchen_id,
        weight_kg=Decimal("12.00"),
        sequence_no=1,
        picked_up_at=None,
        out_of_sequence=False,
    )
    stop2 = OrderStop(
        id=uuid4(),
        order_id=order_id,
        bin_id=bin2.id,
        kitchen_id=kitchen_id,
        weight_kg=Decimal("15.04"),
        sequence_no=2,
        picked_up_at=None,
        out_of_sequence=False,
    )

    added_rows: list = []
    broadcasts: list[dict] = []

    async def fake_append_audit(session, **kwargs):
        return MagicMock()

    async def fake_broadcast(payload: dict):
        broadcasts.append(payload)

    monkeypatch.setattr("app.modules.ledger.service.append_audit", fake_append_audit)
    monkeypatch.setattr("app.core.hub.hub.broadcast_event", fake_broadcast)

    class FakePickupSession:
        def __init__(self, target_bin: Bin) -> None:
            self.target_bin = target_bin

        def begin(self):
            class Tx:
                async def __aenter__(self_tx):
                    return self

                async def __aexit__(self_tx, exc_type, exc, tb):
                    return False

            return Tx()

        def add_all(self, rows):
            added_rows.extend(rows)

        async def flush(self):
            return None

        async def execute(self, stmt, params=None):
            res = MagicMock()
            res.rowcount = 1
            return res

        async def scalar(self, stmt):
            sql = str(stmt)
            if "FROM bins" in sql and "order_id" in sql and "SELECT bins.order_id" in sql:
                return self.target_bin.order_id
            if "FROM bins" in sql:
                return self.target_bin
            if "FROM orders" in sql:
                return order
            if "FROM order_stops" in sql and "count(" in sql.lower():
                return sum(1 for s in (stop1, stop2) if s.picked_up_at is None)
            if "FROM order_stops" in sql:
                return stop2 if self.target_bin.id == bin2.id else stop1
            if "FROM wallet_transactions" in sql:
                return sum(r.amount_inr for r in added_rows if r.type.value == "PAYOUT")
            return None

        async def scalars(self, stmt):
            sql = str(stmt)

            class Res:
                def __init__(self, items):
                    self._items = items

                def all(self):
                    return self._items

            if "FROM bins" in sql:
                return Res([bin1, bin2])
            if "FROM order_stops" in sql:
                return Res([stop1, stop2])
            return Res([])

    transport = ASGITransport(app=app)
    sig2 = sign_bin_id(bin2.id, settings.QR_HMAC_SECRET)
    sig1 = sign_bin_id(bin1.id, settings.QR_HMAC_SECRET)

    # 1. Pick up stop 2 before stop 1 -> accepted with out_of_sequence=True
    async def override_bin2():
        yield RequestContext(session=FakePickupSession(bin2), request_id="p1")

    app.dependency_overrides[get_request_context] = override_bin2
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        r_out_of_seq = await client.post(f"/api/v1/scan/{bin2.id}/pickup?sig={sig2}")

    assert r_out_of_seq.status_code == 200
    d1 = r_out_of_seq.json()
    assert d1["picked_up"] is True
    assert d1["already_confirmed"] is False
    assert d1["out_of_sequence"] is True
    assert d1["remaining_stops"] == 1
    assert d1["order_status"] == "IN_TRANSIT"
    assert bin2.state == BinState.IN_TRANSIT

    # 2. Re-sending pickup for bin2 is idempotent and does not double-pay
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        r_replay = await client.post(f"/api/v1/scan/{bin2.id}/pickup?sig={sig2}")

    assert r_replay.status_code == 200
    d2 = r_replay.json()
    assert d2["already_confirmed"] is True
    assert d2["remaining_stops"] == 1
    assert len(added_rows) == 0

    # 3. Pick up final stop (bin1) -> completes order, credits wallet, resets both bins
    async def override_bin1():
        yield RequestContext(session=FakePickupSession(bin1), request_id="p2")

    app.dependency_overrides[get_request_context] = override_bin1
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        r_final = await client.post(f"/api/v1/scan/{bin1.id}/pickup?sig={sig1}")

    assert r_final.status_code == 200
    d3 = r_final.json()
    assert d3["remaining_stops"] == 0
    assert d3["order_status"] == "COMPLETED"
    assert bin1.state == BinState.EMPTY_SANITIZED
    assert bin2.state == BinState.EMPTY_SANITIZED
    assert len(added_rows) == 4
    event_names = [e["event"] for e in broadcasts]
    assert "PICKUP_CONFIRMED" in event_names
    assert "WALLET_UPDATED" in event_names
    assert "ORDER_COMPLETED" in event_names


@pytest.mark.asyncio
async def test_kitchen_bins_returns_signed_qr_urls() -> None:
    settings = get_settings()
    app = create_app()
    kitchen = Kitchen(
        id=uuid4(),
        slug="freshpressery-cafe",
        name="FreshPressery Cafe",
        area="Koramangala",
        lat=12.9352,
        lng=77.6245,
        pos_provider="Petpooja (simulated)",
    )
    bin_row = _make_bin(state=BinState.FILLING, weight_kg=Decimal("15.04"))
    bin_row.kitchen_id = kitchen.id

    class FakeSession:
        def begin(self):
            class Tx:
                async def __aenter__(self_tx):
                    return self

                async def __aexit__(self_tx, exc_type, exc, tb):
                    return False

            return Tx()

        async def scalar(self, stmt):
            return kitchen

        async def scalars(self, stmt):
            class Res:
                def all(self_res):
                    return [bin_row]

            return Res()

    async def override_ctx():
        yield RequestContext(session=FakeSession(), request_id="kitchen-test")

    app.dependency_overrides[get_request_context] = override_ctx
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        resp = await client.get(f"/api/v1/kitchens/{kitchen.id}/bins")

    assert resp.status_code == 200
    payload = resp.json()
    expected_sig = sign_bin_id(bin_row.id, settings.QR_HMAC_SECRET)
    assert payload["kitchen"]["slug"] == "freshpressery-cafe"
    assert len(payload["bins"]) == 1
    assert payload["bins"][0]["qr_url"] == f"{settings.public_frontend_url_clean}/scan/{bin_row.id}?sig={expected_sig}"
