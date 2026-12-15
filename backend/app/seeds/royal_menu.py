"""Royal Cafe and Restaurant: real menu (from PIZZA_1.pdf) and branding.

Run against an existing database to replace the sample menu:

    python -m app.seeds.royal_menu            # skip if already applied
    python -m app.seeds.royal_menu --force    # re-apply from scratch

Old categories and dishes are soft-deleted (deleted_at set), never hard
deleted, so past orders that reference them stay intact.

Dish photos are openly licensed images on Wikimedia Commons; authors and
licences are listed in docs/image-credits.md. Dishes without a suitable
free photo get image_url=None and the apps show the Royal logo instead.
"""

from __future__ import annotations

import re
import sys
import unicodedata
from dataclasses import dataclass, field
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import quote

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.database import SessionLocal
from app.models.enums import DietaryType
from app.models.menu import Category, ItemVariant, MenuItem
from app.models.restaurant import Restaurant

RESTAURANT_NAME = "Royal Cafe and Restaurant"
RESTAURANT_DESCRIPTION = (
    "Hand-stretched pizzas with desi twists, loaded pastas, tacos, thick shakes "
    "and mojitos, made fresh to order."
)
LOGO_URL = "/images/royal-logo.jpg"
THEME_COLORS = {
    "primary_color": "#151C36",  # royal navy
    "accent_color": "#946512",  # deep gold
    "surface_color": "#FAF7F1",  # warm cream
}


def commons(file_name: str, width: int = 960) -> str:
    """Resized copy of a Wikimedia Commons file, via Special:FilePath."""
    return f"https://commons.wikimedia.org/wiki/Special:FilePath/{quote(file_name)}?width={width}"


BANNER_URL = commons("Neapolitan_pizza.jpg", 1280)


class P:
    """Photo URLs, one per kind of dish."""

    MARGHERITA = commons("Pizza_Margherita_stu_spivack.jpg")
    VEG_PIZZA = commons("Pizza_with_tomato,_sun-dried_tomato_and_onion.jpg")
    PANEER_PIZZA = commons("Pizza_food.jpg")
    LOADED_PIZZA = commons("Supreme_pizza.jpg")
    CHICKEN_PIZZA = commons("Pizza_Tikka.JPG")
    CLASSIC_PIZZA = commons("Neapolitan_pizza.jpg")
    PASTA = commons("Penne_with_eggplant_and_basil_in_yogurt-tomato_sauce.jpg")
    FRIES = commons("French_Fries.JPG")
    QUESADILLA = commons("Quesadillas1.jpg")
    CAPPUCCINO = commons("Cappuccino_at_Sightglass_Coffee.jpg")
    COLD_COFFEE = commons("Latte_macchiato_with_coffee_beans.jpg")
    SHAKE = commons("Strawberry_milk_shake_(cropped).jpg")
    CHOCO_LAVA = commons("Chocolate_Fondant.jpg")


VEG, NON_VEG = DietaryType.VEG, DietaryType.NON_VEG
SIZES = ("Small", "Medium", "Large")


@dataclass
class Dish:
    name: str
    price: int  # rupees; for sized pizzas this is the Small price
    dietary: str = VEG
    description: str | None = None
    image: str | None = None
    sizes: tuple[int, int, int] | None = None  # Small/Medium/Large in rupees
    options: tuple[str, ...] = ()  # same-price choices, shown as variants
    featured: bool = False


@dataclass
class Section:
    name: str
    description: str | None
    dishes: list[Dish] = field(default_factory=list)


def pizza(
    name, small, medium, large, toppings=None, image=P.VEG_PIZZA, dietary=VEG, featured=False
):
    return Dish(
        name=name,
        price=small,
        dietary=dietary,
        description=toppings,
        image=image,
        sizes=(small, medium, large),
        featured=featured,
    )


