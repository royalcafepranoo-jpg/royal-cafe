"""Phase 5 security, payment gateway, COD collection, and sales report tests."""

import json
from datetime import timedelta
from uuid import UUID

from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.security import create_access_token
from app.models.enums import OrderPaymentStatus, OrderStatus, PaymentTransactionStatus
from app.models.menu import Category, MenuItem
from app.models.order import Order
from app.models.payment import Payment
from app.models.restaurant import Restaurant
from app.models.user import User
from app.services.payments.mock_provider import MockSandboxProvider


def _auth_header(user: User) -> dict[str, str]:
    token = create_access_token(user.id, user.restaurant_id, user.role)
    return {"Authorization": f"Bearer {token}"}


def _create_sample_item(
    db: Session, restaurant: Restaurant, name: str, price_paise: int
) -> MenuItem:
    cat = Category(restaurant_id=restaurant.id, name=f"Cat-{name}", sort_order=1)
    db.add(cat)
    db.flush()
    item = MenuItem(
        restaurant_id=restaurant.id,
        category_id=cat.id,
        name=name,
        base_price_paise=price_paise,
        dietary_type="VEG",
    )
    db.add(item)
    db.commit()
    return item


def test_online_payment_signature_verification_tamper_rejection_and_refund_on_reject(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, owner = seeded_owner
    headers = _auth_header(owner)
    item = _create_sample_item(db_session, restaurant, "Paneer Bowl", 25000)

    order_res = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "pay-flow-001"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "ONLINE",
            "customer_name": "Ananya",
            "customer_phone": "9876533333",
            "items": [{"menu_item_id": str(item.id), "quantity": 2}],
        },
    )
    assert order_res.status_code == 201
    order_id = order_res.json()["id"]

    gw_res = client.post("/api/v1/payments/create-order", json={"order_id": order_id})
    assert gw_res.status_code == 200
    gw = gw_res.json()
    assert gw["provider"] == "MOCK"
    assert gw["amount_paise"] == 50000
    assert "secret" not in json.dumps(gw).lower()

    # Tampered signature must fail and NEVER mark order as PAID
    bad_verify = client.post(
        "/api/v1/payments/verify",
        json={
            "order_id": order_id,
            "provider_order_id": gw["provider_order_id"],
            "provider_payment_id": "pay_tampered_123",
            "provider_signature": "0" * 64,
        },
    )
    assert bad_verify.status_code == 400
    assert bad_verify.json()["error"]["code"] == "INVALID_PAYMENT_SIGNATURE"

    # Sandbox simulation issues valid HMAC signature -> /payments/verify marks PAID
    sim_res = client.post(
        "/api/v1/payments/sandbox-simulate",
        json={"order_id": order_id, "outcome": "success"},
    )
    assert sim_res.status_code == 200
    sim = sim_res.json()

    ok_verify = client.post(
        "/api/v1/payments/verify",
        json={
            "order_id": order_id,
            "provider_order_id": sim["provider_order_id"],
            "provider_payment_id": sim["provider_payment_id"],
            "provider_signature": sim["provider_signature"],
        },
    )
    assert ok_verify.status_code == 200
    assert ok_verify.json()["order_payment_status"] == OrderPaymentStatus.PAID

    # Owner rejecting a PAID order triggers automatic gateway refund
    reject_res = client.post(
        f"/api/v1/owner/orders/{order_id}/reject",
        headers=headers,
        json={"reason": "Out of main ingredient"},
    )
    assert reject_res.status_code == 200
    assert reject_res.json()["status"] == OrderStatus.REJECTED
    assert reject_res.json()["payment_status"] == OrderPaymentStatus.REFUNDED

    payment = db_session.scalar(select(Payment).where(Payment.order_id == UUID(order_id)))
    assert payment is not None
    assert payment.status == PaymentTransactionStatus.REFUNDED
    assert payment.refund_id is not None
    assert payment.refund_amount_paise == 50000


