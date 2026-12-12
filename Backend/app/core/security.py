from collections import defaultdict, deque
import hashlib
import hmac
from io import BytesIO
import time
from typing import Literal
from uuid import UUID, uuid4
import base64

from fastapi import Depends, Query, Request, UploadFile
from PIL import Image, UnidentifiedImageError
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.responses import Response

from app.config import Settings, get_settings
from app.core.errors import AppError, ErrorCode
from app.core.telemetry import redact_sensitive, telemetry

# Version prefix embedded in HMAC payloads so signatures can be rotated cleanly
QR_SIG_VERSION = "v1"

# Decompression-bomb cap (~16 megapixels) enforced during Pillow decode
Image.MAX_IMAGE_PIXELS = 16_000_000

RateBucket = Literal["verify", "write", "reset", "health", "default"]


def sign_bin_id(bin_id: UUID, secret: str) -> str:
    # Compute deterministic URL-safe HMAC-SHA256 signature for a bin UUID
    msg = f"{QR_SIG_VERSION}:{str(bin_id).lower()}".encode("utf-8")
    mac = hmac.new(secret.encode("utf-8"), msg, hashlib.sha256).digest()
    return base64.urlsafe_b64encode(mac).rstrip(b"=").decode("ascii")


def verify_bin_sig(bin_id: UUID, sig: str | None, secret: str) -> bool:
    # Verify QR signature in constant time without leaking timing or bin existence
    if not sig or not (40 <= len(sig) <= 48):
        return False
    expected = sign_bin_id(bin_id, secret)
    return hmac.compare_digest(sig, expected)


def require_valid_qr_sig(
    bin_id: UUID,
    sig: str | None = Query(default=None),
    settings: Settings = Depends(get_settings),
) -> UUID:
    # FastAPI dependency that validates HMAC before any database access occurs
    bin_prefix = str(bin_id)[:8]
    if not verify_bin_sig(bin_id, sig, settings.QR_HMAC_SECRET):
        telemetry.emit("HMAC-AUTH", f"QR signature rejected for bin {bin_prefix}", level="WARN")
        raise AppError(
            ErrorCode.INVALID_QR_SIGNATURE,
            403,
            "Invalid or missing QR signature",
        )
    telemetry.emit("HMAC-AUTH", f"QR signature verified for bin {bin_prefix}")
    return bin_id


def _has_allowed_magic_bytes(header: bytes) -> bool:
    # Allow only JPEG, PNG, or WebP based on file signature bytes (file 05 section 5)
    if header.startswith(b"\xff\xd8\xff"):
        return True
    if header.startswith(b"\x89PNG\r\n\x1a\n"):
        return True
    if len(header) >= 12 and header[:4] == b"RIFF" and header[8:12] == b"WEBP":
        return True
    return False


async def validate_and_reencode_image(
    upload_file: UploadFile,
    max_bytes: int,
) -> tuple[str, bytes]:
    # Enforce the 7-step image upload security pipeline (file 05 section 5)
    chunks: list[bytes] = []
    total_bytes = 0
    chunk_size = 64 * 1024

    # Step 1: stream-read in 64 KB chunks and abort the moment the byte cap is exceeded
    while True:
        chunk = await upload_file.read(chunk_size)
        if not chunk:
            break
        total_bytes += len(chunk)
        if total_bytes > max_bytes:
            raise AppError(
                ErrorCode.IMAGE_TOO_LARGE,
                413,
                f"Uploaded image exceeds maximum size of {max_bytes // (1024 * 1024)} MB",
            )
        chunks.append(chunk)

    raw_bytes = b"".join(chunks)

    # Step 2: reject empty or trivially tiny payloads
    if len(raw_bytes) <= 64:
        raise AppError(
            ErrorCode.VALIDATION_ERROR,
            422,
            "Uploaded image is empty or too small",
        )

    # Step 3: inspect the first 12 magic bytes rather than trusting filename or Content-Type
    if not _has_allowed_magic_bytes(raw_bytes[:12]):
        raise AppError(
            ErrorCode.UNSUPPORTED_IMAGE_TYPE,
            415,
            "Unsupported image type; upload JPEG, PNG, or WebP",
        )

    # Step 4: hash original uploaded bytes for deterministic verify idempotency
    image_hash = hashlib.sha256(raw_bytes).hexdigest()

    # Step 5: decode, strip EXIF/metadata, downscale, and re-encode to JPEG in memory
    try:
        with Image.open(BytesIO(raw_bytes)) as img:
            img.load()
            rgb_img = img.convert("RGB")
            rgb_img.thumbnail((1024, 1024))
            out_buf = BytesIO()
            rgb_img.save(out_buf, format="JPEG", quality=85)
            sanitized_bytes = out_buf.getvalue()
    except (UnidentifiedImageError, Image.DecompressionBombError, OSError, ValueError) as exc:
        raise AppError(
            ErrorCode.UNSUPPORTED_IMAGE_TYPE,
            415,
            "Uploaded file could not be decoded as a valid image",
        ) from exc

    return image_hash, sanitized_bytes


