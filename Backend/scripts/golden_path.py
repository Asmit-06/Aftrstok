import asyncio
import sys
from urllib.parse import parse_qs, urlparse
from uuid import uuid4

import httpx

from app.models.enums import BinCategory
from app.modules.system.seed import (
    deterministic_bin_id,
    deterministic_buyer_id,
    deterministic_kitchen_id,
)


def _extract_sig(qr_url: str) -> str:
    parsed = urlparse(qr_url)
    sigs = parse_qs(parsed.query).get("sig")
    assert sigs and len(sigs[0]) >= 40, f"Missing sig in qr_url: {qr_url}"
    return sigs[0]


async def run_golden_path(base_url: str) -> int:
    base = base_url.rstrip("/")
    k01_id = str(deterministic_kitchen_id("freshpressery-cafe"))
    bin01_id = str(deterministic_bin_id("freshpressery-cafe", BinCategory.CITRUS_PEEL))
    buyer_id = str(deterministic_buyer_id("greenpeel-naturals"))

    async with httpx.AsyncClient(timeout=20.0) as client:
        # Step 1: Buyer orders 50 kg citrus -> 409 INSUFFICIENT_SUPPLY
        r1 = await client.post(
            f"{base}/api/v1/orders",
            json={"buyer_id": buyer_id, "category": "CITRUS_PEEL", "required_kg": 50.0},
        )
        assert r1.status_code == 409, f"Step 1 status {r1.status_code}: {r1.text}"
        err1 = r1.json()["error"]
        assert err1["code"] == "INSUFFICIENT_SUPPLY"
        assert err1["details"]["available_kg"] == 35.0
        assert err1["details"]["shortfall_kg"] == 15.0
        print("PASS [1/10] POST /orders -> 409 INSUFFICIENT_SUPPLY (available=35.0 kg, shortfall=15.0 kg)")

        # Step 2: POS sync 94 fresh_orange_juice on K01 -> 15.04 kg FILLING
        r2 = await client.post(
            f"{base}/api/v1/pos/sync",
            headers={"Idempotency-Key": f"gp-pos-{uuid4()}"},
            json={
                "kitchen_id": k01_id,
                "items": [{"item_code": "fresh_orange_juice", "quantity": 94}],
            },
        )
        assert r2.status_code == 200, f"Step 2 status {r2.status_code}: {r2.text}"
        d2 = r2.json()
        assert d2["bins_updated"][0]["weight_kg"] == 15.04
        assert d2["bins_updated"][0]["state"] == "FILLING"
        print("PASS [2/10] POST /pos/sync -> Bin #01 FILLING (15.04 kg)")

        # Step 3: Fetch signed QR URL and scan Bin #01 -> UPLOAD_PHOTO
        kb_resp = await client.get(f"{base}/api/v1/kitchens/{k01_id}/bins")
        assert kb_resp.status_code == 200
        bin01_info = next(b for b in kb_resp.json()["bins"] if b["id"] == bin01_id)
        sig01 = _extract_sig(bin01_info["qr_url"])

        r3 = await client.get(f"{base}/api/v1/scan/{bin01_id}?sig={sig01}")
        assert r3.status_code == 200, f"Step 3 status {r3.status_code}: {r3.text}"
        assert r3.json()["action"] == "UPLOAD_PHOTO"
        print("PASS [3/10] GET /scan/{bin01} -> action=UPLOAD_PHOTO")

        # Step 4: Verify with contaminated sample -> CONTAMINATED_LOCKED
        r4 = await client.post(
            f"{base}/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "citrus_contaminated"},
        )
        assert r4.status_code == 200, f"Step 4 status {r4.status_code}: {r4.text}"
        d4 = r4.json()
        assert d4["state"] == "CONTAMINATED_LOCKED"
        assert d4["approved"] is False
        assert "plastic_wrapper" in d4["contaminants"]
        print(f"PASS [4/10] POST /scan/{{bin01}}/verify (contaminated) -> CONTAMINATED_LOCKED ({d4['source']})")

        # Step 5: Verify with clean sample -> VERIFIED_PURE; pool == 50.04 kg
        r5 = await client.post(
            f"{base}/api/v1/scan/{bin01_id}/verify?sig={sig01}",
            data={"sample_id": "citrus_clean"},
        )
        assert r5.status_code == 200, f"Step 5 status {r5.status_code}: {r5.text}"
        d5 = r5.json()
        assert d5["state"] == "VERIFIED_PURE"
        assert d5["approved"] is True

        pool_r5 = await client.get(f"{base}/api/v1/pool/summary")
        assert pool_r5.status_code == 200
        citrus_pool = next(c for c in pool_r5.json()["categories"] if c["category"] == "CITRUS_PEEL")
        assert citrus_pool["available_kg"] == 50.04
        print(f"PASS [5/10] POST /scan/{{bin01}}/verify (clean) -> VERIFIED_PURE; pool=50.04 kg ({d5['source']})")

        # Step 6: Buyer orders 50 kg citrus -> 201, 4 bins, Rs.1000.80 / Rs.750.60 / Rs.250.20
        r6 = await client.post(
            f"{base}/api/v1/orders",
            json={"buyer_id": buyer_id, "category": "CITRUS_PEEL", "required_kg": 50.0},
        )
        assert r6.status_code == 201, f"Step 6 status {r6.status_code}: {r6.text}"
        d6 = r6.json()
        assert d6["order"]["pooled_kg"] == 50.04
        assert d6["order"]["bin_count"] == 4
        assert d6["totals"]["buyer_total_inr"] == 1000.80
        assert d6["totals"]["kitchen_payout_total_inr"] == 750.60
        assert d6["totals"]["platform_margin_inr"] == 250.20
        assert d6["route"]["geometry"]["type"] == "LineString"
        print(
            f"PASS [6/10] POST /orders -> 201 (50.04 kg, Rs.1000.80, route={d6['route']['source']})"
        )

        # Step 7: Scan Bin #01 -> CONFIRM_PICKUP
        r7 = await client.get(f"{base}/api/v1/scan/{bin01_id}?sig={sig01}")
        assert r7.status_code == 200
        assert r7.json()["action"] == "CONFIRM_PICKUP"
        print("PASS [7/10] GET /scan/{bin01} -> action=CONFIRM_PICKUP")

        # Step 8: Confirm pickup across all 4 stops -> order COMPLETED
        sig_by_bin: dict[str, str] = {}
        for stop in d6["breakdown"]:
            kid = stop["kitchen_id"]
            if stop["bin_id"] not in sig_by_bin:
                kb = await client.get(f"{base}/api/v1/kitchens/{kid}/bins")
                assert kb.status_code == 200
                for b in kb.json()["bins"]:
                    sig_by_bin[b["id"]] = _extract_sig(b["qr_url"])

        final_pickup = None
        for stop in d6["breakdown"]:
            bid = stop["bin_id"]
            p_resp = await client.post(
                f"{base}/api/v1/scan/{bid}/pickup?sig={sig_by_bin[bid]}"
            )
            assert p_resp.status_code == 200, f"Step 8 pickup failed: {p_resp.text}"
            final_pickup = p_resp.json()

        assert final_pickup is not None
        assert final_pickup["order_status"] == "COMPLETED"
        assert final_pickup["remaining_stops"] == 0
        print("PASS [8/10] POST /scan/*/pickup (4 stops) -> order_status=COMPLETED")

        # Step 9: K01 wallet == Rs.1470.60, savings == Rs.392.16, ledger valid=True
        w_resp = await client.get(f"{base}/api/v1/kitchens/{k01_id}/wallet")
        assert w_resp.status_code == 200
        w_data = w_resp.json()
        assert w_data["balance_inr"] == 1470.60, f"Unexpected balance: {w_data}"
        assert w_data["disposal_fees_saved_inr"] == 392.16, f"Unexpected savings: {w_data}"

        lv_resp = await client.get(f"{base}/api/v1/bins/{bin01_id}/ledger/verify")
        assert lv_resp.status_code == 200
        assert lv_resp.json()["valid"] is True
        print("PASS [9/10] Wallet (Rs.1470.60 / Rs.392.16) & Ledger Verify (valid=true)")

        # Step 10: Reset demo < 1 s and pool restored to 35.00 kg
        r10 = await client.post(f"{base}/api/v1/system/reset-demo")
        assert r10.status_code == 200, f"Step 10 status {r10.status_code}: {r10.text}"
        assert r10.json()["duration_ms"] < 1000

        pool_r10 = await client.get(f"{base}/api/v1/pool/summary")
        assert pool_r10.status_code == 200
        citrus_after = next(c for c in pool_r10.json()["categories"] if c["category"] == "CITRUS_PEEL")
        assert citrus_after["available_kg"] == 35.0
        print(f"PASS [10/10] POST /system/reset-demo ({r10.json()['duration_ms']} ms) -> pool restored to 35.0 kg")

    return 0


if __name__ == "__main__":
    target = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8000"
    raise SystemExit(asyncio.run(run_golden_path(target)))
