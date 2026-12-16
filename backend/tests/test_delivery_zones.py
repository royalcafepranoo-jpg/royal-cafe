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


def test_hilly_road_corridor_preview_create_200m_buffer_and_road_availability(
    client: TestClient,
    db_session: Session,
    seeded_owner: tuple[Restaurant, User],
    monkeypatch,
) -> None:
    from geoalchemy2.elements import WKTElement

    from app.services import road_routing

    restaurant, owner = seeded_owner
    # Set restaurant near Magga Morh, Pranoo, Doda (hilly NH-244 terrain)
    restaurant.location = WKTElement("POINT(75.6000 33.0950)", srid=4326)
    cat = Category(restaurant_id=restaurant.id, name="Biryani", sort_order=1)
    db_session.add(cat)
    db_session.flush()
    item = MenuItem(
        restaurant_id=restaurant.id,
        category_id=cat.id,
        name="Veg Dum Biryani",
        base_price_paise=25000,
        dietary_type="VEG",
    )
    db_session.add(item)
    db_session.commit()
    headers = _auth_header(owner)

    # Winding hilly road from restaurant (75.6000, 33.0950) east-northeast (~1.4 km)
    road_coords = [
        [75.6000, 33.0950],
        [75.6050, 33.0960],
        [75.6100, 33.0955],
        [75.6150, 33.0970],
    ]

    route_state = {"road_ok": True, "customer_ok": True}

    def fake_fetch_driving_road(
        origin_lat: float,
        origin_lng: float,
        dest_lat: float,
        dest_lng: float,
        **_kwargs,
    ) -> road_routing.RoadRouteResult:
        # Unreachable ridge spot marked by owner (far south-west off-road)
        if dest_lat < 33.0800 or not route_state["road_ok"]:
            return road_routing.RoadRouteResult(
                road_available=False,
                reason="No drivable road connects the restaurant to this place.",
            )
        # Simulated cross-gorge spot within 200 m as crow flies but no road connection
        if not route_state["customer_ok"]:
            return road_routing.RoadRouteResult(
                road_available=False,
                reason="No drivable road connects to this location.",
            )
        return road_routing.RoadRouteResult(
            road_available=True,
            distance_meters=1650,
            duration_minutes=18,
            coordinates=road_coords,
        )

    monkeypatch.setattr(road_routing, "fetch_driving_road", fake_fetch_driving_road)
    monkeypatch.setattr(
        road_routing,
        "resolve_place_name_at_coords",
        lambda lat, lng, **_kw: "Bhalra" if lat > 33.095 else None,
    )

    # 1. Preview fails cleanly when no road reaches the marked spot
    no_road_preview = client.post(
        "/api/v1/owner/delivery-zones/preview-road",
        headers=headers,
        json={"target_latitude": 33.0700, "target_longitude": 75.5900},
    )
    assert no_road_preview.status_code == 200
    assert no_road_preview.json()["road_available"] is False

    # Saving a disconnected place is rejected
    no_road_create = client.post(
        "/api/v1/owner/delivery-zones/road-corridor",
        headers=headers,
        json={
            "name": "Off-road Ridge",
            "target_latitude": 33.0700,
            "target_longitude": 75.5900,
            "delivery_fee_paise": 5000,
        },
    )
    assert no_road_create.status_code == 400
    assert no_road_create.json()["error"]["code"] == "NO_ROAD_AVAILABLE"

    # 2. Preview + Save a valid marked road place (100m buffer around road)
    preview_ok = client.post(
        "/api/v1/owner/delivery-zones/preview-road",
        headers=headers,
        json={
            "target_latitude": 33.0970,
            "target_longitude": 75.6150,
            "corridor_radius_meters": 100,
        },
    )
    assert preview_ok.status_code == 200
    pdata = preview_ok.json()
    assert pdata["road_available"] is True
    assert pdata["road_distance_meters"] == 1650
    assert len(pdata["route_coordinates"]) == 4
    assert pdata["boundary"]["type"] == "Polygon"

    created_zone = client.post(
        "/api/v1/owner/delivery-zones/road-corridor",
        headers=headers,
        json={
            "name": "Malnai Road",
            "target_latitude": 33.0970,
            "target_longitude": 75.6150,
            "corridor_radius_meters": 100,
            "delivery_fee_paise": 3000,
            "min_order_paise": 15000,
        },
    )
    assert created_zone.status_code == 201, created_zone.text
    zone_data = created_zone.json()
    assert zone_data["zone_type"] == "ROAD_CORRIDOR"
    assert zone_data["corridor_radius_meters"] == 100
    assert zone_data["road_distance_meters"] == 1650
    assert zone_data["road_available"] is True

    # 3. Customer ~65m off the road (within 100m corridor) is eligible (~0.00058 deg lat)
    near_road = client.post(
        "/api/v1/public/delivery/check",
        json={"latitude": 33.0955 + 0.00058, "longitude": 75.6100},
    )
    assert near_road.status_code == 200
    assert near_road.json()["eligible"] is True
    assert near_road.json()["road_verified"] is True
    assert near_road.json()["zone_name"] == "Malnai Road"
    assert near_road.json()["delivery_place"] == "Bhalra"

    # 4. Customer ~165m off the road (outside 100m corridor) is ineligible (~0.00148 deg lat)
    far_off_road = client.post(
        "/api/v1/public/delivery/check",
        json={"latitude": 33.0955 + 0.00148, "longitude": 75.6100},
    )
    assert far_off_road.status_code == 200
    assert far_off_road.json()["eligible"] is False
    assert far_off_road.json()["delivery_place"] is None

    # 5. Customer inside 100m crow-flies but with no connecting road is ineligible
    route_state["customer_ok"] = False
    no_conn = client.post(
        "/api/v1/public/delivery/check",
        json={"latitude": 33.0955 + 0.00058, "longitude": 75.6100},
    )
    assert no_conn.status_code == 200
    assert no_conn.json()["eligible"] is False
    assert "No drivable road" in no_conn.json()["reason"]
    route_state["customer_ok"] = True

    # 6. Place an actual delivery order on that road corridor
    order_res = client.post(
        "/api/v1/public/orders",
        headers={"Idempotency-Key": "road-corridor-order-001"},
        json={
            "order_type": "DELIVERY",
            "payment_method": "COD",
            "customer_name": "Tariq",
            "customer_phone": "9876543210",
            "delivery_address": {
                "address_line1": "Near Malnai Turn",
                "latitude": 33.0968,
                "longitude": 75.6145,
            },
            "items": [{"menu_item_id": str(item.id), "quantity": 1}],
        },
    )
    assert order_res.status_code == 201, order_res.text
    assert order_res.json()["delivery_fee_paise"] == 3000
    assert order_res.json()["delivery_address_snapshot"]["delivery_place"] == "Bhalra"
    assert order_res.json()["delivery_address_snapshot"]["zone_name"] == "Malnai Road"

    # 7. Refreshing road availability disables the zone if the road is no longer connected
    route_state["road_ok"] = False
    refreshed = client.post(
        f"/api/v1/owner/delivery-zones/{zone_data['id']}/refresh-road",
        headers=headers,
    )
    assert refreshed.status_code == 200
    assert refreshed.json()["road_available"] is False
    assert refreshed.json()["is_active"] is False

    after_close = client.post(
        "/api/v1/public/delivery/check",
        json={"latitude": 33.0968, "longitude": 75.6145},
    )
    assert after_close.status_code == 200
    assert after_close.json()["eligible"] is False


def test_bhalra_pin_resolves_to_bhalra_not_kapra_or_nagni() -> None:
    from app.services.road_routing import resolve_place_name_at_coords

    assert resolve_place_name_at_coords(33.02862, 75.68854) == "Bhalra"