def get_client_ip(request: Request) -> str:
    # Read rightmost entry from X-Forwarded-For when behind a reverse proxy, else client host
    forwarded_for = request.headers.get("x-forwarded-for", "").strip()
    if forwarded_for:
        parts = [part.strip() for part in forwarded_for.split(",") if part.strip()]
        if parts:
            return parts[-1]
    if request.client and request.client.host:
        return request.client.host
    return "unknown"


class SlidingWindowRateLimiter:
    # Simple in-memory per-IP sliding-window rate limiter for the single Uvicorn worker
    WINDOW_SECONDS = 60.0
    EVICT_AFTER_SECONDS = 120.0

    def __init__(self) -> None:
        self._hits: dict[tuple[str, str, str], deque[float]] = defaultdict(deque)
        self._request_counter = 0

    def _evict_stale(self, now: float) -> None:
        # Periodically prune idle keys so memory usage stays bounded
        cutoff = now - self.EVICT_AFTER_SECONDS
        stale_keys = [
            key
            for key, timestamps in self._hits.items()
            if not timestamps or timestamps[-1] < cutoff
        ]
        for key in stale_keys:
            del self._hits[key]

    def check(self, client_ip: str, bucket: RateBucket, limit: int, scope: str = "") -> None:
        now = time.monotonic()
        self._request_counter += 1
        if self._request_counter % 100 == 0:
            self._evict_stale(now)

        key = (client_ip, bucket, scope)
        timestamps = self._hits[key]
        window_start = now - self.WINDOW_SECONDS
        while timestamps and timestamps[0] <= window_start:
            timestamps.popleft()

        if len(timestamps) >= limit:
            retry_after = max(1, int(self.WINDOW_SECONDS - (now - timestamps[0])) + 1)
            raise AppError(
                ErrorCode.RATE_LIMITED,
                429,
                "Too many requests; please slow down",
                details={"retry_after": retry_after},
                headers={"Retry-After": str(retry_after)},
            )

        timestamps.append(now)

    def reset(self) -> None:
        # Clear counters between unit tests
        self._hits.clear()
        self._request_counter = 0


# Global rate limiter instance
rate_limiter = SlidingWindowRateLimiter()


def rate_limit(bucket: RateBucket):
    # Return a FastAPI dependency enforcing the configured bucket threshold
    async def _enforce(
        request: Request,
        settings: Settings = Depends(get_settings),
    ) -> None:
        # Bypass in tests unless explicitly enabled for rate-limit verification
        enforce_in_test = getattr(request.app.state, "enforce_rate_limit_in_tests", False)
        if settings.APP_ENV == "test" and not enforce_in_test:
            return

        limits: dict[RateBucket, int] = {
            "verify": 10,
            "write": 20,
            "reset": 3,
            "health": max(300, settings.RATE_LIMIT_PER_MIN),
            "default": settings.RATE_LIMIT_PER_MIN,
        }
        # Scope read endpoints per route template so dashboard fan-outs never starve other GETs
        scope = ""
        if bucket == "default":
            route = request.scope.get("route")
            scope = getattr(route, "path", request.url.path)

        client_ip = get_client_ip(request)
        rate_limiter.check(client_ip, bucket, limits[bucket], scope=scope)

    return _enforce


class SecurityAndLoggingMiddleware(BaseHTTPMiddleware):
    # Attaches X-Request-ID, security headers, and logs sanitized request summaries
    async def dispatch(self, request: Request, call_next) -> Response:
        request_id = request.headers.get("X-Request-ID") or str(uuid4())
        request.state.request_id = request_id
        started = time.perf_counter()

        response = await call_next(request)

        duration_ms = round((time.perf_counter() - started) * 1000)
        # Apply security headers on every response (file 05 section 8.3)
        response.headers["X-Request-ID"] = request_id
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Referrer-Policy"] = "no-referrer"
        if request.url.path.startswith("/api/v1/"):
            response.headers["Cache-Control"] = "no-store"

        # Redact any sig= query param before emitting structured request telemetry
        safe_query = redact_sensitive(str(request.url.query))
        safe_path = f"{request.url.path}?{safe_query}" if safe_query else request.url.path
        if request.url.path.startswith("/api/v1/") and request.url.path != "/api/v1/system/health":
            telemetry.emit(
                "SYSTEM",
                f"{request.method} {safe_path} -> {response.status_code} (req={request_id[:8]})",
                duration_ms=duration_ms,
            )

        return response