MENU: list[Section] = [
    Section(
        "Veg Pizza",
        "Available in Small, Medium and Large",
        [
            pizza(
                "Margherita",
                130,
                260,
                440,
                "Classic tomato sauce and cheese",
                image=P.MARGHERITA,
                featured=True,
            ),
            pizza("Farm House", 200, 450, 580, "Onion, capsicum, mushroom, tomato", featured=True),
            pizza(
                "Paneer Tikka Butter Masala",
                200,
                450,
                580,
                "Paneer tikka, onion, capsicum, red paprika",
                image=P.PANEER_PIZZA,
                featured=True,
            ),
            pizza(
                "Lovers Bite", 155, 400, 495, "Capsicum, sweet corn, paneer", image=P.PANEER_PIZZA
            ),
            pizza(
                "Spring Filling", 155, 400, 495, "Mushroom, olive, sweet corn", image=P.LOADED_PIZZA
            ),
            pizza(
                "Tandoori Special",
                200,
                470,
                590,
                "Onion, capsicum, tomato, red paprika, mushroom, paneer, tandoori dip",
                image=P.PANEER_PIZZA,
            ),
            pizza(
                "Peri Peri Pizza",
                200,
                470,
                590,
                "Onion, capsicum, mushroom, paneer, olive, peri peri dip",
                image=P.LOADED_PIZZA,
            ),
            pizza(
                "Garlic To Pizza",
                200,
                470,
                590,
                "Hot garlic dip, onion, capsicum, mushroom, paneer, jalapeño dip",
            ),
            pizza(
                "Royal Paneer",
                200,
                470,
                590,
                "Onion, capsicum, paneer, sweet corn, olive",
                image=P.PANEER_PIZZA,
                featured=True,
            ),
        ],
    ),
    Section(
        "Non-Veg Pizza",
        "Available in Small, Medium and Large",
        [
            pizza(
                "Peri Peri Chicken",
                200,
                490,
                600,
                "Onion, capsicum, mushroom, olive, chicken tikka",
                image=P.CHICKEN_PIZZA,
                dietary=NON_VEG,
            ),
            pizza(
                "Chicken Lababdar",
                200,
                490,
                600,
                "Onion, capsicum, mushroom, olive, chicken tikka",
                image=P.CHICKEN_PIZZA,
                dietary=NON_VEG,
            ),
            pizza(
                "Malai Chicken Pizza",
                200,
                490,
                610,
                "Onion, capsicum, mushroom, malai chicken, jalapeño",
                image=P.CHICKEN_PIZZA,
                dietary=NON_VEG,
            ),
            pizza(
                "Tandoori Chicken Pizza",
                200,
                500,
                620,
                "Onion, capsicum, olive, mushroom, tandoori dip, tandoori chicken",
                image=P.CHICKEN_PIZZA,
                dietary=NON_VEG,
                featured=True,
            ),
        ],
    ),
    Section(
        "Classic Pizza",
        "Quick, simple and value for money",
        [
            Dish("Onion Capsicum Pizza", 120, image=P.CLASSIC_PIZZA),
            Dish("Capsicum Paneer Pizza", 120, image=P.CLASSIC_PIZZA),
            Dish("Onion Paneer Pizza", 120, image=P.CLASSIC_PIZZA),
        ],
    ),
    Section(
        "Stuffed Garlic Bread",
        None,
        [
            Dish("Sweet Corn, Jalapeño & Cheese Garlic Bread", 130),
            Dish("Paneer Tikka Butter Masala Garlic Bread", 130),
            Dish("Chicken Tikka Jalapeño Garlic Bread", 170, dietary=NON_VEG),
        ],
    ),
    Section(
        "Tacos",
        None,
        [
            Dish("Paneer Tikka Taco", 130, description="Paneer tikka, butter masala, red paprika"),
            Dish("Mushroom Corn Taco", 130, description="Mushroom, sweet corn, onion"),
            Dish("Paneer Sweet Corn Taco", 130, description="Paneer, sweet corn"),
        ],
    ),
    Section(
        "Pasta",
        None,
        [
            Dish(
                "Mexican Red Sauce Pasta",
                140,
                image=P.PASTA,
                description="Exotic red sauce, onion, capsicum, mushroom, olive and cheese",
            ),
            Dish(
                "American White Sauce Pasta",
                150,
                image=P.PASTA,
                description="Onion, capsicum, sweet corn, mushroom, olive and cheese",
            ),
            Dish(
                "Indiana Tandoori Pasta",
                140,
                image=P.PASTA,
                description="Onion, capsicum, mushroom, red paprika and cheese",
            ),
            Dish(
                "Chicken White Sauce Pasta",
                180,
                dietary=NON_VEG,
                image=P.PASTA,
                description="Onion, capsicum, sweet corn, mushroom, olive and cheese",
            ),
            Dish(
                "Chicken Red Sauce Pasta",
                170,
                dietary=NON_VEG,
                image=P.PASTA,
                description="Exotic red sauce, onion, capsicum, mushroom, olive and cheese",
            ),
            Dish(
                "Chicken Indiana Tandoori Pasta",
                170,
                dietary=NON_VEG,
                image=P.PASTA,
                description="Onion, capsicum, mushroom, red paprika and cheese",
            ),
        ],
    ),
    Section(
        "Fries & Sides",
        None,
        [
            Dish("Peri Peri Fries", 90, image=P.FRIES, featured=True),
            Dish("Cheese Fries", 80, image=P.FRIES),
            Dish("Garlic Bread Sticks", 80),
        ],
    ),
    Section(
        "Quesadillas",
        "Tortilla wraps, 3 pieces",
        [
            Dish(
                "Quesadillas (3 pcs)",
                100,
                image=P.QUESADILLA,
                options=("Paneer, sweet corn & cheese", "Mushroom, olive & cheese"),
            ),
        ],
    ),
    Section(
        "Coffee",
        None,
        [
            Dish("Cappuccino", 60, image=P.CAPPUCCINO),
            Dish("Cold Coffee with Ice Cream", 100, image=P.COLD_COFFEE),
        ],
    ),
    Section(
        "Shakes",
        None,
        [
            Dish(f"{flavour} Shake", price, image=P.SHAKE)
            for flavour, price in [
                ("Oreo", 120),
                ("KitKat", 120),
                ("Chocolate", 110),
                ("Strawberry", 100),
                ("Mango", 100),
                ("Blueberry", 100),
                ("Banana", 100),
                ("Orange", 100),
                ("Green Apple", 100),
                ("Vanilla", 100),
            ]
        ],
    ),
    Section(
        "Mojitos",
        None,
        [
            Dish(f"{flavour} Mojito", 100)
            for flavour in ["Mint", "Green Mint", "Green Apple", "Curacao Blue", "Orange"]
        ],
    ),
    Section(
        "Desserts",
        None,
        [
            Dish("Choco Lava Cake", 80, image=P.CHOCO_LAVA),
            Dish("Ice Cream", 60),
        ],
    ),
]


