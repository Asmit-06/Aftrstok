import asyncio
from decimal import Decimal
import os
from uuid import uuid4

from httpx import ASGITransport, AsyncClient
import pytest

from app.config import get_settings
from app.core.db import dispose_engine, get_session_factory
from app.core.geo import (
    GeoWaypoint,
    format_osrm_coord,
    haversine_km,
    nearest_neighbor_route,
    to_geojson_point,
)
from app.core.security import sign_bin_id
from app.main import create_app
from app.models.bin import Bin
from app.models.enums import BinCategory, BinState
from app.models.kitchen import Kitchen
from app.modules.orders.pooling import select_bins
from app.modules.routing.osrm_client import OsrmTripResult
from app.modules.system.seed import (
    deterministic_bin_id,
    deterministic_buyer_id,
    deterministic_kitchen_id,
    restore_seed_state,
)


def test_geo_helpers_and_nearest_neighbor_fallback() -> None:
    # Axis-order helpers convert (lat, lng) -> (lng,lat) and [lng, lat]
    assert format_osrm_coord(12.9352, 77.6245) == "77.624500,12.935200"
    assert to_geojson_point(12.9352, 77.6245) == [77.6245, 12.9352]
    assert haversine_km(12.9352, 77.6245, 12.9352, 77.6245) == 0.0

    buyer_lat, buyer_lng = 13.0285, 77.5197
    near_wp = GeoWaypoint(stop_id=uuid4(), lat=13.0035, lng=77.5646)
    far_wp = GeoWaypoint(stop_id=uuid4(), lat=12.9116, lng=77.6474)
    ordered, dist_km, dur_min, geom = nearest_neighbor_route(
        [near_wp, far_wp],
        buyer_lat,
        buyer_lng,
    )
    assert ordered[0].stop_id == far_wp.stop_id
    assert ordered[1].stop_id == near_wp.stop_id
    assert dist_km > 0
    assert dur_min > 0
    assert geom["type"] == "LineString"
    assert len(geom["coordinates"]) == 3
    assert geom["coordinates"][-1] == [77.5197, 13.0285]


def test_spatial_pooling_tiebreak_and_shortfall() -> None:
    k_same = Kitchen(
        id=uuid4(),
        slug="k-same",
        name="Same Kitchen",
        area="Area",
        lat=12.95,
        lng=77.60,
    )
    b_light = Bin(
        id=uuid4(),
        kitchen_id=k_same.id,
        category=BinCategory.CITRUS_PEEL,
        label="Light",
        state=BinState.VERIFIED_PURE,
        weight_kg=Decimal("8.00"),
    )
    b_heavy = Bin(
        id=uuid4(),
        kitchen_id=k_same.id,
        category=BinCategory.CITRUS_PEEL,
        label="Heavy",
        state=BinState.VERIFIED_PURE,
        weight_kg=Decimal("12.00"),
    )

    res = select_bins(
        [(b_light, k_same), (b_heavy, k_same)],
        buyer_lat=13.00,
        buyer_lng=77.55,
        required_kg=Decimal("10.00"),
    )
    assert res.sufficient is True
    assert res.bins_locked == 1
    assert res.selected[0].bin_row.id == b_heavy.id
    assert res.pooled_kg == Decimal("12.00")

    short_res = select_bins(
        [(b_light, k_same), (b_heavy, k_same)],
        buyer_lat=13.00,
        buyer_lng=77.55,
        required_kg=Decimal("25.00"),
    )
    assert short_res.sufficient is False
    assert short_res.available_kg == Decimal("20.00")
    assert short_res.shortfall_kg == Decimal("5.00")


