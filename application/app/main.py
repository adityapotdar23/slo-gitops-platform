import asyncio
import os
import time

from fastapi import FastAPI, Query
from fastapi.responses import JSONResponse, Response

from prometheus_client import (
    Counter,
    Histogram,
    CONTENT_TYPE_LATEST,
    generate_latest,
)

APP_NAME = "order-service"
APP_VERSION = os.getenv("APP_VERSION", "v1")
POD_TEMPLATE_HASH = os.getenv("POD_TEMPLATE_HASH", "unknown")
SIMULATE_FAILURE = (
    os.getenv("SIMULATE_FAILURE", "false").lower() == "true"
)

app = FastAPI(
    title="Order Service",
    description="Demo microservice for SLO-gated progressive delivery",
    version=APP_VERSION,
)

# Total HTTP requests, separated by method, route,
# status code and application version.
REQUEST_COUNT = Counter(
    "http_requests",
    "Total number of HTTP requests",
    ["method", "path", "status", "version", "pod_template_hash"],
)

# Request duration in seconds.
REQUEST_LATENCY = Histogram(
    "http_request_duration_seconds",
    "HTTP request latency in seconds",
    ["method", "path", "version", "pod_template_hash"],
    buckets=(
        0.05, 0.1, 0.2, 0.3, 0.5,
        1.0, 2.0, 5.0
    ),
)

# Middleware: records every request.
@app.middleware("http")
async def prometheus_middleware(request, call_next):

    path = request.url.path

    # Avoid collecting metrics about health and metrics endpoints.
    if path in ["/metrics", "/healthz", "/readyz"]:
        return await call_next(request)

    start_time = time.perf_counter()

    try:
        response = await call_next(request)
        status = response.status_code

    except Exception:
        status = 500

        elapsed = time.perf_counter() - start_time

        REQUEST_COUNT.labels(
            request.method, path, str(status), APP_VERSION, POD_TEMPLATE_HASH
        ).inc()

        REQUEST_LATENCY.labels(
            request.method, path, APP_VERSION, POD_TEMPLATE_HASH
        ).observe(elapsed)

        raise

    elapsed = time.perf_counter() - start_time

    REQUEST_COUNT.labels(
        request.method, path, str(status), APP_VERSION, POD_TEMPLATE_HASH
    ).inc()

    REQUEST_LATENCY.labels(
        request.method, path, APP_VERSION, POD_TEMPLATE_HASH
    ).observe(elapsed)

    return response


@app.get("/")
async def root():
    return {
        "application": APP_NAME,
        "version": APP_VERSION,
        "message": "Order service is running"
    }


@app.get("/healthz")
async def health():
    return {"status": "alive"}


@app.get("/readyz")
async def readiness():
    return {"status": "ready"}


@app.get("/metrics")
async def metrics():
    return Response(
        content=generate_latest(),
        media_type=CONTENT_TYPE_LATEST
    )


@app.get("/api/orders")
async def get_orders(
    fail: bool = False,
    delay_ms: int = Query(default=0, ge=0, le=2000)
):
    """
    Demo endpoint.

    fail=true: simulate HTTP 500.
    delay_ms=500: simulate 500ms application latency.
    """

    if delay_ms:
        await asyncio.sleep(delay_ms / 1000)

    if fail or SIMULATE_FAILURE:
        return JSONResponse(
            status_code=500,
            content={"error": "Simulated internal server error"}
        )

    return {
        "orders": [
            {"id": 101, "item": "Laptop"},
            {"id": 102, "item": "Keyboard"}
        ],
        "version": APP_VERSION,
        "status": "success"
    }