def test_webhook_signature_and_idempotency(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, _ = seeded_owner
    item = _create_sample_item(db_session, restaurant, "Dosa", 15000)

    order_res = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "webhook-flow-001"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "ONLINE",
            "customer_name": "Suresh",
            "customer_phone": "9876544444",
            "items": [{"menu_item_id": str(item.id), "quantity": 1}],
        },
    )
    order_id = order_res.json()["id"]
    gw = client.post("/api/v1/payments/create-order", json={"order_id": order_id}).json()

    raw_payload = json.dumps(
        {
            "event": "payment.captured",
            "payload": {
                "payment": {
                    "entity": {
                        "id": "pay_webhook_001",
                        "order_id": gw["provider_order_id"],
                    }
                }
            },
        }
    ).encode("utf-8")

    bad_sig = client.post(
        "/api/v1/payments/webhooks/mock",
        content=raw_payload,
        headers={"X-Razorpay-Signature": "invalid-signature"},
    )
    assert bad_sig.status_code == 401

    valid_sig = MockSandboxProvider.sign_webhook(raw_payload)
    first_wh = client.post(
        "/api/v1/payments/webhooks/mock",
        content=raw_payload,
        headers={
            "X-Razorpay-Signature": valid_sig,
            "x-razorpay-event-id": "evt_1001",
        },
    )
    assert first_wh.status_code == 200
    assert first_wh.json()["status"] == "processed"

    dup_wh = client.post(
        "/api/v1/payments/webhooks/mock",
        content=raw_payload,
        headers={
            "X-Razorpay-Signature": valid_sig,
            "x-razorpay-event-id": "evt_1001",
        },
    )
    assert dup_wh.status_code == 200
    assert dup_wh.json()["status"] == "duplicate_ignored"


def test_cod_collection_and_sales_reports_and_security_guards(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, owner = seeded_owner
    headers = _auth_header(owner)
    biryani = _create_sample_item(db_session, restaurant, "Veg Biryani", 30000)
    chai = _create_sample_item(db_session, restaurant, "Masala Chai", 5000)

    # Unauthenticated owner report access must be denied
    assert client.get("/api/v1/owner/reports/sales").status_code == 401

    # Order 1: COD Takeaway
    cod_order = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "cod-report-001"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "COD",
            "customer_name": "Deepak",
            "customer_phone": "9876555555",
            "items": [
                {"menu_item_id": str(biryani.id), "quantity": 1},
                {"menu_item_id": str(chai.id), "quantity": 2},
            ],
        },
    ).json()
    cod_id = cod_order["id"]

    collect_res = client.post(
        f"/api/v1/owner/orders/{cod_id}/cod-collected",
        headers=headers,
    )
    assert collect_res.status_code == 200
    assert collect_res.json()["payment_status"] == OrderPaymentStatus.COD_COLLECTED

    # Duplicate COD collection rejected
    assert (
        client.post(f"/api/v1/owner/orders/{cod_id}/cod-collected", headers=headers).status_code
        == 409
    )

    payment = db_session.scalar(select(Payment).where(Payment.order_id == UUID(cod_id)))
    assert payment is not None
    assert payment.collected_by_user_id == owner.id

    # Order 2: Online paid Takeaway
    online_order = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "online-report-002"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "ONLINE",
            "customer_name": "Riya",
            "customer_phone": "9876566666",
            "items": [{"menu_item_id": str(chai.id), "quantity": 3}],
        },
    ).json()
    sim = client.post(
        "/api/v1/payments/sandbox-simulate",
        json={"order_id": online_order["id"], "outcome": "success"},
    ).json()
    client.post(
        "/api/v1/payments/verify",
        json={
            "order_id": online_order["id"],
            "provider_order_id": sim["provider_order_id"],
            "provider_payment_id": sim["provider_payment_id"],
            "provider_signature": sim["provider_signature"],
        },
    )

    report_res = client.get("/api/v1/owner/reports/sales", headers=headers)
    assert report_res.status_code == 200
    report = report_res.json()
    assert report["total_orders"] == 2
    assert report["total_revenue_paise"] == 55000
    assert report["payment_breakdown"]["cod_collected_count"] == 1
    assert report["payment_breakdown"]["cod_collected_paise"] == 40000
    assert report["payment_breakdown"]["online_paid_count"] == 1
    assert report["payment_breakdown"]["online_paid_paise"] == 15000
    assert report["best_selling_items"][0]["item_name"] == "Masala Chai"
    assert report["best_selling_items"][0]["quantity_sold"] == 5

    # A range filter keeps recent orders and drops older ones from every total.
    recent = client.get("/api/v1/owner/reports/sales?range_days=7", headers=headers).json()
    assert recent["total_orders"] == 2
    assert recent["total_revenue_paise"] == 55000

    for order in db_session.scalars(select(Order)).all():
        order.created_at = order.created_at - timedelta(days=30)
    db_session.commit()
    old_range = client.get("/api/v1/owner/reports/sales?range_days=7", headers=headers).json()
    assert old_range["total_orders"] == 0
    assert old_range["total_revenue_paise"] == 0
    assert old_range["best_selling_items"] == []
    assert old_range["payment_breakdown"]["cod_collected_count"] == 0
    all_time = client.get("/api/v1/owner/reports/sales", headers=headers).json()
    assert all_time["total_orders"] == 2
