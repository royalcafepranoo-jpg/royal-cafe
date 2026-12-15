"""Phase 2 tests for server-side cart quoting, guest order creation, and order tracking."""

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session

from app.core.security import generate_qr_token
from app.models.enums import OrderPaymentStatus, OrderStatus
from app.models.menu import Category, ItemAddon, ItemVariant, MenuItem
from app.models.restaurant import Restaurant
from app.models.table import QRCode, RestaurantTable
from app.models.user import User


def _seed_menu_and_table(
    db: Session, restaurant: Restaurant
) -> tuple[MenuItem, ItemVariant, ItemAddon, str]:
    restaurant.tax_config = {"tax_enabled": True, "tax_rate_bps": 500, "tax_label": "Taxes"}
    category = Category(restaurant_id=restaurant.id, name="Mains", sort_order=1)
    db.add(category)
    db.flush()

    item = MenuItem(
        restaurant_id=restaurant.id,
        category_id=category.id,
        name="Butter Chicken",
        base_price_paise=30000,
        dietary_type="NON_VEG",
        is_available=True,
    )
    db.add(item)
    db.flush()

    variant = ItemVariant(
        restaurant_id=restaurant.id,
        menu_item_id=item.id,
        name="Full",
        price_delta_paise=15000,
    )
    addon = ItemAddon(
        restaurant_id=restaurant.id,
        menu_item_id=item.id,
        name="Extra Butter",
        price_paise=5000,
    )
    table = RestaurantTable(restaurant_id=restaurant.id, table_number="Table 1", capacity=4)
    db.add_all([variant, addon, table])
    db.flush()

    qr_token = generate_qr_token()
    db.add(QRCode(restaurant_id=restaurant.id, table_id=table.id, token=qr_token))
    db.commit()
    return item, variant, addon, qr_token


def test_cart_quote_computes_server_side_totals(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, _ = seeded_owner
    item, variant, addon, _ = _seed_menu_and_table(db_session, restaurant)

    res = client.post(
        "/api/v1/public/cart/quote",
        json={
            "order_type": "TAKEAWAY",
            "items": [
                {
                    "menu_item_id": str(item.id),
                    "variant_id": str(variant.id),
                    "addon_ids": [str(addon.id)],
                    "quantity": 2,
                }
            ],
        },
    )
    assert res.status_code == 200
    body = res.json()
    # Unit: 30000 + 15000 = 45000; + addon 5000 = 50000 * 2 = 100000 paise
    # Tax: 5% (500 bps) of 100000 = 5000 paise -> Total: 105000 paise
    assert body["subtotal_paise"] == 100000
    assert body["tax_paise"] == 5000
    assert body["total_paise"] == 105000


def test_create_order_idempotency_and_tracking(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, _ = seeded_owner
    item, variant, addon, qr_token = _seed_menu_and_table(db_session, restaurant)

    payload = {
        "order_type": "DINE_IN",
        "payment_method": "COD",
        "customer_name": "Aarav Sharma",
        "customer_phone": "9876543210",
        "qr_token": qr_token,
        "special_instructions": "Less spicy",
        "items": [
            {
                "menu_item_id": str(item.id),
                "variant_id": str(variant.id),
                "addon_ids": [str(addon.id)],
                "quantity": 1,
            }
        ],
    }

    first = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "order-idem-key-0001"},
        json=payload,
    )
    assert first.status_code == 201
    created = first.json()
    assert created["status"] == OrderStatus.PENDING
    assert created["payment_status"] == OrderPaymentStatus.COD_PENDING
    assert created["table_number"] == "Table 1"
    assert created["customer_phone"] == "+919876543210"
    assert created["subtotal_paise"] == 50000
    assert created["tax_paise"] == 2500
    assert created["total_paise"] == 52500
    assert len(created["status_history"]) == 1

    # Duplicate submission with same Idempotency-Key returns same order without duplicating
    duplicate = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "order-idem-key-0001"},
        json=payload,
    )
    assert duplicate.status_code == 201
    assert duplicate.json()["id"] == created["id"]
    assert duplicate.json()["order_number"] == created["order_number"]

    # Tracking lookup requires matching phone
    order_num = created["order_number"]
    track_ok = client.get(f"/api/v1/public/orders/{order_num}?phone=9876543210")
    assert track_ok.status_code == 200
    assert track_ok.json()["order_number"] == order_num

    track_wrong_phone = client.get(f"/api/v1/public/orders/{order_num}?phone=9999999999")
    assert track_wrong_phone.status_code == 404


