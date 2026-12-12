import asyncio
from collections import defaultdict
from dataclasses import dataclass
from typing import Any

from fastapi import WebSocket


@dataclass(eq=False)
class _ClientConn:
    # Tracks a connected WebSocket and its source IP for per-IP caps
    websocket: WebSocket
    client_ip: str
    channel: str


class WebSocketHub:
    # In-memory WebSocket connection registry for events and telemetry logs
    MAX_PER_IP = 10
    MAX_TOTAL = 100
    SEND_TIMEOUT_SECONDS = 1.0

    def __init__(self) -> None:
        self._channels: dict[str, set[_ClientConn]] = {
            "events": set(),
            "logs": set(),
        }
        self._ip_counts: dict[str, int] = defaultdict(int)
        self._total_connections = 0

    def can_accept(self, client_ip: str) -> bool:
        # Enforce global and per-IP concurrent WebSocket limits (file 05 section 8.2)
        if self._total_connections >= self.MAX_TOTAL:
            return False
        if self._ip_counts[client_ip] >= self.MAX_PER_IP:
            return False
        return True

    def register(self, websocket: WebSocket, client_ip: str, channel: str) -> _ClientConn:
        # Register an accepted WebSocket connection in the requested channel
        conn = _ClientConn(websocket=websocket, client_ip=client_ip, channel=channel)
        self._channels[channel].add(conn)
        self._ip_counts[client_ip] += 1
        self._total_connections += 1
        return conn

    def unregister(self, conn: _ClientConn) -> None:
        # Remove a disconnected socket and decrement connection counters safely
        channel_set = self._channels.get(conn.channel)
        if channel_set and conn in channel_set:
            channel_set.remove(conn)
            self._total_connections = max(0, self._total_connections - 1)
            new_ip_count = self._ip_counts[conn.client_ip] - 1
            if new_ip_count <= 0:
                self._ip_counts.pop(conn.client_ip, None)
            else:
                self._ip_counts[conn.client_ip] = new_ip_count

    async def send_json_safe(self, conn: _ClientConn, payload: dict[str, Any]) -> bool:
        # Drop slow or broken clients after SEND_TIMEOUT_SECONDS so others are never blocked
        try:
            await asyncio.wait_for(
                conn.websocket.send_json(payload),
                timeout=self.SEND_TIMEOUT_SECONDS,
            )
            return True
        except Exception:
            self.unregister(conn)
            return False

    async def _broadcast(self, channel: str, payload: dict[str, Any]) -> None:
        # Iterate over a snapshot so dropped sockets can be removed safely
        connections = list(self._channels.get(channel, ()))
        for conn in connections:
            await self.send_json_safe(conn, payload)

    async def broadcast_event(self, payload: dict[str, Any]) -> None:
        # Broadcast a domain event to /api/v1/ws/events subscribers
        await self._broadcast("events", payload)

    async def broadcast_log(self, payload: dict[str, Any]) -> None:
        # Broadcast a telemetry log entry to /api/v1/system/logs/stream subscribers
        await self._broadcast("logs", payload)


# Single-process hub instance shared across the single Uvicorn worker
hub = WebSocketHub()