@pytest.mark.skipif(
    os.getenv("RUN_PG_TESTS") != "1",
    reason="Set RUN_PG_TESTS=1 with a migrated PostgreSQL instance to run Phase 3 integration tests",
)
@pytest.mark.asyncio
async def test_phase3_pool_order_route_and_fallback(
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

    k01_id = deterministic_kitchen_id("freshpressery-cafe")
    bin01_id = deterministic_bin_id("freshpressery-cafe", BinCategory.CITRUS_PEEL)
    buyer_id = deterministic_buyer_id("greenpeel-naturals")
    sig01 = sign_bin_id(bin01_id, settings.QR_HMAC_SECRET)

    app = create_app()
    transport = ASGITransport(app=app)

    async with AsyncClient(transport=transport, base_url="http://test") as client:
        # 1. Pool summary on fresh seed lists all 3 categories with exact totals
        pool_resp = await client.get("/api/v1/pool/summary")
        assert pool_resp.status_code == 200
        cats = {c["category"]: c for c in pool_resp.json()["categories"]}
        assert cats["CITRUS_PEEL"]["available_kg"] == 35.0
        assert cats["COFFEE_GROUNDS"]["available_kg"] == 40.0
        assert cats["USED_OIL"]["available_kg"] == 65.5

        # 2. Validation error on extra field / over-limit kg
        bad_order = await client.post(
            "/api/v1/orders",
            json={
                "buyer_id": str(buyer_id),
                "category": "CITRUS_PEEL",
                "required_kg": 50.0,
                "unexpected": 1,
            },
        )
        assert bad_order.status_code == 422
        assert bad_order.json()["error"]["code"] == "VALIDATION_ERROR"

        # 3. Ordering 50 kg citrus on fresh seed -> 409 INSUFFICIENT_SUPPLY (shortfall 15.0)
        short_order = await client.post(
            "/api/v1/orders",
            json={
                "buyer_id": str(buyer_id),
                "category": "CITRUS_PEEL",
                "required_kg": 50.0,
            },
        )
        assert short_order.status_code == 409
        err = short_order.json()["error"]
        assert err["code"] == "INSUFFICIENT_SUPPLY"
        assert err["details"] == {"available_kg": 35.0, "shortfall_kg": 15.0}

        # 4. POS sync + verify Bin #01 (15.04 kg) -> citrus pool becomes 50.04 kg
        await client.post(
            "/api/v1/pos/sync",
            headers={"Idempotency-Key": f"p3-pos-{uuid4()}"},
            json={
                "kitchen_id": str(k01_id),
                "items": [{"item_code": "fresh_orange_juice", "quantity": 94}],
            },
        )
        v_resp = await client.post(
            f"/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "citrus_clean"},
        )
        assert v_resp.status_code == 200

        # 5. Now ordering 50 kg citrus succeeds with exact golden-path totals + LOCAL_FALLBACK
        ok_order = await client.post(
            "/api/v1/orders",
            json={
                "buyer_id": str(buyer_id),
                "category": "CITRUS_PEEL",
                "required_kg": 50.0,
            },
        )
        assert ok_order.status_code == 201
        o_data = ok_order.json()
        assert o_data["order"]["status"] == "ROUTED"
        assert o_data["order"]["pooled_kg"] == 50.04
        assert o_data["order"]["bin_count"] == 4
        assert o_data["totals"]["buyer_total_inr"] == 1000.8
        assert o_data["totals"]["kitchen_payout_total_inr"] == 750.6
        assert o_data["totals"]["platform_margin_inr"] == 250.2
        assert o_data["route"]["source"] == "LOCAL_FALLBACK"
        assert o_data["route"]["geometry"]["type"] == "LineString"
        assert o_data["engine_telemetry"]["bins_locked"] == 4

        order_id = o_data["order"]["id"]

        # 6. Pool summary still returns CITRUS_PEEL as 0.0 when empty
        pool_after = await client.get("/api/v1/pool/summary")
        cats_after = {c["category"]: c for c in pool_after.json()["categories"]}
        assert cats_after["CITRUS_PEEL"]["available_kg"] == 0.0
        assert cats_after["CITRUS_PEEL"]["bin_count"] == 0

        # 7. GET /orders/{id} and GET /orders/{id}/route
        get_order = await client.get(f"/api/v1/orders/{order_id}")
        assert get_order.status_code == 200
        assert get_order.json()["order"]["id"] == order_id

        get_route = await client.get(f"/api/v1/orders/{order_id}/route")
        assert get_route.status_code == 200
        r_data = get_route.json()
        assert r_data["source"] == "LOCAL_FALLBACK"
        assert [s["sequence_no"] for s in r_data["stops"]] == [1, 2, 3, 4]
        assert "co2_saved_kg_estimated" in r_data

    await dispose_engine()


@pytest.mark.skipif(
    os.getenv("RUN_PG_TESTS") != "1",
    reason="Set RUN_PG_TESTS=1 with a migrated PostgreSQL instance to run Phase 3 integration tests",
)
@pytest.mark.asyncio
async def test_phase3_concurrent_orders_and_osrm_source(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    await dispose_engine()
    factory = get_session_factory()
    async with factory() as session:
        async with session.begin():
            await restore_seed_state(session)

    settings = get_settings()
    monkeypatch.setattr(settings, "FORCE_OSRM_FALLBACK", False)

    async def fake_osrm_trip(stops, dest_lat, dest_lng, s):
        return OsrmTripResult(
            ordered_stops=list(reversed(stops)),
            distance_km=18.4,
            duration_min=34.5,
            geometry={
                "type": "LineString",
                "coordinates": [[wp.lng, wp.lat] for wp in reversed(stops)] + [[dest_lng, dest_lat]],
            },
        )

    monkeypatch.setattr("app.modules.routing.service.fetch_osrm_trip", fake_osrm_trip)

    buyer_id = str(deterministic_buyer_id("greenpeel-naturals"))
    payload = {
        "buyer_id": buyer_id,
        "category": "CITRUS_PEEL",
        "required_kg": 30.0,
    }
    app = create_app()
    transport = ASGITransport(app=app)

    async with AsyncClient(transport=transport, base_url="http://test") as client:
        r1, r2 = await asyncio.gather(
            client.post("/api/v1/orders", json=payload),
            client.post("/api/v1/orders", json=payload),
        )

    statuses = sorted([r1.status_code, r2.status_code])
    assert statuses == [201, 409]
    winner = r1 if r1.status_code == 201 else r2
    loser = r1 if r1.status_code == 409 else r2
    assert winner.json()["route"]["source"] == "OSRM"
    assert loser.json()["error"]["code"] == "INSUFFICIENT_SUPPLY"

    await dispose_engine()
