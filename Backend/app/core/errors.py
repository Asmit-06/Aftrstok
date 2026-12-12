from enum import Enum
import logging
from typing import Any

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

logger = logging.getLogger("loopkitchen.errors")


class ErrorCode(str, Enum):
    # Canonical UPPER_SNAKE error codes shared across backend and Flutter client
    VALIDATION_ERROR = "VALIDATION_ERROR"
    IDEMPOTENCY_KEY_REQUIRED = "IDEMPOTENCY_KEY_REQUIRED"
    IDEMPOTENCY_KEY_REUSED = "IDEMPOTENCY_KEY_REUSED"
    INVALID_QR_SIGNATURE = "INVALID_QR_SIGNATURE"
    KITCHEN_NOT_FOUND = "KITCHEN_NOT_FOUND"
    BIN_NOT_FOUND = "BIN_NOT_FOUND"
    BUYER_NOT_FOUND = "BUYER_NOT_FOUND"
    ORDER_NOT_FOUND = "ORDER_NOT_FOUND"
    ILLEGAL_STATE_TRANSITION = "ILLEGAL_STATE_TRANSITION"
    STALE_STATE = "STALE_STATE"
    STALE_VERIFICATION = "STALE_VERIFICATION"
    CATEGORY_MISMATCH = "CATEGORY_MISMATCH"
    INSUFFICIENT_SUPPLY = "INSUFFICIENT_SUPPLY"
    UNSUPPORTED_IMAGE_TYPE = "UNSUPPORTED_IMAGE_TYPE"
    IMAGE_TOO_LARGE = "IMAGE_TOO_LARGE"
    AI_UNAVAILABLE = "AI_UNAVAILABLE"
    RATE_LIMITED = "RATE_LIMITED"
    RESET_DISABLED = "RESET_DISABLED"
    NOT_FOUND = "NOT_FOUND"
    METHOD_NOT_ALLOWED = "METHOD_NOT_ALLOWED"
    INTERNAL_ERROR = "INTERNAL_ERROR"


class AppError(Exception):
    # Domain exception rendered in the uniform error JSON envelope
    def __init__(
        self,
        code: ErrorCode,
        status_code: int,
        message: str,
        details: dict[str, Any] | None = None,
        headers: dict[str, str] | None = None,
    ) -> None:
        super().__init__(message)
        self.code = code
        self.status_code = status_code
        self.message = message
        self.details = details or {}
        self.headers = headers or {}


def _get_request_id(request: Request) -> str:
    # Read request_id attached by middleware, or fallback to empty string
    return getattr(request.state, "request_id", "")


def build_error_body(
    code: ErrorCode,
    message: str,
    request_id: str,
    details: dict[str, Any] | None = None,
) -> dict[str, Any]:
    # Build the single error response shape expected by Flutter (file 03 section 9.2)
    return {
        "error": {
            "code": code.value,
            "message": message,
            "details": details or {},
            "request_id": request_id,
        }
    }


def register_exception_handlers(app: FastAPI) -> None:
    # Handler 1: explicit application domain errors
    @app.exception_handler(AppError)
    async def handle_app_error(request: Request, exc: AppError) -> JSONResponse:
        body = build_error_body(
            code=exc.code,
            message=exc.message,
            request_id=_get_request_id(request),
            details=exc.details,
        )
        return JSONResponse(status_code=exc.status_code, content=body, headers=exc.headers)

    # Handler 2: FastAPI request validation errors mapped to VALIDATION_ERROR
    @app.exception_handler(RequestValidationError)
    async def handle_validation_error(
        request: Request, exc: RequestValidationError
    ) -> JSONResponse:
        # Format offending fields without leaking raw request payloads
        fields = [
            {
                "loc": ".".join(str(part) for part in err.get("loc", [])),
                "msg": err.get("msg", "Invalid value"),
                "type": err.get("type", "value_error"),
            }
            for err in exc.errors()
        ]
        body = build_error_body(
            code=ErrorCode.VALIDATION_ERROR,
            message="Request validation failed",
            request_id=_get_request_id(request),
            details={"fields": fields},
        )
        return JSONResponse(status_code=422, content=body)

    # Handler 3: Starlette HTTP exceptions (e.g. 404 route not found, 405 method not allowed)
    @app.exception_handler(StarletteHTTPException)
    async def handle_http_exception(
        request: Request, exc: StarletteHTTPException
    ) -> JSONResponse:
        if exc.status_code == 404:
            code = ErrorCode.NOT_FOUND
        elif exc.status_code == 405:
            code = ErrorCode.METHOD_NOT_ALLOWED
        else:
            code = ErrorCode.INTERNAL_ERROR
        body = build_error_body(
            code=code,
            message=str(exc.detail),
            request_id=_get_request_id(request),
        )
        return JSONResponse(status_code=exc.status_code, content=body)

    # Handler 4: catch-all unexpected exceptions without leaking internal details
    @app.exception_handler(Exception)
    async def handle_unexpected_error(request: Request, exc: Exception) -> JSONResponse:
        request_id = _get_request_id(request)
        # Log full traceback to server logger only, never to HTTP response or telemetry stream
        logger.exception("Unhandled error for request_id=%s", request_id, exc_info=exc)
        body = build_error_body(
            code=ErrorCode.INTERNAL_ERROR,
            message="An unexpected error occurred",
            request_id=request_id,
        )
        return JSONResponse(status_code=500, content=body)
