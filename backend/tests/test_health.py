"""Phase 1 health and schema metadata tests."""

from fastapi.testclient import TestClient

from app.core.database import Base
from app.models import __all__ as all_model_names


def test_all_18_tables_registered_in_metadata() -> None:
    expected_tables = {
        "restaurants",
        "users",
        "customers",
        "customer_addresses",
        "categories",
        "menu_items",
        "item_variants",
        "item_addons",
        "restaurant_tables",
        "qr_codes",
        "delivery_zones",
        "delivery_assignments",
        "orders",
        "order_items",
        "order_status_history",
        "payments",
        "notifications",
        "audit_logs",
    }
    assert len(all_model_names) == 18
    assert expected_tables.issubset(set(Base.metadata.tables.keys()))


def test_health_endpoint_ok(client: TestClient) -> None:
    response = client.get("/api/v1/health")
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok"
    assert body["database"] == "ok"