def test_order_rejects_unavailable_item_and_missing_delivery_address(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, _ = seeded_owner
    item, _, _, _ = _seed_menu_and_table(db_session, restaurant)

    no_addr = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "order-idem-key-0002"},
        json={
            "order_type": "DELIVERY",
            "payment_method": "COD",
            "customer_name": "Priya Patel",
            "customer_phone": "9876501234",
            "items": [{"menu_item_id": str(item.id), "quantity": 1}],
        },
    )
    assert no_addr.status_code == 400
    assert no_addr.json()["error"]["code"] == "DELIVERY_ADDRESS_REQUIRED"

    item.is_available = False
    db_session.commit()

    sold_out = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "order-idem-key-0003"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "COD",
            "customer_name": "Priya Patel",
            "customer_phone": "9876501234",
            "items": [{"menu_item_id": str(item.id), "quantity": 1}],
        },
    )
    assert sold_out.status_code == 409
    assert sold_out.json()["error"]["code"] == "MENU_ITEM_UNAVAILABLE"


def test_table_order_needs_no_contact_details_and_tracks_by_token(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, _ = seeded_owner
    item, _variant, _addon, qr_token = _seed_menu_and_table(db_session, restaurant)
    line = {"menu_item_id": str(item.id), "quantity": 1}

    # Two table guests with no name or phone: both orders go through.
    first = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "table-anon-0001"},
        json={
            "order_type": "DINE_IN",
            "payment_method": "COD",
            "customer_name": "",
            "customer_phone": "",
            "qr_token": qr_token,
            "items": [line],
        },
    )
    assert first.status_code == 201, first.text
    body = first.json()
    assert body["customer_phone"] == ""
    assert body["customer_name"].startswith("Guest at ")
    token = body["tracking_token"]
    assert token and len(token) >= 16

    second = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "table-anon-0002"},
        json={
            "order_type": "DINE_IN",
            "payment_method": "COD",
            "customer_name": "Riya",
            "qr_token": qr_token,
            "items": [line],
        },
    )
    assert second.status_code == 201, second.text
    assert second.json()["customer_name"] == "Riya"
    assert second.json()["tracking_token"] != token

    tracked = client.get(f"/api/v1/public/orders/{body['order_number']}?token={token}")
    assert tracked.status_code == 200
    assert tracked.json()["id"] == body["id"]

    wrong = client.get(
        f"/api/v1/public/orders/{body['order_number']}?token={second.json()['tracking_token']}"
    )
    assert wrong.status_code == 404
    assert client.get(f"/api/v1/public/orders/{body['order_number']}").status_code == 400


def test_takeaway_still_requires_name_and_phone(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, _ = seeded_owner
    item, _variant, _addon, _qr = _seed_menu_and_table(db_session, restaurant)
    res = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "takeaway-no-phone-01"},
        json={
            "order_type": "TAKEAWAY",
            "payment_method": "COD",
            "customer_name": "Kabir",
            "items": [{"menu_item_id": str(item.id), "quantity": 1}],
        },
    )
    assert res.status_code == 422
    assert res.json()["error"]["message"] == "Please enter your 10-digit mobile number."


def test_owner_sees_which_visit_each_order_is(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    from app.core.security import create_access_token

    restaurant, owner = seeded_owner
    item, _variant, _addon, qr_token = _seed_menu_and_table(db_session, restaurant)
    token = create_access_token(owner.id, owner.restaurant_id, owner.role)
    headers = {"Authorization": f"Bearer {token}"}
    line = {"menu_item_id": str(item.id), "quantity": 1}

    def place(key: str, **extra: object) -> dict:
        res = client.post(
            "/api/v1/public/orders",
            headers={"Idempotency-Key": key},
            json={"payment_method": "COD", "items": [line], **extra},
        )
        assert res.status_code == 201, res.text
        return res.json()

    takeaway = {"order_type": "TAKEAWAY", "customer_name": "Meera"}
    first = place("visit-0001", customer_phone="9811111111", **takeaway)
    rejected = place("visit-0002", customer_phone="9811111111", **takeaway)
    third = place(
        "visit-0003",
        customer_phone="98111 11111",
        guest_device_id="device-aaaa-1111",
        **takeaway,
    )
    # Same device later orders at a table without a phone: still recognised.
    table = place(
        "visit-0004",
        order_type="DINE_IN",
        qr_token=qr_token,
        guest_device_id="device-aaaa-1111",
    )
    stranger = place("visit-0005", order_type="DINE_IN", qr_token=qr_token)

    client.post(
        f"/api/v1/owner/orders/{rejected['id']}/reject",
        headers=headers,
        json={"reason": "Out of stock"},
    )

    listed = {o["id"]: o for o in client.get("/api/v1/owner/orders", headers=headers).json()}
    assert listed[first["id"]]["visit_number"] == 1
    assert listed[third["id"]]["visit_number"] == 2  # the rejected order doesn't count
    assert listed[table["id"]]["visit_number"] == 3
    assert listed[stranger["id"]]["visit_number"] is None

    detail = client.get(f"/api/v1/owner/orders/{table['id']}", headers=headers).json()
    assert detail["visit_number"] == 3
    # Guests never see it.
    assert client.get(
        f"/api/v1/public/orders/{table['order_number']}?token={table['tracking_token']}"
    ).json()["visit_number"] is None
