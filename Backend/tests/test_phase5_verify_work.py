import os
from uuid import uuid4

from fastapi.testclient import TestClient
from httpx import ASGITransport, AsyncClient
import pytest
from sqlalchemy import select
from starlette.websockets import WebSocketDisconnect

from app.config import get_settings
from app.core.context import RequestContext
from app.core.db import dispose_engine, get_session_factory, unit_of_work
from app.core.security import rate_limiter, sign_bin_id
from app.main import create_app
from app.models.bin import Bin
from app.models.enums import Actor, BinCategory, BinState
from app.modules.bins.state_machine import transition
from app.modules.purity.schemas import GeminiVerdictSchema
from app.modules.system.seed import (
    deterministic_bin_id,
    deterministic_kitchen_id,
    restore_seed_state,
)


@pytest.mark.asyncio
async def test_http_uniform_error_envelope_404_405_413_415_429() -> None:
    app = create_app()
    settings = get_settings()
    bin_id = uuid4()
    sig = sign_bin_id(bin_id, settings.QR_HMAC_SECRET)
    transport = ASGITransport(app=app)

    async with AsyncClient(transport=transport, base_url="http://test") as client:
        # 404 route not found uses standard error envelope
        r404 = await client.get("/api/v1/does-not-exist")
        assert r404.status_code == 404
        assert r404.json()["error"]["code"] == "NOT_FOUND"
        assert r404.json()["error"]["request_id"]

        # 405 method not allowed uses standard error envelope
        r405 = await client.delete("/api/v1/pool/summary")
        assert r405.status_code == 405
        assert r405.json()["error"]["code"] == "METHOD_NOT_ALLOWED"

        # 413 IMAGE_TOO_LARGE on > 5 MB upload
        too_big = b"\xff\xd8\xff" + (b"0" * (settings.max_upload_bytes + 1024))
        r413 = await client.post(
            f"/api/v1/scan/{bin_id}/verify?sig={sig}",
            files={"image": ("big.jpg", too_big, "image/jpeg")},
        )
        assert r413.status_code == 413
        assert r413.json()["error"]["code"] == "IMAGE_TOO_LARGE"

        # 415 UNSUPPORTED_IMAGE_TYPE on .txt renamed to .jpg
        fake_jpg = b"plain text pretending to be a jpeg " * 5
        r415 = await client.post(
            f"/api/v1/scan/{bin_id}/verify?sig={sig}",
            files={"image": ("fake.jpg", fake_jpg, "image/jpeg")},
        )
        assert r415.status_code == 415
        assert r415.json()["error"]["code"] == "UNSUPPORTED_IMAGE_TYPE"

        # 11 rapid calls to /verify -> 11th returns 429 RATE_LIMITED with Retry-After
        rate_limiter.reset()
        app.state.enforce_rate_limit_in_tests = True
        try:
            for _ in range(10):
                r_ok = await client.post(
                    f"/api/v1/scan/{bin_id}/verify?sig={sig}",
                    data={"sample_id": "invalid_sample"},
                )
                assert r_ok.status_code == 422

            r429 = await client.post(
                f"/api/v1/scan/{bin_id}/verify?sig={sig}",
                data={"sample_id": "invalid_sample"},
            )
            assert r429.status_code == 429
            assert r429.json()["error"]["code"] == "RATE_LIMITED"
            assert "Retry-After" in r429.headers
        finally:
            app.state.enforce_rate_limit_in_tests = False
            rate_limiter.reset()


