"""Phase 3 tests for delivery polygon zones, geospatial eligibility, and delivery orders."""

from uuid import UUID

from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.dialects import postgresql
from sqlalchemy.orm import Session

from app.core.security import create_access_token
from app.models.delivery import DeliveryAssignment, DeliveryZone
from app.models.menu import Category, MenuItem
from app.models.restaurant import Restaurant
from app.models.user import User

SAMPLE_SQUARE_POLYGON = {
    "type": "Polygon",
    "coordinates": [
        [
            [77.5800, 12.9600],
            [77.6100, 12.9600],
            [77.6100, 12.9900],
            [77.5800, 12.9900],
            [77.5800, 12.9600],
        ]
    ],
}


def _auth_header(user: User) -> dict[str, str]:
    token = create_access_token(user.id, user.restaurant_id, user.role)
    return {"Authorization": f"Bearer {token}"}


def test_postgis_query_compiles_with_st_covers() -> None:
    point_expr = func.ST_SetSRID(func.ST_MakePoint(77.5946, 12.9716), 4326)
    stmt = select(DeliveryZone).where(func.ST_Covers(DeliveryZone.boundary, point_expr))
    compiled = str(stmt.compile(dialect=postgresql.dialect()))
    assert "ST_Covers" in compiled
    assert "ST_SetSRID" in compiled
    assert "ST_MakePoint" in compiled


def test_delivery_zone_crud_and_eligibility_check(
    client: TestClient, seeded_owner: tuple[Restaurant, User]
) -> None:
    _, owner = seeded_owner
    headers = _auth_header(owner)

    # Reject self-intersecting bowtie polygon
    bad_poly = client.post(
        "/api/v1/owner/delivery-zones",
        headers=headers,
        json={
            "name": "Invalid Bowtie",
            "boundary": {
                "type": "Polygon",
                "coordinates": [
                    [
                        [77.58, 12.96],
                        [77.61, 12.99],
                        [77.61, 12.96],
                        [77.58, 12.99],
                        [77.58, 12.96],
                    ]
                ],
            },
            "delivery_fee_paise": 3000,
        },
    )
    assert bad_poly.status_code == 400
    assert bad_poly.json()["error"]["code"] == "INVALID_POLYGON"

    create_res = client.post(
        "/api/v1/owner/delivery-zones",
        headers=headers,
        json={
            "name": "Central Zone",
            "boundary": SAMPLE_SQUARE_POLYGON,
            "delivery_fee_paise": 4000,
            "min_order_paise": 25000,
            "estimated_delivery_minutes": 35,
        },
    )
    assert create_res.status_code == 201
    zone_id = create_res.json()["id"]

    # Point inside polygon
    inside_res = client.post(
        "/api/v1/public/delivery/check",
        json={"latitude": 12.9750, "longitude": 77.5950},
    )
    assert inside_res.status_code == 200
    assert inside_res.json()["eligible"] is True
    assert inside_res.json()["zone_id"] == zone_id
    assert inside_res.json()["delivery_fee_paise"] == 4000
    assert inside_res.json()["min_order_paise"] == 25000

    # Point outside polygon
    outside_res = client.post(
        "/api/v1/public/delivery/check",
        json={"latitude": 13.0500, "longitude": 77.7000},
    )
    assert outside_res.status_code == 200
    assert outside_res.json()["eligible"] is False
    assert "outside our active delivery area" in outside_res.json()["reason"]


def test_delivery_order_enforces_polygon_and_min_order(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, owner = seeded_owner
    headers = _auth_header(owner)

    cat = Category(restaurant_id=restaurant.id, name="Meals", sort_order=1)
    db_session.add(cat)
    db_session.flush()
    item = MenuItem(
        restaurant_id=restaurant.id,
        category_id=cat.id,
        name="Thali",
        base_price_paise=20000,
        dietary_type="VEG",
    )
    db_session.add(item)
    db_session.commit()

    client.post(
        "/api/v1/owner/delivery-zones",
        headers=headers,
        json={
            "name": "Central Zone",
            "boundary": SAMPLE_SQUARE_POLYGON,
            "delivery_fee_paise": 4000,
            "min_order_paise": 30000,
            "estimated_delivery_minutes": 35,
        },
    )

    # Missing map coordinates
    no_coords = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "deliv-no-coords-001"},
        json={
            "order_type": "DELIVERY",
            "payment_method": "COD",
            "customer_name": "Rohan",
            "customer_phone": "9876543210",
            "delivery_address": {"address_line1": "123 MG Road"},
            "items": [{"menu_item_id": str(item.id), "quantity": 2}],
        },
    )
    assert no_coords.status_code == 400
    assert no_coords.json()["error"]["code"] == "DELIVERY_LOCATION_REQUIRED"

    # Outside polygon
    out_of_zone = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "deliv-out-zone-001"},
        json={
            "order_type": "DELIVERY",
            "payment_method": "COD",
            "customer_name": "Rohan",
            "customer_phone": "9876543210",
            "delivery_address": {
                "address_line1": "Far Suburb",
                "latitude": 13.1000,
                "longitude": 77.7500,
            },
            "items": [{"menu_item_id": str(item.id), "quantity": 2}],
        },
    )
    assert out_of_zone.status_code == 400
    assert out_of_zone.json()["error"]["code"] == "DELIVERY_OUT_OF_ZONE"

    # Inside polygon but below min_order_paise (20000 < 30000)
    below_min = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "deliv-below-min-001"},
        json={
            "order_type": "DELIVERY",
            "payment_method": "COD",
            "customer_name": "Rohan",
            "customer_phone": "9876543210",
            "delivery_address": {
                "address_line1": "Inside Zone",
                "latitude": 12.9750,
                "longitude": 77.5950,
            },
            "items": [{"menu_item_id": str(item.id), "quantity": 1}],
        },
    )
    assert below_min.status_code == 400
    assert below_min.json()["error"]["code"] == "MIN_ORDER_NOT_MET"

    # Valid delivery order (qty 2 => 40000 + 4000 delivery fee = 44000)
    valid_order = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "deliv-valid-001"},
        json={
            "order_type": "DELIVERY",
            "payment_method": "COD",
            "customer_name": "Rohan",
            "customer_phone": "9876543210",
            "delivery_address": {
                "address_line1": "Inside Zone Flat 4B",
                "latitude": 12.9750,
                "longitude": 77.5950,
            },
            "items": [{"menu_item_id": str(item.id), "quantity": 2}],
        },
    )
    assert valid_order.status_code == 201
    created = valid_order.json()
    assert created["delivery_fee_paise"] == 4000
    assert created["total_paise"] == 44000

    assignment = db_session.scalar(
        select(DeliveryAssignment).where(DeliveryAssignment.order_id == UUID(created["id"]))
    )
    assert assignment is not None
    assert assignment.status == "PENDING"
