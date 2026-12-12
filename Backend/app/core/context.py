from dataclasses import dataclass, field
from uuid import uuid4

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.events import EventCollector


@dataclass
class RequestContext:
    # Per-request or per-background-task execution context passed into services
    session: AsyncSession
    request_id: str = field(default_factory=lambda: str(uuid4()))
    events: EventCollector = field(default_factory=EventCollector)
