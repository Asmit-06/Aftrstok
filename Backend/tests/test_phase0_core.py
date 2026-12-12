from io import BytesIO
import time
from uuid import uuid4

from fastapi import UploadFile
from PIL import Image
import pytest

from app.config import Settings, mask_secret
from app.core.errors import AppError, ErrorCode
from app.core.events import EventCollector
from app.core.resilience import BreakerState, CircuitBreaker
from app.core.security import (
    SlidingWindowRateLimiter,
    sign_bin_id,
    validate_and_reencode_image,
    verify_bin_sig,
)
from app.core.telemetry import TelemetryBuffer, redact_sensitive


def _make_image_bytes(fmt: str, size: tuple[int, int] = (32, 32)) -> bytes:
    buf = BytesIO()
    Image.new("RGBA" if fmt == "PNG" else "RGB", size, color=(200, 100, 40)).save(buf, format=fmt)
    return buf.getvalue()


def test_settings_rejects_short_qr_hmac_secret() -> None:
    with pytest.raises(RuntimeError):
        Settings(QR_HMAC_SECRET="too-short")
    with pytest.raises(RuntimeError):
        Settings(QR_HMAC_SECRET="")


def test_hmac_sign_and_verify() -> None:
    secret = "a" * 32
    bin_id = uuid4()
    sig = sign_bin_id(bin_id, secret)

    assert verify_bin_sig(bin_id, sig, secret) is True
    assert verify_bin_sig(bin_id, "bad-sig", secret) is False
    assert verify_bin_sig(bin_id, None, secret) is False
    assert verify_bin_sig(uuid4(), sig, secret) is False
    assert verify_bin_sig(bin_id, sig, "b" * 32) is False


def test_circuit_breaker_lifecycle() -> None:
    breaker = CircuitBreaker(failure_threshold=3, open_seconds=1)
    assert breaker.state == BreakerState.CLOSED
    assert breaker.allow_request() is True

    breaker.record_failure()
    breaker.record_failure()
    assert breaker.state == BreakerState.CLOSED

    breaker.record_failure()
    assert breaker.state == BreakerState.OPEN
    assert breaker.allow_request() is False

    # Simulate cooldown expiry into HALF_OPEN
    breaker._opened_at = time.monotonic() - 2
    assert breaker.state == BreakerState.HALF_OPEN
    assert breaker.allow_request() is True
    assert breaker.allow_request() is False

    # Failure in HALF_OPEN re-opens breaker
    breaker.record_failure()
    assert breaker.state == BreakerState.OPEN

    # Success from HALF_OPEN closes breaker
    breaker._opened_at = time.monotonic() - 2
    assert breaker.allow_request() is True
    breaker.record_success()
    assert breaker.state == BreakerState.CLOSED


def test_rate_limiter_enforces_bucket_and_retry_after() -> None:
    limiter = SlidingWindowRateLimiter()
    for _ in range(3):
        limiter.check("127.0.0.1", "reset", 3)

    with pytest.raises(AppError) as exc_info:
        limiter.check("127.0.0.1", "reset", 3)

    assert exc_info.value.code == ErrorCode.RATE_LIMITED
    assert exc_info.value.status_code == 429
    assert "Retry-After" in exc_info.value.headers
    assert exc_info.value.details["retry_after"] >= 1


@pytest.mark.asyncio
async def test_image_pipeline_validates_and_reencodes() -> None:
    png_bytes = _make_image_bytes("PNG", size=(1200, 1200))
    upload = UploadFile(filename="bin.png", file=BytesIO(png_bytes))
    image_hash, sanitized = await validate_and_reencode_image(upload, max_bytes=5 * 1024 * 1024)

    assert len(image_hash) == 64
    assert sanitized.startswith(b"\xff\xd8\xff")
    with Image.open(BytesIO(sanitized)) as out_img:
        assert out_img.format == "JPEG"
        assert max(out_img.size) <= 1024


@pytest.mark.asyncio
async def test_image_pipeline_rejects_bad_magic_bytes_and_oversized() -> None:
    fake_jpg = UploadFile(filename="evil.jpg", file=BytesIO(b"not an image at all " * 10))
    with pytest.raises(AppError) as exc_info:
        await validate_and_reencode_image(fake_jpg, max_bytes=5 * 1024 * 1024)
    assert exc_info.value.code == ErrorCode.UNSUPPORTED_IMAGE_TYPE
    assert exc_info.value.status_code == 415

    big_upload = UploadFile(filename="big.jpg", file=BytesIO(b"\xff\xd8\xff" + b"0" * 2048))
    with pytest.raises(AppError) as size_exc:
        await validate_and_reencode_image(big_upload, max_bytes=1024)
    assert size_exc.value.code == ErrorCode.IMAGE_TOO_LARGE
    assert size_exc.value.status_code == 413


def test_secret_masking_and_sig_redaction() -> None:
    assert mask_secret("1234567890abcdef") == "****cdef"
    assert mask_secret("") == "<unset>"
    redacted = redact_sensitive("/api/v1/scan/123?sig=supersecrethmac&foo=1")
    assert "supersecrethmac" not in redacted
    assert "sig=[REDACTED]" in redacted

    buf = TelemetryBuffer(maxlen=5)
    entry = buf.emit("HMAC-AUTH", "GET /scan/123?sig=topsecret")
    assert "topsecret" not in entry["message"]
    assert len(buf.recent()) == 1


@pytest.mark.asyncio
async def test_event_collector_clear_discards_events() -> None:
    collector = EventCollector()
    collector.add("BIN_STATE_CHANGED", {"bin_id": "abc"})
    assert len(collector.pending) == 1
    collector.clear()
    assert len(collector.pending) == 0