def test_websocket_ping_heartbeat_drops_after_two_missed_beats(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # Speed up heartbeat interval for deterministic test execution
    monkeypatch.setattr("app.ws.router.PING_INTERVAL_SECONDS", 0.05)
    app = create_app()

    with TestClient(app) as client:
        with client.websocket_connect("/api/v1/ws/events") as ws:
            hello = ws.receive_json()
            assert hello["event"] == "HELLO"

            ping1 = ws.receive_json()
            assert ping1 == {"event": "PING"}
            ws.send_text("PONG")

            # After replying PONG, server still emits the next heartbeat PING
            ping2 = ws.receive_json()
            assert ping2 == {"event": "PING"}

            # Now miss 2 consecutive beats (no PONG sent) -> server closes with 1001
            ping3 = ws.receive_json()
            assert ping3 == {"event": "PING"}
            with pytest.raises(WebSocketDisconnect) as exc_info:
                ws.receive_json()
            assert exc_info.value.code == 1001


@pytest.mark.skipif(
    os.getenv("RUN_PG_TESTS") != "1",
    reason="Set RUN_PG_TESTS=1 with a migrated PostgreSQL instance to run PostgreSQL regression tests",
)
@pytest.mark.asyncio
async def test_stale_verification_when_reverted_between_tx1_and_tx2(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    await dispose_engine()
    factory = get_session_factory()
    async with factory() as session:
        async with session.begin():
            await restore_seed_state(session)

    settings = get_settings()
    k01_id = deterministic_kitchen_id("freshpressery-cafe")
    bin01_id = deterministic_bin_id("freshpressery-cafe", BinCategory.CITRUS_PEEL)
    sig01 = sign_bin_id(bin01_id, settings.QR_HMAC_SECRET)

    app = create_app()
    transport = ASGITransport(app=app)

    async with AsyncClient(transport=transport, base_url="http://test") as client:
        await client.post(
            "/api/v1/pos/sync",
            headers={"Idempotency-Key": f"stale-pos-{uuid4()}"},
            json={
                "kitchen_id": str(k01_id),
                "items": [{"item_code": "fresh_orange_juice", "quantity": 94}],
            },
        )

        # Simulate another session (e.g. sweeper) reverting QC_PENDING during the external AI wait
        async def fake_analyze_and_interrupt(**kwargs):
            async with factory() as other_session:
                other_ctx = RequestContext(session=other_session, request_id="interrupt")
                async with unit_of_work(other_ctx, advisory_lock=True):
                    b = await other_session.scalar(
                        select(Bin).where(Bin.id == bin01_id).with_for_update()
                    )
                    assert b is not None and b.state == BinState.QC_PENDING
                    await transition(
                        other_ctx,
                        b,
                        BinState.FILLING,
                        Actor.SYSTEM,
                        meta={"reason": "simulated_sweep"},
                    )
            return (
                GeminiVerdictSchema(
                    detected_category="CITRUS_PEEL",
                    purity_score=98.4,
                    contaminants=[],
                ),
                50,
            )

        monkeypatch.setattr(
            "app.modules.purity.service.analyze_bin_image",
            fake_analyze_and_interrupt,
        )

        resp = await client.post(
            f"/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "citrus_clean"},
        )
        assert resp.status_code == 409
        assert resp.json()["error"]["code"] == "STALE_VERIFICATION"

    await dispose_engine()


@pytest.mark.skipif(
    os.getenv("RUN_PG_TESTS") != "1",
    reason="Set RUN_PG_TESTS=1 with a migrated PostgreSQL instance to run PostgreSQL regression tests",
)
@pytest.mark.asyncio
async def test_read_rate_limits_are_scoped_per_route_and_health_is_isolated(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    await dispose_engine()
    factory = get_session_factory()
    async with factory() as session:
        async with session.begin():
            await restore_seed_state(session)

    settings = get_settings()
    monkeypatch.setattr(settings, "RATE_LIMIT_PER_MIN", 3)
    k01_id = deterministic_kitchen_id("freshpressery-cafe")
    app = create_app()
    transport = ASGITransport(app=app)

    rate_limiter.reset()
    app.state.enforce_rate_limit_in_tests = True
    try:
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            for _ in range(3):
                r_pool = await client.get("/api/v1/pool/summary")
                assert r_pool.status_code == 200

            # 4th call to /pool/summary hits 429, but other GET routes and /system/health stay 200
            r_pool_429 = await client.get("/api/v1/pool/summary")
            assert r_pool_429.status_code == 429

            r_bins = await client.get(f"/api/v1/kitchens/{k01_id}/bins")
            assert r_bins.status_code == 200

            r_health = await client.get("/api/v1/system/health")
            assert r_health.status_code == 200
    finally:
        app.state.enforce_rate_limit_in_tests = False
        rate_limiter.reset()

    await dispose_engine()
