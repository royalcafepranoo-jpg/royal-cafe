"""Phase 4 tests for owner dashboard summary, FCM dispatch, retries, acks, and logout."""

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session

from app.core.security import create_access_token
from app.models.enums import NotificationStatus, OrderStatus
from app.models.menu import Category, MenuItem
from app.models.restaurant import Restaurant
from app.models.user import User


def _auth_header(user: User) -> dict[str, str]:
    token = create_access_token(user.id, user.restaurant_id, user.role)
    return {"Authorization": f"Bearer {token}"}


def test_notification_dispatch_retry_ack_and_dashboard_summary(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, owner = seeded_owner
    headers = _auth_header(owner)

    cat = Category(restaurant_id=restaurant.id, name="Mains", sort_order=1)
    db_session.add(cat)
    db_session.flush()
    item = MenuItem(
        restaurant_id=restaurant.id,
        category_id=cat.id,
        name="Dal Tadka",
        base_price_paise=22000,
        dietary_type="VEG",
    )
    db_session.add(item)
    db_session.commit()

    # Order placed before owner registers FCM token -> notification recorded as FAILED (retryable)
    ord1 = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "notif-order-1"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "COD",
            "customer_name": "Kiran",
            "customer_phone": "9876511111",
            "items": [{"menu_item_id": str(item.id), "quantity": 1}],
        },
    )
    assert ord1.status_code == 201

    pending_notes = client.get("/api/v1/owner/notifications/pending", headers=headers)
    assert pending_notes.status_code == 200
    assert len(pending_notes.json()) == 1
    note = pending_notes.json()[0]
    assert note["status"] == NotificationStatus.FAILED
    assert note["attempts"] == 1

    # Register FCM token and retry pending notification
    reg_res = client.post(
        "/api/v1/auth/fcm-token",
        headers=headers,
        json={"fcm_token": "android-fcm-device-token-001"},
    )
    assert reg_res.status_code == 200

    retry_res = client.post("/api/v1/owner/notifications/retry-pending", headers=headers)
    assert retry_res.status_code == 200
    assert retry_res.json()["retried_count"] == 1

    after_retry = client.get("/api/v1/owner/notifications/pending", headers=headers).json()[0]
    assert after_retry["status"] == NotificationStatus.SENT
    assert after_retry["attempts"] == 2

    # Acknowledge notification
    ack_res = client.post(
        f"/api/v1/owner/notifications/{note['id']}/ack",
        headers=headers,
    )
    assert ack_res.status_code == 200
    assert ack_res.json()["status"] == NotificationStatus.ACKED
    assert client.get("/api/v1/owner/notifications/pending", headers=headers).json() == []

    # Place second order and reject it; dashboard excludes rejected sales from today_sales_paise
    ord2 = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "notif-order-2"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "COD",
            "customer_name": "Meera",
            "customer_phone": "9876522222",
            "items": [{"menu_item_id": str(item.id), "quantity": 2}],
        },
    )
    assert ord2.status_code == 201
    ord2_id = ord2.json()["id"]

    client.post(
        f"/api/v1/owner/orders/{ord2_id}/reject",
        headers=headers,
        json={"reason": "Sold out for evening"},
    )

    dash_res = client.get("/api/v1/owner/reports/dashboard", headers=headers)
    assert dash_res.status_code == 200
    dash = dash_res.json()
    assert dash["today_orders_count"] == 2
    assert dash["today_sales_paise"] == 22000
    assert dash["pending_count"] == 1
    assert dash["cancelled_or_rejected_count"] == 1

    # Accept first order -> pending_count drops, preparing_count rises
    client.post(
        f"/api/v1/owner/orders/{ord1.json()['id']}/accept",
        headers=headers,
        json={"estimated_prep_minutes": 15},
    )
    dash_after = client.get("/api/v1/owner/reports/dashboard", headers=headers).json()
    assert dash_after["pending_count"] == 0
    assert dash_after["preparing_count"] == 1
    assert OrderStatus.ACCEPTED == "ACCEPTED"

    # Logout detaches FCM token
    logout_res = client.post(
        "/api/v1/auth/logout",
        headers=headers,
        json={"fcm_token": "android-fcm-device-token-001"},
    )
    assert logout_res.status_code == 200
    db_session.refresh(owner)
    assert "android-fcm-device-token-001" not in (owner.fcm_tokens or [])


def test_fcm_http_v1_uses_high_priority_data_only_payload(monkeypatch) -> None:
    import json
    from types import SimpleNamespace

    from google.oauth2 import service_account

    from app.services.notification_service import FirebaseHTTPv1FCMTransport

    captured: list[dict] = []

    class FakeClient:
        def __init__(self, *args, **kwargs):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def post(self, url, headers=None, json=None):
            captured.append({"url": url, "headers": headers, "json": json})
            return SimpleNamespace(status_code=200, text="ok")

    class FakeCreds:
        token = "fake-bearer-token"

        def refresh(self, _req):
            return None

    monkeypatch.setattr(
        service_account.Credentials,
        "from_service_account_info",
        staticmethod(lambda *a, **kw: FakeCreds()),
    )
    monkeypatch.setattr("app.services.notification_service.httpx.Client", FakeClient)

    transport = FirebaseHTTPv1FCMTransport(
        credentials_json=json.dumps({"project_id": "royalcafe-test"})
    )
    ok, err = transport.send(
        tokens=["device-token-1"],
        title="New DINE IN Order #ORD-1",
        body="Guest placed an order.",
        data={"order_id": "abc", "order_number": "ORD-1"},
        channel_id="new_orders_alarm_v2",
        sound="order_alert",
    )

    assert ok is True
    assert err is None
    assert len(captured) == 1
    msg = captured[0]["json"]["message"]
    assert "notification" not in msg
    assert msg["android"]["priority"] == "HIGH"
    assert msg["data"]["title"] == "New DINE IN Order #ORD-1"
    assert msg["data"]["order_id"] == "abc"
