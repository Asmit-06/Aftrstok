from decimal import Decimal
from io import BytesIO
import os
from uuid import uuid4

from httpx import ASGITransport, AsyncClient
from PIL import Image
import pytest
from sqlalchemy import select

from app.config import get_settings
from app.core.db import dispose_engine, get_session_factory
from app.core.resilience import ai_breaker
from app.core.security import sign_bin_id
from app.main import create_app
from app.models.bin import Bin
from app.models.enums import BinCategory, BinState
from app.modules.pos.bom import calculate_waste
from app.modules.purity.schemas import GeminiVerdictSchema
from app.modules.system.seed import (
    deterministic_bin_id,
    deterministic_kitchen_id,
    restore_seed_state,
)


def _make_jpeg_bytes(color: tuple[int, int, int] = (210, 120, 30)) -> bytes:
    buf = BytesIO()
    Image.new("RGB", (64, 64), color=color).save(buf, format="JPEG")
    return buf.getvalue()


def test_bom_sum_then_round_and_ignored_items() -> None:
    totals, ignored = calculate_waste(
        [
            ("fresh_orange_juice", 94),
            ("fried_item", 1),
            ("fried_item", 1),
            ("mystery_soup", 5),
        ]
    )
    assert totals[BinCategory.CITRUS_PEEL] == Decimal("15.04")
    # 0.025 + 0.025 = 0.050 (not 0.03 + 0.03 = 0.06)
    assert totals[BinCategory.USED_OIL] == Decimal("0.05")
    assert ignored == ["mystery_soup"]


@pytest.mark.skipif(
    os.getenv("RUN_PG_TESTS") != "1",
    reason="Set RUN_PG_TESTS=1 with a migrated PostgreSQL instance to run Phase 2 integration tests",
)
@pytest.mark.asyncio
async def test_phase2_pos_sync_idempotency_and_skip_non_accepting() -> None:
    await dispose_engine()
    factory = get_session_factory()
    async with factory() as session:
        async with session.begin():
            await restore_seed_state(session)

    k01_id = deterministic_kitchen_id("freshpressery-cafe")
    k02_id = deterministic_kitchen_id("zest-juice-bar")
    app = create_app()
    transport = ASGITransport(app=app)

    async with AsyncClient(transport=transport, base_url="http://test") as client:
        # 1. Missing Idempotency-Key -> 400
        missing_hdr = await client.post(
            "/api/v1/pos/sync",
            json={
                "kitchen_id": str(k01_id),
                "items": [{"item_code": "fresh_orange_juice", "quantity": 94}],
            },
        )
        assert missing_hdr.status_code == 400
        assert missing_hdr.json()["error"]["code"] == "IDEMPOTENCY_KEY_REQUIRED"

        # 2. First sync: 94 orange juices = 15.04 kg + unknown item ignored
        idem_key = f"pos-sync-{uuid4()}"
        payload = {
            "kitchen_id": str(k01_id),
            "items": [
                {"item_code": "fresh_orange_juice", "quantity": 94},
                {"item_code": "unknown_pastry", "quantity": 3},
            ],
        }
        r1 = await client.post(
            "/api/v1/pos/sync",
            headers={"Idempotency-Key": idem_key},
            json=payload,
        )
        assert r1.status_code == 200
        d1 = r1.json()
        assert d1["replayed"] is False
        assert d1["ignored_items"] == ["unknown_pastry"]
        assert len(d1["bins_updated"]) == 1
        assert d1["bins_updated"][0]["weight_kg"] == 15.04
        assert d1["bins_updated"][0]["state"] == "FILLING"

        # 3. Replay with same key & payload -> replayed=true, no double count
        r2 = await client.post(
            "/api/v1/pos/sync",
            headers={"Idempotency-Key": idem_key},
            json=payload,
        )
        assert r2.status_code == 200
        d2 = r2.json()
        assert d2["replayed"] is True
        assert d2["bins_updated"][0]["weight_kg"] == 15.04

        # 4. Reuse same key with different payload -> 422 IDEMPOTENCY_KEY_REUSED
        r3 = await client.post(
            "/api/v1/pos/sync",
            headers={"Idempotency-Key": idem_key},
            json={
                "kitchen_id": str(k01_id),
                "items": [{"item_code": "fresh_orange_juice", "quantity": 10}],
            },
        )
        assert r3.status_code == 422
        assert r3.json()["error"]["code"] == "IDEMPOTENCY_KEY_REUSED"

        # Verify persisted bin weight in a fresh DB session after replay and key reuse rejection
        bin01_id = deterministic_bin_id("freshpressery-cafe", BinCategory.CITRUS_PEEL)
        async with factory() as verify_session:
            persisted_bin = await verify_session.scalar(select(Bin).where(Bin.id == bin01_id))
            assert persisted_bin is not None
            assert persisted_bin.weight_kg == Decimal("15.04")
            assert persisted_bin.state == BinState.FILLING

        # 5. Non-accepting bin (K02 citrus bin is VERIFIED_PURE) is skipped cleanly
        r4 = await client.post(
            "/api/v1/pos/sync",
            headers={"Idempotency-Key": f"pos-skip-{uuid4()}"},
            json={
                "kitchen_id": str(k02_id),
                "items": [{"item_code": "fresh_orange_juice", "quantity": 5}],
            },
        )
        assert r4.status_code == 200
        d4 = r4.json()
        assert d4["bins_updated"] == []
        assert len(d4["skipped"]) == 1
        assert d4["skipped"][0]["reason"] == "BIN_NOT_ACCEPTING"

    await dispose_engine()


