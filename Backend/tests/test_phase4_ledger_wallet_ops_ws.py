from datetime import datetime, timedelta, timezone
import os
from uuid import uuid4

from fastapi.testclient import TestClient
from httpx import ASGITransport, AsyncClient
import pytest
from sqlalchemy import select, update
from starlette.websockets import WebSocketDisconnect

from app.config import get_settings
from app.core.context import RequestContext
from app.core.db import dispose_engine, get_session_factory, unit_of_work
from app.core.hub import hub
from app.core.security import rate_limiter, sign_bin_id
from app.core.telemetry import telemetry
from app.main import create_app
from app.models.audit import AuditLog
from app.models.bin import Bin
from app.models.enums import Actor, BinCategory, BinState
from app.modules.bins.state_machine import transition
from app.modules.system.seed import (
    deterministic_bin_id,
    deterministic_buyer_id,
    deterministic_kitchen_id,
    restore_seed_state,
)
from app.modules.system.sweeper import sweep_stuck_qc_bins


def test_websocket_hello_logs_replay_origin_and_cap(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    app = create_app()
    settings = get_settings()
    telemetry.emit("HMAC-AUTH", "GET /api/v1/scan/123?sig=secret123")

    with TestClient(app) as client:
        # 1. /ws/events sends HELLO immediately on connect
        with client.websocket_connect("/api/v1/ws/events") as ws:
            hello = ws.receive_json()
            assert hello["event"] == "HELLO"
            assert "server_time" in hello["data"]
            ws.send_text("PONG")

        # 2. /system/logs/stream replays recent telemetry without leaking sig=
        with client.websocket_connect("/api/v1/system/logs/stream") as ws:
            first_line = ws.receive_json()
            assert "component" in first_line
            assert "secret123" not in str(first_line)

        # 3. Origin check rejects disallowed Origin when APP_ENV != dev/test
        monkeypatch.setattr(settings, "APP_ENV", "demo")
        with pytest.raises(WebSocketDisconnect) as exc_info:
            with client.websocket_connect(
                "/api/v1/ws/events",
                headers={"Origin": "https://evil.example"},
            ):
                pass
        assert exc_info.value.code == 1008

        # 4. Enforce 10 concurrent connections per IP cap -> 11th rejected with 1013
        monkeypatch.setattr(settings, "APP_ENV", "test")
        sockets = []
        try:
            for _ in range(10):
                ws = client.websocket_connect("/api/v1/ws/events")
                ws.__enter__()
                ws.receive_json()
                sockets.append(ws)

            with pytest.raises(WebSocketDisconnect) as cap_exc:
                with client.websocket_connect("/api/v1/ws/events"):
                    pass
            assert cap_exc.value.code == 1013
        finally:
            for ws in sockets:
                ws.__exit__(None, None, None)
            assert hub._total_connections == 0


@pytest.mark.skipif(
    os.getenv("RUN_PG_TESTS") != "1",
    reason="Set RUN_PG_TESTS=1 with a migrated PostgreSQL instance to run Phase 4 integration tests",
)
@pytest.mark.asyncio
async def test_phase4_ledger_tamper_wallet_esg_reset_and_sweeper(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    await dispose_engine()
    factory = get_session_factory()
    async with factory() as session:
        async with session.begin():
            await restore_seed_state(session)

    settings = get_settings()
    monkeypatch.setattr(settings, "FORCE_AI_FALLBACK", True)
    monkeypatch.setattr(settings, "FORCE_OSRM_FALLBACK", True)
    monkeypatch.setattr(settings, "RESET_ENABLED", True)

    k01_id = deterministic_kitchen_id("freshpressery-cafe")
    bin01_id = deterministic_bin_id("freshpressery-cafe", BinCategory.CITRUS_PEEL)
    bin16_id = deterministic_bin_id("techpark-canteen", BinCategory.CITRUS_PEEL)
    buyer_id = deterministic_buyer_id("greenpeel-naturals")
    sig01 = sign_bin_id(bin01_id, settings.QR_HMAC_SECRET)

    app = create_app()
    transport = ASGITransport(app=app)

    async with AsyncClient(transport=transport, base_url="http://test") as client:
        # 1. Health reports warming_up -> ready
        app.state.ready = False
        h1 = await client.get("/api/v1/system/health")
        assert h1.status_code == 200
        assert h1.json()["status"] == "warming_up"

        app.state.ready = True
        h2 = await client.get("/api/v1/system/health")
        assert h2.status_code == 200
        assert h2.json()["status"] == "ready"
        assert h2.json()["ai"] == "forced_fallback"
        assert h2.json()["routing"] == "fallback"

        # 2. Run golden path up to order completion to verify wallet (1470.60 / 392.16)
        await client.post(
            "/api/v1/pos/sync",
            headers={"Idempotency-Key": f"p4-pos-{uuid4()}"},
            json={
                "kitchen_id": str(k01_id),
                "items": [{"item_code": "fresh_orange_juice", "quantity": 94}],
            },
        )
        await client.post(
            f"/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "citrus_clean"},
        )
        order_resp = await client.post(
            "/api/v1/orders",
            json={
                "buyer_id": str(buyer_id),
                "category": "CITRUS_PEEL",
                "required_kg": 50.0,
            },
        )
        assert order_resp.status_code == 201
        stops = order_resp.json()["breakdown"]
        assert len(stops) == 4

        for stop in stops:
            b_id = stop["bin_id"]
            b_sig = sign_bin_id(b_id if not isinstance(b_id, str) else __import__("uuid").UUID(b_id), settings.QR_HMAC_SECRET)
            p_resp = await client.post(f"/api/v1/scan/{b_id}/pickup?sig={b_sig}")
            assert p_resp.status_code == 200

        # 3. Wallet totals match exact golden-path values
        wallet_resp = await client.get(f"/api/v1/kitchens/{k01_id}/wallet")
        assert wallet_resp.status_code == 200
        w = wallet_resp.json()
        assert w["balance_inr"] == 1470.6
        assert w["total_earned_inr"] == 1470.6
        assert w["disposal_fees_saved_inr"] == 392.16
        assert w["kg_diverted_total"] == 98.04

        # 4. ESG report includes SAMPLE label and valid per-bin chain proofs
        esg_resp = await client.get(f"/api/v1/kitchens/{k01_id}/esg-report")
        assert esg_resp.status_code == 200
        esg = esg_resp.json()
        assert esg["document_label"] == "SAMPLE"
        assert "not an official" in esg["disclaimer"].lower()
        assert len(esg["bins"]) == 3
        assert all(b["valid"] is True for b in esg["bins"])

        # 5. Ledger verify passes before tampering, then catches tampered meta at exact seq
        lv_ok = await client.get(f"/api/v1/bins/{bin01_id}/ledger/verify")
        assert lv_ok.status_code == 200
        assert lv_ok.json()["valid"] is True
        assert lv_ok.json()["broken_at_seq"] is None

        async with factory() as session:
            async with session.begin():
                await session.execute(
                    update(AuditLog)
                    .where(AuditLog.bin_id == bin01_id, AuditLog.seq == 2)
                    .values(meta={"tampered": "true"})
                )

        lv_bad = await client.get(f"/api/v1/bins/{bin01_id}/ledger/verify")
        assert lv_bad.status_code == 200
        assert lv_bad.json()["valid"] is False
        assert lv_bad.json()["broken_at_seq"] == 2

        # 6. Sweeper reverts stuck QC_PENDING bins back to qc_prev_state (FILLING and CONTAMINATED_LOCKED)
        async with factory() as session:
            ctx = RequestContext(session=session, request_id="p4-sweep-setup")
            async with unit_of_work(ctx, advisory_lock=True):
                b16 = await session.scalar(
                    select(Bin).where(Bin.id == bin16_id).with_for_update()
                )
                assert b16 is not None and b16.state == BinState.CONTAMINATED_LOCKED
                await transition(ctx, b16, BinState.QC_PENDING, Actor.KITCHEN_SCAN)
                await session.execute(
                    update(Bin)
                    .where(Bin.id == bin16_id)
                    .values(qc_started_at=datetime.now(timezone.utc) - timedelta(seconds=60))
                )

        reverted = await sweep_stuck_qc_bins(settings)
        assert reverted == 1
        async with factory() as session:
            b16_after = await session.scalar(select(Bin).where(Bin.id == bin16_id))
            assert b16_after is not None
            assert b16_after.state == BinState.CONTAMINATED_LOCKED
            assert b16_after.contaminants == ["plastic_wrapper"]

        # 7. Reset-demo restores seed state in < 1 s, and enforces RESET_ENABLED & 3/min limit
        reset_resp = await client.post("/api/v1/system/reset-demo")
        assert reset_resp.status_code == 200
        assert reset_resp.json()["reset"] is True
        assert reset_resp.json()["duration_ms"] < 1000

        pool_restored = await client.get("/api/v1/pool/summary")
        cats = {c["category"]: c for c in pool_restored.json()["categories"]}
        assert cats["CITRUS_PEEL"]["available_kg"] == 35.0

        monkeypatch.setattr(settings, "RESET_ENABLED", False)
        disabled_resp = await client.post("/api/v1/system/reset-demo")
        assert disabled_resp.status_code == 403
        assert disabled_resp.json()["error"]["code"] == "RESET_DISABLED"

        # Test 3/min rate limit on /reset-demo
        monkeypatch.setattr(settings, "RESET_ENABLED", True)
        rate_limiter.reset()
        app.state.enforce_rate_limit_in_tests = True
        try:
            for _ in range(3):
                ok_r = await client.post("/api/v1/system/reset-demo")
                assert ok_r.status_code == 200
            r4 = await client.post("/api/v1/system/reset-demo")
            assert r4.status_code == 429
            assert r4.json()["error"]["code"] == "RATE_LIMITED"
            assert "Retry-After" in r4.headers
        finally:
            app.state.enforce_rate_limit_in_tests = False
            rate_limiter.reset()

    await dispose_engine()
