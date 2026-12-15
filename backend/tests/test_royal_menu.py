"""The Royal Cafe menu loader replaces the sample menu without breaking history."""

from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models.enums import DietaryType
from app.models.menu import Category, MenuItem
from app.models.restaurant import Restaurant
from app.models.user import User
from app.seeds.royal_menu import (
    MENU,
    RESTAURANT_NAME,
    apply_royal_menu,
    photo_for,
    refresh_photos,
)


def _add_sample_dish(db: Session, restaurant: Restaurant) -> MenuItem:
    cat = Category(restaurant_id=restaurant.id, name="Starters", sort_order=1)
    db.add(cat)
    db.flush()
    dish = MenuItem(
        restaurant_id=restaurant.id,
        category_id=cat.id,
        name="Old Sample Dish",
        base_price_paise=10000,
        dietary_type=DietaryType.VEG,
    )
    db.add(dish)
    db.commit()
    return dish


def test_royal_menu_replaces_sample_menu(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, _ = seeded_owner
    old = _add_sample_dish(db_session, restaurant)

    assert apply_royal_menu(db_session, restaurant) is True
    db_session.commit()

    # Old dish is soft-deleted, not removed, so past orders keep their reference.
    db_session.refresh(old)
    assert old.deleted_at is not None

    res = client.get("/api/v1/public/menu")
    assert res.status_code == 200
    body = res.json()
    names = {item["name"] for item in body["items"]}
    assert "Old Sample Dish" not in names
    assert len(names) == sum(len(s.dishes) for s in MENU)
    assert [c["name"] for c in body["categories"]][:2] == ["Veg Pizza", "Non-Veg Pizza"]

    margherita = next(i for i in body["items"] if i["name"] == "Margherita")
    assert margherita["base_price_paise"] == 13000
    sizes = {v["name"]: v["price_delta_paise"] for v in margherita["variants"]}
    assert sizes == {"Small": 0, "Medium": 13000, "Large": 31000}
    assert margherita["image_url"] == photo_for("Margherita")

    info = client.get("/api/v1/public/restaurant").json()
    assert info["name"] == RESTAURANT_NAME
    assert info["logo_url"] == "/images/royal-logo.jpg"


def test_royal_menu_is_idempotent_unless_forced(
    db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, _ = seeded_owner
    assert apply_royal_menu(db_session, restaurant) is True
    db_session.commit()
    assert apply_royal_menu(db_session, restaurant) is False

    assert apply_royal_menu(db_session, restaurant, force=True) is True
    db_session.commit()
    live = db_session.scalars(
        select(MenuItem).where(
            MenuItem.restaurant_id == restaurant.id, MenuItem.deleted_at.is_(None)
        )
    ).all()
    assert len(live) == sum(len(s.dishes) for s in MENU)


def test_every_dish_has_a_photo_and_refresh_keeps_uploads(
    db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    restaurant, _ = seeded_owner
    apply_royal_menu(db_session, restaurant)
    db_session.commit()
    items = db_session.scalars(select(MenuItem).where(MenuItem.deleted_at.is_(None))).all()
    assert all(
        i.image_url and (i.image_url.startswith("/menu-photos/") or i.image_url.startswith("https://"))
        for i in items
    )

    mojito = next(i for i in items if i.name == "Mint Mojito")
    shake = next(i for i in items if i.name == "Oreo Shake")
    mojito.image_url = None  # e.g. loaded before photos existed
    shake.image_url = "/uploads/owner-photo.jpg"  # owner uploaded their own
    db_session.commit()

    assert refresh_photos(db_session, restaurant) == 1
    assert mojito.image_url == photo_for("Mint Mojito")
    assert shake.image_url == "/uploads/owner-photo.jpg"


def test_local_photo_copy_is_preferred(tmp_path, monkeypatch) -> None:
    from app.seeds import royal_menu as rm

    monkeypatch.setattr(rm, "MENU_PHOTO_DIR", tmp_path)
    assert rm.photo_for("Paneer Tikka Butter Masala").startswith("https://commons.")
    (tmp_path / "paneer-pizza-2.jpg").write_bytes(b"jpg")
    assert rm.photo_for("Paneer Tikka Butter Masala") == "/menu-photos/paneer-pizza-2.jpg"
    assert rm.local_photo_name("Bowl ~ Ice cream.jpg") == "bowl-ice-cream.jpg"