# One photo per dish (Wikimedia Commons file names; credits in docs/image-credits.md).
# Applied on load and refreshed on every run, so new photos reach existing databases.
DISH_PHOTOS: dict[str, str] = {
    # Veg pizza
    "Margherita": "Pizza Margherita stu spivack.jpg",
    "Farm House": "FarmhousePizza Monopoly Mumbai.jpg",
    "Paneer Tikka Butter Masala": "Paneer Pizza 2.jpg",
    "Lovers Bite": "Sweet corn pizza.jpg",
    "Spring Filling": "Pizza with green olives, red onions and mushrooms.jpg",
    "Tandoori Special": "Indian-style pizza (1).jpg",
    "Peri Peri Pizza": "Supreme pizza.jpg",
    "Garlic To Pizza": "Farmhouse Pizza-Domino's-Ahmedabad-Gujarat-202013-1.jpg",
    "Royal Paneer": "Malai Paneer Pizza from India.jpg",
    # Non-veg pizza
    "Peri Peri Chicken": "Chicken tikka pizza with mint drizzle.jpg",
    "Chicken Lababdar": "Pizza Tikka.JPG",
    "Malai Chicken Pizza": "Chicken tandoori pizza. Amazing..jpg",
    "Tandoori Chicken Pizza": "Tandoori Chicken Pizza.jpg",
    # Classic pizza
    "Onion Capsicum Pizza": "Pizza with tomato, sun-dried tomato and onion.jpg",
    "Capsicum Paneer Pizza": "Paneer Tikka Pizza.jpg",
    "Onion Paneer Pizza": "Pizza food.jpg",
    # Stuffed garlic bread
    "Sweet Corn, Jalapeño & Cheese Garlic Bread": "Garlic stuffed bread.jpg",
    "Paneer Tikka Butter Masala Garlic Bread": "Cheese Garlic Bread.jpg",
    "Chicken Tikka Jalapeño Garlic Bread": "Garlic bread with cheese.jpg",
    # Tacos
    "Paneer Tikka Taco": "Vegetarian tacos at Cabuche.jpg",
    "Mushroom Corn Taco": "Taco de portobello.jpg",
    "Paneer Sweet Corn Taco": "02 Vegetarian Taco - California Taqueria.jpg",
    # Pasta
    "Mexican Red Sauce Pasta": "A plate of red sauce pasta.jpg",
    "American White Sauce Pasta": "White Sauce Pasta at a restaurant in Kolkata, India.jpg",
    "Indiana Tandoori Pasta": "Red sauce pasta.jpg",
    "Chicken White Sauce Pasta": "White Sauce Pasta at a restaurant in Kolkata, India.jpg",
    "Chicken Red Sauce Pasta": "A plate of red sauce pasta.jpg",
    "Chicken Indiana Tandoori Pasta": "Red sauce pasta.jpg",
    # Fries & sides
    "Peri Peri Fries": "Peri peri fries.jpg",
    "Cheese Fries": "Cheese Fries.jpg",
    "Garlic Bread Sticks": (
        "2021-02-23 20 19 40 Garlic breadsticks at the Olive Garden in Fair Lakes, "
        "Fairfax County, Virginia.jpg"
    ),
    "Quesadillas (3 pcs)": "Quesadillas1.jpg",
    # Coffee
    "Cappuccino": "Cappuccino at Sightglass Coffee.jpg",
    "Cold Coffee with Ice Cream": "Cold coffee filled with ice cream.jpg",
    # Shakes
    "Oreo Shake": "Oreo milkshake - Creperie Doux Sourire 2025-05-03.jpg",
    "KitKat Shake": "Kitkat thick shake.jpg",
    "Chocolate Shake": "Chocolate milkshake.jpg",
    "Strawberry Shake": "Strawberry milk shake (cropped).jpg",
    "Mango Shake": "Mango milkshake.jpg",
    "Blueberry Shake": "Blueberry Milkshake.jpg",
    "Banana Shake": "Banana Milkshake.jpg",
    "Orange Shake": "Mango milkshake.jpg",
    "Green Apple Shake": "Vanilla milkshake at Lunchbox Laboratories.jpg",
    "Vanilla Shake": "Vanilla milkshake at Lunchbox Laboratories.jpg",
    # Mojitos
    "Mint Mojito": "Mojito glass.jpg",
    "Green Mint Mojito": "Mojito glass.jpg",
    "Green Apple Mojito": "Green Apple Mojito.jpg",
    "Curacao Blue Mojito": "Blue Lagoon at the Mandarin Oriental, Washington DC.jpg",
    "Orange Mojito": "Drinks - Virgin Mojito, Orange Juice.jpg",
    # Desserts
    "Choco Lava Cake": "Choco Lava Cake with Vanilla Ice Cream.jpg",
    "Ice Cream": "Bowl ~ Ice cream.jpg",
}


