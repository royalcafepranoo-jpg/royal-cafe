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
