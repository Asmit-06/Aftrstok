import asyncio
import sys

import httpx

from app.modules.system.seed import deterministic_buyer_id


async def run_concurrency_test(base_url: str) -> int:
    # Fire two simultaneous 30 kg citrus orders against a 35 kg seed pool
    buyer_id = str(deterministic_buyer_id("greenpeel-naturals"))
    payload = {
        "buyer_id": buyer_id,
        "category": "CITRUS_PEEL",
        "required_kg": 30.0,
    }
    base = base_url.rstrip("/")

    async with httpx.AsyncClient(timeout=15.0) as client:
        r1, r2 = await asyncio.gather(
            client.post(f"{base}/api/v1/orders", json=payload),
            client.post(f"{base}/api/v1/orders", json=payload),
        )

    statuses = sorted([r1.status_code, r2.status_code])
    print(f"Statuses: {statuses}")
    for idx, resp in enumerate((r1, r2), start=1):
        print(f"Response {idx}: {resp.status_code} {resp.json()}")

    if statuses != [201, 409]:
        print("FAIL: Expected one 201 and one 409 INSUFFICIENT_SUPPLY")
        return 1

    loser = r1 if r1.status_code == 409 else r2
    if loser.json().get("error", {}).get("code") != "INSUFFICIENT_SUPPLY":
        print("FAIL: 409 response did not report INSUFFICIENT_SUPPLY")
        return 1

    print("PASS: Exactly one 201 and one 409 INSUFFICIENT_SUPPLY")
    return 0


if __name__ == "__main__":
    target = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8000"
    raise SystemExit(asyncio.run(run_concurrency_test(target)))
