"""Menu categories, items, variants, and add-ons."""

from uuid import UUID

from sqlalchemy import Boolean, CheckConstraint, ForeignKey, Index, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base
from app.models.enums import DietaryType
from app.models.mixins import SoftDeleteMixin, TimestampMixin, UUIDMixin


class Category(UUIDMixin, TimestampMixin, SoftDeleteMixin, Base):
    """Menu category belonging to a restaurant."""

    __tablename__ = "categories"
    __table_args__ = (Index("ix_categories_restaurant_sort", "restaurant_id", "sort_order"),)

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    name: Mapped[str] = mapped_column(String(100), nullable=False)
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    sort_order: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    items: Mapped[list["MenuItem"]] = relationship(back_populates="category")


class MenuItem(UUIDMixin, TimestampMixin, SoftDeleteMixin, Base):
    """Individual dish or beverage item."""

    __tablename__ = "menu_items"
    __table_args__ = (
        CheckConstraint("base_price_paise >= 0", name="ck_menu_items_base_price_nonneg"),
        Index("ix_menu_items_rest_cat_avail", "restaurant_id", "category_id", "is_available"),
        Index("ix_menu_items_rest_featured", "restaurant_id", "is_featured"),
    )

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    category_id: Mapped[UUID] = mapped_column(
        ForeignKey("categories.id"), nullable=False, index=True
    )
    name: Mapped[str] = mapped_column(String(140), nullable=False)
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    image_url: Mapped[str | None] = mapped_column(String(500), nullable=True)
    base_price_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    dietary_type: Mapped[str] = mapped_column(String(16), default=DietaryType.NONE, nullable=False)
    is_available: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    is_featured: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    sort_order: Mapped[int] = mapped_column(Integer, default=0, nullable=False)

    category: Mapped[Category] = relationship(back_populates="items")
    variants: Mapped[list["ItemVariant"]] = relationship(
        back_populates="menu_item", cascade="all, delete-orphan"
    )
    addons: Mapped[list["ItemAddon"]] = relationship(
        back_populates="menu_item", cascade="all, delete-orphan"
    )


class ItemVariant(UUIDMixin, TimestampMixin, Base):
    """Portion or style variation for a menu item (e.g., Half/Full)."""

    __tablename__ = "item_variants"

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    menu_item_id: Mapped[UUID] = mapped_column(
        ForeignKey("menu_items.id", ondelete="CASCADE"), nullable=False, index=True
    )
    name: Mapped[str] = mapped_column(String(80), nullable=False)
    price_delta_paise: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    is_default: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    is_available: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    menu_item: Mapped[MenuItem] = relationship(back_populates="variants")


class ItemAddon(UUIDMixin, TimestampMixin, Base):
    """Optional paid add-on for a menu item (e.g., Extra Cheese)."""

    __tablename__ = "item_addons"
    __table_args__ = (CheckConstraint("price_paise >= 0", name="ck_item_addons_price_nonneg"),)

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    menu_item_id: Mapped[UUID] = mapped_column(
        ForeignKey("menu_items.id", ondelete="CASCADE"), nullable=False, index=True
    )
    name: Mapped[str] = mapped_column(String(80), nullable=False)
    price_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    is_available: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    menu_item: Mapped[MenuItem] = relationship(back_populates="addons")
