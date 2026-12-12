import asyncio
from collections import deque
from datetime import datetime, timezone
import json
import logging
import re
from typing import Any

from app.core.hub import hub

logger = logging.getLogger("loopkitchen.telemetry")

# Matches sig query parameter values so they are never emitted to logs or streams
_SIG_PATTERN = re.compile(r"(sig=)[^&\s\"']+", re.IGNORECASE)


def redact_sensitive(text: str) -> str:
    # Replace any ?sig= value in URLs or messages before logging or streaming
    return _SIG_PATTERN.sub(r"\1[REDACTED]", text)


class TelemetryBuffer:
    # In-memory 200-line ring buffer replayed when clients connect to /system/logs/stream
    def __init__(self, maxlen: int = 200) -> None:
        self._buffer: deque[dict[str, Any]] = deque(maxlen=maxlen)

    def emit(
        self,
        component: str,
        message: str,
        duration_ms: int | float | None = None,
        level: str = "INFO",
    ) -> dict[str, Any]:
        # Format timestamp and sanitize message before recording or broadcasting
        ts = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        safe_message = redact_sensitive(message)
        entry: dict[str, Any] = {
            "ts": ts,
            "level": level,
            "component": component,
            "message": safe_message,
        }
        if duration_ms is not None:
            entry["duration_ms"] = round(duration_ms)

        # 1. Write structured JSON line to server log
        level_name = "warning" if level.upper() == "WARN" else level.lower()
        log_fn = getattr(logger, level_name, logger.info)
        log_fn(json.dumps(entry, ensure_ascii=True))

        # 2. Append to 200-line ring buffer
        self._buffer.append(entry)

        # 3. Schedule broadcast on the WebSocket logs channel if an event loop is active
        try:
            loop = asyncio.get_running_loop()
            loop.create_task(hub.broadcast_log(entry))
        except RuntimeError:
            pass

        return entry

    def recent(self) -> list[dict[str, Any]]:
        # Return buffered lines in chronological order for new WebSocket subscribers
        return list(self._buffer)


# Global telemetry instance shared across the single Uvicorn worker
telemetry = TelemetryBuffer(maxlen=200)
