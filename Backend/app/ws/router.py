import asyncio
from datetime import datetime, timezone
import json

from fastapi import APIRouter, WebSocket, WebSocketDisconnect

from app.config import Settings, get_settings
from app.core.hub import hub
from app.core.telemetry import telemetry

router = APIRouter(tags=["Realtime"])

PING_INTERVAL_SECONDS = 20.0
MAX_CLIENT_FRAME_BYTES = 256
MAX_MISSED_BEATS = 2


def _ws_client_ip(websocket: WebSocket) -> str:
    forwarded_for = websocket.headers.get("x-forwarded-for", "").strip()
    if forwarded_for:
        parts = [part.strip() for part in forwarded_for.split(",") if part.strip()]
        if parts:
            return parts[-1]
    if websocket.client and websocket.client.host:
        return websocket.client.host
    return "unknown"


def _is_origin_allowed(websocket: WebSocket, settings: Settings) -> bool:
    # Missing Origin is permitted for CLI verification scripts; browsers must match ALLOWED_ORIGINS
    origin = websocket.headers.get("origin")
    if not origin:
        return True
    if settings.APP_ENV in ("dev", "test"):
        return True
    return origin.rstrip("/") in settings.allowed_origins_list


def _is_pong_message(raw_text: str) -> bool:
    if len(raw_text.encode("utf-8")) > MAX_CLIENT_FRAME_BYTES:
        return False
    cleaned = raw_text.strip()
    if cleaned.upper() == "PONG":
        return True
    try:
        parsed = json.loads(cleaned)
        return isinstance(parsed, dict) and str(parsed.get("event", "")).upper() == "PONG"
    except ValueError:
        return False


async def _serve_readonly_stream(
    websocket: WebSocket,
    *,
    channel: str,
    initial_messages: list[dict],
    ping_interval_seconds: float | None = None,
) -> None:
    interval = ping_interval_seconds if ping_interval_seconds is not None else PING_INTERVAL_SECONDS
    settings = get_settings()
    if not _is_origin_allowed(websocket, settings):
        await websocket.close(code=1008)
        return

    client_ip = _ws_client_ip(websocket)
    if not hub.can_accept(client_ip):
        await websocket.close(code=1013)
        return

    await websocket.accept()
    conn = hub.register(websocket, client_ip, channel)
    missed_beats = 0
    awaiting_pong = False

    try:
        for msg in initial_messages:
            if not await hub.send_json_safe(conn, msg):
                return

        while True:
            deadline = asyncio.get_running_loop().time() + interval

            while True:
                remaining = deadline - asyncio.get_running_loop().time()
                if remaining <= 0:
                    break
                try:
                    raw = await asyncio.wait_for(
                        websocket.receive_text(),
                        timeout=remaining,
                    )
                    if _is_pong_message(raw):
                        awaiting_pong = False
                        missed_beats = 0
                except asyncio.TimeoutError:
                    break
                except WebSocketDisconnect:
                    return

            if awaiting_pong:
                missed_beats += 1
                if missed_beats >= MAX_MISSED_BEATS:
                    await websocket.close(code=1001)
                    return

            # Send PING every heartbeat interval to keep proxies alive
            if not await hub.send_json_safe(conn, {"event": "PING"}):
                return
            awaiting_pong = True
    except WebSocketDisconnect:
        pass
    finally:
        hub.unregister(conn)


@router.websocket("/ws/events")
async def ws_events(websocket: WebSocket) -> None:
    # Domain event stream replaying HELLO immediately on connect
    now_iso = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    hello_msg = {
        "event": "HELLO",
        "ts": now_iso,
        "data": {"server_time": now_iso},
    }
    await _serve_readonly_stream(
        websocket,
        channel="events",
        initial_messages=[hello_msg],
    )


@router.websocket("/system/logs/stream")
async def ws_logs_stream(websocket: WebSocket) -> None:
    # Telemetry terminal stream replaying up to 200 buffered lines on connect
    await _serve_readonly_stream(
        websocket,
        channel="logs",
        initial_messages=telemetry.recent(),
    )
