"""Phase 2 tests for restaurant configuration and menu/category management APIs."""

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session

from app.core.security import create_access_token, hash_password
from app.models.enums import UserRole
from app.models.restaurant import Restaurant
from app.models.user import User


def _auth_header(user: User) -> dict[str, str]:
    token = create_access_token(user.id, user.restaurant_id, user.role)
    return {"Authorization": f"Bearer {token}"}


def test_public_and_owner_restaurant_config(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, owner = seeded_owner

    public_res = client.get("/api/v1/public/restaurant")
    assert public_res.status_code == 200
    assert public_res.json()["name"] == restaurant.name
    assert public_res.json()["map_config"]["provider"] == "osm"

    patch_res = client.patch(
        "/api/v1/owner/restaurant",
        headers=_auth_header(owner),
        json={
            "name": "Updated Test Kitchen",
            "tax_config": {"tax_enabled": True, "tax_rate_bps": 500, "tax_label": "GST"},
            "delivery_enabled": False,
        },
    )
    assert patch_res.status_code == 200
    body = patch_res.json()
    assert body["name"] == "Updated Test Kitchen"
    assert body["tax_config"]["tax_rate_bps"] == 500
    assert body["delivery_enabled"] is False

    # Staff cannot modify restaurant configuration
    staff = User(
        restaurant_id=restaurant.id,
        full_name="Kitchen Staff",
        email="staff@example.com",
        password_hash=hash_password("StaffPass123!"),
        role=UserRole.STAFF,
    )
    db_session.add(staff)
    db_session.commit()

    forbidden_res = client.patch(
        "/api/v1/owner/restaurant",
        headers=_auth_header(staff),
        json={"name": "Unauthorized Change"},
    )
    assert forbidden_res.status_code == 403


def test_category_menu_item_crud_filters_and_upload(
    client: TestClient, seeded_owner: tuple[Restaurant, User]
) -> None:
    _, owner = seeded_owner
    headers = _auth_header(owner)

    cat_res = client.post(
        "/api/v1/owner/categories",
        headers=headers,
        json={"name": "Tandoor", "description": "Clay oven specialties", "sort_order": 1},
    )
    assert cat_res.status_code == 201
    category_id = cat_res.json()["id"]

    item_res = client.post(
        "/api/v1/owner/menu-items",
        headers=headers,
        json={
            "category_id": category_id,
            "name": "Paneer Tikka",
            "description": "Smoky cottage cheese cubes",
            "base_price_paise": 28000,
            "dietary_type": "VEG",
            "is_featured": True,
            "variants": [{"name": "Half", "price_delta_paise": 0, "is_default": True}],
            "addons": [{"name": "Mint Chutney", "price_paise": 2500}],
        },
    )
    assert item_res.status_code == 201
    item_id = item_res.json()["id"]
    assert len(item_res.json()["variants"]) == 1
    assert len(item_res.json()["addons"]) == 1

    # Public menu filtering
    menu_res = client.get("/api/v1/public/menu?dietary=VEG&search=paneer&featured=true")
    assert menu_res.status_code == 200
    assert len(menu_res.json()["items"]) == 1
    assert menu_res.json()["items"][0]["name"] == "Paneer Tikka"

    detail_res = client.get(f"/api/v1/public/menu/{item_id}")
    assert detail_res.status_code == 200
    assert detail_res.json()["id"] == item_id

    # Toggle availability
    avail_res = client.patch(
        f"/api/v1/owner/menu-items/{item_id}/availability",
        headers=headers,
        json={"is_available": False},
    )
    assert avail_res.status_code == 200
    assert avail_res.json()["is_available"] is False

    # Upload validation: reject non-image, accept PNG
    bad_upload = client.post(
        "/api/v1/owner/uploads/image",
        headers=headers,
        files={"file": ("notes.txt", b"not-an-image", "text/plain")},
    )
    assert bad_upload.status_code == 400

    png_bytes = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"
    ok_upload = client.post(
        "/api/v1/owner/uploads/image",
        headers=headers,
        files={"file": ("dish.png", png_bytes, "image/png")},
    )
    assert ok_upload.status_code == 200
    assert ok_upload.json()["url"].startswith("/uploads/")
