"""Idempotent development data seeder.

Creates a neutral default restaurant, an owner user for local testing,
and realistic sample menu categories/items/variants/add-ons and tables.
"""

import os

from geoalchemy2.elements import WKTElement
from sqlalchemy import select

from app.core.config import get_settings
from app.core.database import SessionLocal
from app.core.security import generate_qr_token, hash_password
from app.models.delivery import DeliveryZone
from app.models.enums import UserRole
from app.models.restaurant import Restaurant
from app.models.table import QRCode, RestaurantTable
from app.models.user import User
from app.seeds.royal_menu import (
    BANNER_URL,
    LOGO_URL,
    RESTAURANT_DESCRIPTION,
    RESTAURANT_NAME,
    THEME_COLORS,
    apply_royal_menu,
)


def seed_dev_data() -> None:
    """Seed baseline restaurant, owner user, sample menu, and tables idempotently."""
    settings = get_settings()
    owner_email = os.getenv("SEED_OWNER_EMAIL", "owner@example.com").lower()
    owner_password = os.getenv("SEED_OWNER_PASSWORD", "LocalDevOwner!123")

    with SessionLocal() as db:
        restaurant = db.scalar(
            select(Restaurant).where(Restaurant.slug == settings.default_restaurant_slug)
        )
        if restaurant is None:
            restaurant = Restaurant(
                slug=settings.default_restaurant_slug,
                name=RESTAURANT_NAME,
                description=RESTAURANT_DESCRIPTION,
                logo_url=LOGO_URL,
                banner_url=BANNER_URL,
                phone="+91-0000000000",
                email=owner_email,
                address_line="Configured Restaurant Address, India",
                location=WKTElement("POINT(77.5946 12.9716)", srid=4326),
                opening_hours={
                    "monday": {"open": "11:00", "close": "23:00", "closed": False},
                    "tuesday": {"open": "11:00", "close": "23:00", "closed": False},
                    "wednesday": {"open": "11:00", "close": "23:00", "closed": False},
                    "thursday": {"open": "11:00", "close": "23:00", "closed": False},
                    "friday": {"open": "11:00", "close": "23:30", "closed": False},
                    "saturday": {"open": "11:00", "close": "23:30", "closed": False},
                    "sunday": {"open": "11:00", "close": "23:00", "closed": False},
                },
                theme_config=dict(THEME_COLORS),
                tax_config={"tax_enabled": True, "tax_rate_bps": 500, "tax_label": "Taxes"},
            )
            db.add(restaurant)
            db.flush()

        owner = db.scalar(select(User).where(User.email == owner_email))
        if owner is None:
            owner = User(
                restaurant_id=restaurant.id,
                full_name="Restaurant Owner",
                email=owner_email,
                phone="+91-0000000000",
                password_hash=hash_password(owner_password),
                role=UserRole.OWNER,
            )
            db.add(owner)

        # Real menu and branding for Royal Cafe and Restaurant (skips if already present).
        apply_royal_menu(db, restaurant)

        existing_table = db.scalar(
            select(RestaurantTable).where(RestaurantTable.restaurant_id == restaurant.id)
        )
        if existing_table is None:
            for num in range(1, 4):
                table = RestaurantTable(
                    restaurant_id=restaurant.id,
                    table_number=f"Table {num}",
                    capacity=4,
                )
                db.add(table)
                db.flush()
                db.add(
                    QRCode(
                        restaurant_id=restaurant.id,
                        table_id=table.id,
                        token=generate_qr_token(),
                    )
                )

        existing_zone = db.scalar(
            select(DeliveryZone).where(DeliveryZone.restaurant_id == restaurant.id)
        )
        if existing_zone is None:
            db.add(
                DeliveryZone(
                    restaurant_id=restaurant.id,
                    name="Primary Local Zone (Sample)",
                    boundary=WKTElement(
                        "POLYGON(("
                        "77.5700 12.9500, "
                        "77.6200 12.9500, "
                        "77.6200 12.9950, "
                        "77.5700 12.9950, "
                        "77.5700 12.9500"
                        "))",
                        srid=4326,
                    ),
                    delivery_fee_paise=4000,
                    min_order_paise=20000,
                    estimated_delivery_minutes=35,
                    is_active=True,
                )
            )

        db.commit()
        print(f"Seed complete for restaurant '{restaurant.slug}' (owner: {owner_email}).")


if __name__ == "__main__":
    seed_dev_data()
