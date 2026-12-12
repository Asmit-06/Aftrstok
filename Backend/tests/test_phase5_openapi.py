from httpx import ASGITransport, AsyncClient
import pytest

from app.main import create_app

EXPECTED_TAGS = {
    "Kitchens",
    "Bins & Scan",
    "POS",
    "Pool",
    "Orders",
    "Ledger & Wallet",
    "System",
}

EXPECTED_OPERATION_IDS = {
    "get_kitchen_bins",
    "scan_bin",
    "confirm_bin_pickup",
    "sync_pos_sales",
    "verify_bin_purity",
    "get_pool_summary",
    "create_order",
    "get_order",
    "get_order_route",
    "get_kitchen_wallet",
    "get_kitchen_esg_report",
    "verify_bin_ledger",
    "get_system_health",
    "reset_demo",
}


@pytest.mark.asyncio
async def test_openapi_docs_tags_examples_and_operation_ids() -> None:
    app = create_app()
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        docs_resp = await client.get("/docs")
        assert docs_resp.status_code == 200

        schema_resp = await client.get("/openapi.json")
        assert schema_resp.status_code == 200

    schema = schema_resp.json()
    found_tags: set[str] = set()
    found_op_ids: set[str] = set()

    for path_item in schema["paths"].values():
        for operation in path_item.values():
            found_tags.update(operation.get("tags", []))
            op_id = operation.get("operationId")
            if op_id:
                found_op_ids.add(op_id)
            assert operation.get("summary")

    assert EXPECTED_TAGS.issubset(found_tags)
    assert EXPECTED_OPERATION_IDS.issubset(found_op_ids)

    # Verify schema examples exist for key endpoints
    schemas = schema["components"]["schemas"]
    assert "example" in schemas["PosSyncRequest"]
    assert "example" in schemas["CreateOrderRequest"]
    assert "example" in schemas["PoolSummaryResponse"]
    assert "example" in schemas["ScanResponse"]
    assert "example" in schemas["VerifyResponse"]
    assert "example" in schemas["LedgerVerifyResponse"]