MENU_PHOTO_DIR = Path(__file__).resolve().parents[1] / "static" / "dishes"
MENU_PHOTO_URL_PREFIX = "/menu-photos/"


def local_photo_name(commons_file: str) -> str:
    """Commons file name -> local file name, e.g. "Paneer Pizza 2.jpg" -> "paneer-pizza-2.jpg".

    Must match the names written by tools/download-dish-photos.ps1.
    """
    stem = re.sub(r"\.(jpe?g)$", "", commons_file, flags=re.IGNORECASE).lower()
    stem = unicodedata.normalize("NFKD", stem)
    stem = re.sub(r"[^a-z0-9]+", "-", stem).strip("-")[:60]
    return f"{stem}.jpg"


def banner_photo() -> str:
    local = local_photo_name("Neapolitan pizza.jpg")
    if (MENU_PHOTO_DIR / local).is_file():
        return MENU_PHOTO_URL_PREFIX + local
    return BANNER_URL


def photo_for(dish_name: str, fallback: str | None = None) -> str | None:
    """Local copy if it was downloaded into the project, otherwise the Commons URL."""
    file_name = DISH_PHOTOS.get(dish_name)
    if not file_name:
        return fallback
    local = local_photo_name(file_name)
    if (MENU_PHOTO_DIR / local).is_file():
        return MENU_PHOTO_URL_PREFIX + local
    return commons(file_name.replace(" ", "_"))


