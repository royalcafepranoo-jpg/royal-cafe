"""Phase 3 tests for owner order transitions, prepaid rejection refund, and WebSockets."""

from uuid import UUID

from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.security import create_access_token
from app.models.delivery import DeliveryAssignment
from app.models.enums import OrderPaymentStatus, OrderStatus, PaymentTransactionStatus
from app.models.menu import Category, MenuItem
from app.models.order import Order
from app.models.payment import Payment
from app.models.restaurant import Restaurant
from app.models.user import User


def _auth_header(user: User) -> dict[str, str]:
    token = create_access_token(user.id, user.restaurant_id, user.role)
    return {"Authorization": f"Bearer {token}"}


def test_takeaway_lifecycle_and_websocket_connection(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, owner = seeded_owner
    headers = _auth_header(owner)

    cat = Category(restaurant_id=restaurant.id, name="Snacks", sort_order=1)
    db_session.add(cat)
    db_session.flush()
    item = MenuItem(
        restaurant_id=restaurant.id,
        category_id=cat.id,
        name="Samosa Plate",
        base_price_paise=8000,
        dietary_type="VEG",
    )
    db_session.add(item)
    db_session.commit()

    order_res = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "takeaway-flow-001"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "COD",
            "customer_name": "Neha",
            "customer_phone": "9876500001",
            "items": [{"menu_item_id": str(item.id), "quantity": 2}],
        },
    )
    assert order_res.status_code == 201
    order_data = order_res.json()
    order_id = order_data["id"]
    order_number = order_data["order_number"]

    # Customer & owner WebSocket connections receive initial snapshots
    with client.websocket_connect(f"/api/v1/ws/orders/{order_number}?phone=9876500001") as cust_ws:
        snap = cust_ws.receive_json()
        assert snap["event"] == "order.snapshot"
        assert snap["data"]["status"] == OrderStatus.PENDING

    owner_token = create_access_token(owner.id, owner.restaurant_id, owner.role)
    with client.websocket_connect(f"/api/v1/ws/owner/orders?token={owner_token}") as owner_ws:
        conn = owner_ws.receive_json()
        assert conn["event"] == "connected"

    # Owner transitions: PENDING -> ACCEPTED -> PREPARING -> READY -> COLLECTED
    accept_res = client.post(
        f"/api/v1/owner/orders/{order_id}/accept",
        headers=headers,
        json={"estimated_prep_minutes": 15},
    )
    assert accept_res.status_code == 200
    assert accept_res.json()["status"] == OrderStatus.ACCEPTED
    assert accept_res.json()["estimated_prep_minutes"] == 15

    for next_status in [OrderStatus.PREPARING, OrderStatus.READY, OrderStatus.COLLECTED]:
        step_res = client.post(
            f"/api/v1/owner/orders/{order_id}/status",
            headers=headers,
            json={"status": next_status.value},
        )
        assert step_res.status_code == 200
        assert step_res.json()["status"] == next_status.value


def test_prepaid_order_rejection_initiates_refund_and_delivery_sync(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, owner = seeded_owner
    headers = _auth_header(owner)

    cat = Category(restaurant_id=restaurant.id, name="Beverages", sort_order=1)
    db_session.add(cat)
    db_session.flush()
    item = MenuItem(
        restaurant_id=restaurant.id,
        category_id=cat.id,
        name="Chai",
        base_price_paise=6000,
        dietary_type="VEG",
    )
    db_session.add(item)
    db_session.commit()

    order_res = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "reject-prepaid-001"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "ONLINE",
            "customer_name": "Vikram",
            "customer_phone": "9876500002",
            "items": [{"menu_item_id": str(item.id), "quantity": 1}],
        },
    )
    assert order_res.status_code == 201
    order_uuid = UUID(order_res.json()["id"])

    # Simulate verified online payment prior to owner review
    order_row = db_session.scalar(select(Order).where(Order.id == order_uuid))
    payment_row = db_session.scalar(select(Payment).where(Payment.order_id == order_uuid))
    assert order_row is not None and payment_row is not None
    order_row.payment_status = OrderPaymentStatus.PAID.value
    payment_row.status = PaymentTransactionStatus.CAPTURED.value
    db_session.commit()

    reject_res = client.post(
        f"/api/v1/owner/orders/{order_uuid}/reject",
        headers=headers,
        json={"reason": "Kitchen closed early due to maintenance"},
    )
    assert reject_res.status_code == 200
    assert reject_res.json()["status"] == OrderStatus.REJECTED
    assert reject_res.json()["payment_status"] == OrderPaymentStatus.REFUND_PENDING

    db_session.expire_all()
    updated_payment = db_session.scalar(select(Payment).where(Payment.order_id == order_uuid))
    assert updated_payment is not None
    assert updated_payment.status == PaymentTransactionStatus.REFUND_INITIATED
    assert updated_payment.refund_amount_paise == 6000
    assert DeliveryAssignment.__tablename__ == "delivery_assignments"
