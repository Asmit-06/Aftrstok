from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from app.core.hub import WebSocketHub


@dataclass(frozen=True)
class DomainEvent:
    # Event payload broadcast over /api/v1/ws/events after DB commit
    event: str
    data: dict[str, Any] = field(default_factory=dict)
    ts: str = field(
        default_factory=lambda: datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    )

    def to_payload(self) -> dict[str, Any]:
        # Match the exact envelope defined in file 02 section 12
        return {
            "event": self.event,
            "ts": self.ts,
            "data": self.data,
        }


class EventCollector:
    # Queues events during a unit_of_work and flushes only after COMMIT succeeds
    def __init__(self) -> None:
        self._queue: list[DomainEvent] = []

    def add(self, event_name: str, data: dict[str, Any] | None = None) -> None:
        # Queue an event; callers must never pass secrets or QR signatures in data
        self._queue.append(DomainEvent(event=event_name, data=data or {}))

    def clear(self) -> None:
        # Discard queued events if a transaction rolls back
        self._queue.clear()

    @property
    def pending(self) -> list[DomainEvent]:
        # Expose a shallow copy for inspection in unit tests
        return list(self._queue)

    async def flush(self, hub: "WebSocketHub") -> None:
        # Broadcast all queued events after transaction commit and clear the buffer
        if not self._queue:
            return
        events_to_send = list(self._queue)
        self._queue.clear()
        for item in events_to_send:
            await hub.broadcast_event(item.to_payload())