def refresh_photos(db: Session, restaurant: Restaurant) -> int:
    """Set DISH_PHOTOS on live dishes that still use a seeded or empty image.

    Photos the owner uploaded (/uploads/...) are never replaced.
    """
    updated = 0
    banner = banner_photo()
    if (
        not (restaurant.banner_url or "").startswith("/uploads/")
        and restaurant.banner_url != banner
    ):
        restaurant.banner_url = banner
        updated += 1
    for item in db.scalars(
        select(MenuItem).where(
            MenuItem.restaurant_id == restaurant.id, MenuItem.deleted_at.is_(None)
        )
    ):
        if item.image_url and item.image_url.startswith("/uploads/"):
            continue
        new_url = photo_for(item.name)
        if new_url and item.image_url != new_url:
            item.image_url = new_url
            updated += 1
    return updated


def _paise(rupees: int) -> int:
    return rupees * 100


def apply_royal_menu(db: Session, restaurant: Restaurant, *, force: bool = False) -> bool:
    """Replace the restaurant's menu with the Royal menu. Returns True if applied."""
    already = db.scalar(
        select(Category).where(
            Category.restaurant_id == restaurant.id,
            Category.name == MENU[0].name,
            Category.deleted_at.is_(None),
        )
    )
    if already is not None and not force:
        return False

    now = datetime.now(UTC)
    for item in db.scalars(
        select(MenuItem).where(
            MenuItem.restaurant_id == restaurant.id, MenuItem.deleted_at.is_(None)
        )
    ):
        item.deleted_at = now
        item.is_available = False
        item.is_featured = False
    for cat in db.scalars(
        select(Category).where(
            Category.restaurant_id == restaurant.id, Category.deleted_at.is_(None)
        )
    ):
        cat.deleted_at = now
        cat.is_active = False

    restaurant.name = RESTAURANT_NAME
    restaurant.description = RESTAURANT_DESCRIPTION
    restaurant.logo_url = LOGO_URL
    restaurant.banner_url = banner_photo()
    restaurant.theme_config = {**(restaurant.theme_config or {}), **THEME_COLORS}

    for cat_order, section in enumerate(MENU, start=1):
        category = Category(
            restaurant_id=restaurant.id,
            name=section.name,
            description=section.description,
            sort_order=cat_order,
        )
        db.add(category)
        db.flush()

        for item_order, dish in enumerate(section.dishes, start=1):
            item = MenuItem(
                restaurant_id=restaurant.id,
                category_id=category.id,
                name=dish.name,
                description=dish.description,
                image_url=photo_for(dish.name, dish.image),
                base_price_paise=_paise(dish.price),
                dietary_type=dish.dietary,
                is_featured=dish.featured,
                sort_order=item_order,
            )
            db.add(item)
            db.flush()

            if dish.sizes:
                small = dish.sizes[0]
                for size_name, size_price in zip(SIZES, dish.sizes, strict=True):
                    db.add(
                        ItemVariant(
                            restaurant_id=restaurant.id,
                            menu_item_id=item.id,
                            name=size_name,
                            price_delta_paise=_paise(size_price - small),
                            is_default=size_name == "Small",
                        )
                    )
            for idx, option in enumerate(dish.options):
                db.add(
                    ItemVariant(
                        restaurant_id=restaurant.id,
                        menu_item_id=item.id,
                        name=option,
                        price_delta_paise=0,
                        is_default=idx == 0,
                    )
                )
    db.flush()
    return True


def main() -> None:
    force = "--force" in sys.argv
    settings = get_settings()
    with SessionLocal() as db:
        restaurant = db.scalar(
            select(Restaurant).where(Restaurant.slug == settings.default_restaurant_slug)
        )
        if restaurant is None:
            print("No restaurant found. Run `python -m app.seeds.seed_dev` first.")
            sys.exit(1)
        applied = apply_royal_menu(db, restaurant, force=force)
        photos = refresh_photos(db, restaurant)
        db.commit()
        if applied:
            dishes = sum(len(s.dishes) for s in MENU)
            print(f"Royal menu applied: {len(MENU)} categories, {dishes} dishes.")
        else:
            print("Royal menu already present. Use --force to re-apply.")
        print(f"Dish photos updated: {photos}.")


if __name__ == "__main__":
    main()
