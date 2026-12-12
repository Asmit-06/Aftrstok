import asyncio
from enum import Enum
import time
from typing import Awaitable, TypeVar

from app.core.telemetry import telemetry

T = TypeVar("T")


class BreakerState(str, Enum):
    # Standard three-state circuit breaker lifecycle
    CLOSED = "closed"
    OPEN = "open"
    HALF_OPEN = "half_open"


class CircuitBreaker:
    # Hand-written in-memory circuit breaker for external Gemini Vision calls
    def __init__(self, failure_threshold: int = 3, open_seconds: int = 60) -> None:
        self.failure_threshold = failure_threshold
        self.open_seconds = open_seconds
        self._state = BreakerState.CLOSED
        self._consecutive_failures = 0
        self._opened_at: float | None = None
        self._half_open_in_flight = False

    @property
    def state(self) -> BreakerState:
        # Transition OPEN -> HALF_OPEN automatically once the cooldown window elapses
        if self._state == BreakerState.OPEN and self._opened_at is not None:
            if (time.monotonic() - self._opened_at) >= self.open_seconds:
                self._state = BreakerState.HALF_OPEN
                self._half_open_in_flight = False
        return self._state

    @property
    def retry_after_seconds(self) -> int:
        # Report remaining cooldown seconds for 503 AI_UNAVAILABLE responses
        if self.state != BreakerState.OPEN or self._opened_at is None:
            return 1
        remaining = int(self.open_seconds - (time.monotonic() - self._opened_at))
        return max(1, remaining)

    def allow_request(self) -> bool:
        # Allow calls when CLOSED, or a single trial call when HALF_OPEN
        current = self.state
        if current == BreakerState.CLOSED:
            return True
        if current == BreakerState.HALF_OPEN and not self._half_open_in_flight:
            self._half_open_in_flight = True
            return True
        return False

    def record_success(self) -> None:
        # Reset failure count and close the breaker on any successful live call
        self._consecutive_failures = 0
        self._opened_at = None
        self._half_open_in_flight = False
        self._state = BreakerState.CLOSED

    def record_failure(self) -> None:
        # Open the breaker immediately if a HALF_OPEN trial fails or threshold is reached
        self._half_open_in_flight = False
        if self._state == BreakerState.HALF_OPEN:
            self._state = BreakerState.OPEN
            self._opened_at = time.monotonic()
            telemetry.emit("BREAKER", f"Gemini circuit breaker re-OPENED for {self.open_seconds}s", level="WARN")
            return

        self._consecutive_failures += 1
        if self._consecutive_failures >= self.failure_threshold:
            self._state = BreakerState.OPEN
            self._opened_at = time.monotonic()
            telemetry.emit(
                "BREAKER",
                f"Gemini circuit breaker OPEN for {self.open_seconds}s after {self._consecutive_failures} failures",
                level="WARN",
            )


async def with_timeout(coro: Awaitable[T], timeout_seconds: float) -> T:
    # Enforce a hard asyncio timeout around external SDK and HTTP calls
    return await asyncio.wait_for(coro, timeout=timeout_seconds)


# Shared process-wide Gemini circuit breaker instance (single Uvicorn worker)
ai_breaker = CircuitBreaker()