@pytest.mark.skipif(
    os.getenv("RUN_PG_TESTS") != "1",
    reason="Set RUN_PG_TESTS=1 with a migrated PostgreSQL instance to run Phase 2 integration tests",
)
@pytest.mark.asyncio
async def test_phase2_verify_contaminated_fixed_mismatch_and_fallback(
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
    bin02_id = deterministic_bin_id("freshpressery-cafe", BinCategory.COFFEE_GROUNDS)
    bin03_id = deterministic_bin_id("freshpressery-cafe", BinCategory.USED_OIL)
    sig01 = sign_bin_id(bin01_id, settings.QR_HMAC_SECRET)
    sig02 = sign_bin_id(bin02_id, settings.QR_HMAC_SECRET)
    sig03 = sign_bin_id(bin03_id, settings.QR_HMAC_SECRET)

    app = create_app()
    transport = ASGITransport(app=app)

    # Enable FORCE_AI_FALLBACK on cached settings for deterministic fallback verification
    monkeypatch.setattr(settings, "FORCE_AI_FALLBACK", True)
    ai_breaker.record_success()

    async with AsyncClient(transport=transport, base_url="http://test") as client:
        # Sync K01 all 3 bins so we can test all 4 samples + mismatch + 503
        pos_resp = await client.post(
            "/api/v1/pos/sync",
            headers={"Idempotency-Key": f"pos-all-{uuid4()}"},
            json={
                "kitchen_id": str(k01_id),
                "items": [
                    {"item_code": "fresh_orange_juice", "quantity": 94},
                    {"item_code": "espresso_coffee", "quantity": 100},
                    {"item_code": "fried_item", "quantity": 80},
                ],
            },
        )
        assert pos_resp.status_code == 200

        # 1. Invalid sample_id -> 422 VALIDATION_ERROR
        bad_sample = await client.post(
            f"/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "../../etc/passwd"},
        )
        assert bad_sample.status_code == 422
        assert bad_sample.json()["error"]["code"] == "VALIDATION_ERROR"

        # 2. Category mismatch (coffee_clean on citrus bin01) -> 409 CATEGORY_MISMATCH + reverts to FILLING
        mismatch_resp = await client.post(
            f"/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "coffee_clean"},
        )
        assert mismatch_resp.status_code == 409
        assert mismatch_resp.json()["error"]["code"] == "CATEGORY_MISMATCH"

        # 3. Uncached custom image under FORCE_AI_FALLBACK -> 503 AI_UNAVAILABLE + reverts to FILLING
        custom_jpeg = _make_jpeg_bytes((180, 90, 20))
        unavail_resp = await client.post(
            f"/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            files={"image": ("custom.jpg", custom_jpeg, "image/jpeg")},
        )
        assert unavail_resp.status_code == 503
        assert unavail_resp.json()["error"]["code"] == "AI_UNAVAILABLE"

        # 4. Contaminated sample -> CONTAMINATED_LOCKED
        contam_resp = await client.post(
            f"/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "citrus_contaminated"},
        )
        assert contam_resp.status_code == 200
        c_data = contam_resp.json()
        assert c_data["state"] == "CONTAMINATED_LOCKED"
        assert c_data["approved"] is False
        assert c_data["contaminants"] == ["plastic_wrapper"]
        assert c_data["source"] == "FALLBACK_CACHE"
        assert c_data["replayed"] is False

        # 5. Re-sending same contaminated sample is idempotent (replayed=true)
        contam_replay = await client.post(
            f"/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "citrus_contaminated"},
        )
        assert contam_replay.status_code == 200
        assert contam_replay.json()["replayed"] is True

        # 6. Rescan with clean sample -> CONTAMINATED_LOCKED -> QC_PENDING -> VERIFIED_PURE
        clean_resp = await client.post(
            f"/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "citrus_clean"},
        )
        assert clean_resp.status_code == 200
        ok_data = clean_resp.json()
        assert ok_data["state"] == "VERIFIED_PURE"
        assert ok_data["approved"] is True
        assert ok_data["grade"] == "COSMETIC_GRADE_A"
        assert ok_data["source"] == "FALLBACK_CACHE"

        # 7. Remaining 2 demo samples (coffee_clean, oil_clean)
        coffee_resp = await client.post(
            f"/api/v1/scan/{bin02_id}/verify?sig={sig02}",
            data={"sample_id": "coffee_clean"},
        )
        assert coffee_resp.status_code == 200
        assert coffee_resp.json()["grade"] == "AGRI_GRADE_A"

        # 8. Test LIVE Gemini path on bin03, then verify DB ai_verdict_cache hit on fallback
        monkeypatch.setattr(settings, "FORCE_AI_FALLBACK", False)
        monkeypatch.setattr(settings, "GEMINI_API_KEY", "fake-gemini-key")

        async def fake_gemini_once(**kwargs):
            return GeminiVerdictSchema(
                detected_category="USED_OIL",
                purity_score=99.1,
                contaminants=[],
                grade="BIODIESEL_GRADE_A",
                fix_hint=None,
            )

        monkeypatch.setattr("app.modules.purity.gemini_client._call_gemini_once", fake_gemini_once)
        live_jpeg = _make_jpeg_bytes((220, 175, 45))
        live_resp = await client.post(
            f"/api/v1/scan/{bin03_id}/verify?sig={sig03}",
            files={"image": ("oil.jpg", live_jpeg, "image/jpeg")},
        )
        assert live_resp.status_code == 200
        assert live_resp.json()["source"] == "LIVE"
        assert live_resp.json()["grade"] == "BIODIESEL_GRADE_A"

        # Verify a different eligible USED_OIL bin (Bin #14) hits DB ai_verdict_cache with live AI disabled
        bin14_id = deterministic_bin_id("grand-hebbal-hotel", BinCategory.USED_OIL)
        sig14 = sign_bin_id(bin14_id, settings.QR_HMAC_SECRET)
        monkeypatch.setattr(settings, "FORCE_AI_FALLBACK", True)
        cache_resp = await client.post(
            f"/api/v1/scan/{bin14_id}/verify?sig={sig14}",
            files={"image": ("oil.jpg", live_jpeg, "image/jpeg")},
        )
        assert cache_resp.status_code == 200
        cache_data = cache_resp.json()
        assert cache_data["source"] == "FALLBACK_CACHE"
        assert cache_data["approved"] is True
        assert cache_data["purity_score"] == 99.1
        assert cache_data["grade"] == "BIODIESEL_GRADE_A"
        assert cache_data["replayed"] is False

    # Verify bin01 final persisted state in DB
    async with factory() as session:
        b1 = await session.scalar(select(Bin).where(Bin.id == bin01_id))
        assert b1 is not None
        assert b1.state == BinState.VERIFIED_PURE
        assert b1.weight_kg == Decimal("15.04")

    await dispose_engine()
