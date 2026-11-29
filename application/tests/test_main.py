from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_root():
    response = client.get("/")

    assert response.status_code == 200
    assert response.json()["application"] == "order-service"


def test_health():
    response = client.get("/healthz")

    assert response.status_code == 200
    assert response.json()["status"] == "alive"


def test_readiness():
    response = client.get("/readyz")

    assert response.status_code == 200
    assert response.json()["status"] == "ready"


def test_orders_success():
    response = client.get("/api/orders")

    assert response.status_code == 200
    assert response.json()["status"] == "success"


def test_orders_failure():
    response = client.get("/api/orders?fail=true")

    assert response.status_code == 500


def test_metrics():
    # Generate at least one application request.
    client.get("/api/orders")

    response = client.get("/metrics")

    assert response.status_code == 200
    assert "http_requests_total" in response.text
    assert "http_request_duration_seconds" in response.text
