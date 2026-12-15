"""Orders, order items, and immutable order status history models."""

from datetime import datetime
from typing import Any
from uuid import UUID

from geoalchemy2 import Geography
from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Index, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base
from app.models.enums import OrderPaymentStatus, OrderStatus
from app.models.mixins import JSONType, TimestampMixin, UUIDMixin, utc_now


class Order(UUIDMixin, TimestampMixin, Base):
    """Core order aggregate with server-computed totals and idempotency protection."""

    __tablename__ = "orders"
    __table_args__ = (
        Index("uq_orders_restaurant_idempotency", "restaurant_id", "idempotency_key", unique=True),
        Index("ix_orders_rest_status_created", "restaurant_id", "status", "created_at"),
        Index("ix_orders_rest_created", "restaurant_id", "created_at"),
    )

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    order_number: Mapped[str] = mapped_column(String(32), unique=True, nullable=False, index=True)
    idempotency_key: Mapped[str] = mapped_column(String(64), nullable=False)
    customer_id: Mapped[UUID] = mapped_column(
        ForeignKey("customers.id"), nullable=False, index=True
    )
    table_id: Mapped[UUID | None] = mapped_column(ForeignKey("restaurant_tables.id"), nullable=True)
    delivery_zone_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("delivery_zones.id"), nullable=True
    )

    order_type: Mapped[str] = mapped_column(String(20), nullable=False)
    status: Mapped[str] = mapped_column(String(24), default=OrderStatus.PENDING, nullable=False)

    customer_name: Mapped[str] = mapped_column(String(120), nullable=False)
    # Empty string for table orders placed without a phone number.
    customer_phone: Mapped[str] = mapped_column(String(20), nullable=False)
    # Random secret given to the guest's browser so it can track the order
    # without a phone number. Null on orders placed before it existed.
    tracking_token: Mapped[str | None] = mapped_column(String(64), nullable=True, index=True)
    # Anonymous id the guest's browser keeps, so the owner can see repeat
    # visits even for table orders placed without a phone number.
    guest_device_id: Mapped[str | None] = mapped_column(String(64), nullable=True, index=True)
    delivery_address_snapshot: Mapped[dict[str, Any] | None] = mapped_column(
        JSONType, nullable=True
    )
    delivery_point: Mapped[Any | None] = mapped_column(
        Geography(geometry_type="POINT", srid=4326, spatial_index=True), nullable=True
    )

    subtotal_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    tax_paise: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    delivery_fee_paise: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    discount_paise: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    total_paise: Mapped[int] = mapped_column(Integer, nullable=False)

    payment_method: Mapped[str] = mapped_column(String(20), nullable=False)
    payment_status: Mapped[str] = mapped_column(
        String(24), default=OrderPaymentStatus.PENDING, nullable=False
    )

    special_instructions: Mapped[str | None] = mapped_column(Text, nullable=True)
    estimated_prep_minutes: Mapped[int | None] = mapped_column(Integer, nullable=True)
    rejection_reason: Mapped[str | None] = mapped_column(Text, nullable=True)

    accepted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    ready_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    items: Mapped[list["OrderItem"]] = relationship(
        back_populates="order", cascade="all, delete-orphan"
    )
    status_history: Mapped[list["OrderStatusHistory"]] = relationship(
        back_populates="order", cascade="all, delete-orphan"
    )


class OrderItem(UUIDMixin, Base):
    """Immutable snapshot of a line item at order placement time."""

    __tablename__ = "order_items"
    __table_args__ = (CheckConstraint("quantity > 0", name="ck_order_items_qty_pos"),)

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    order_id: Mapped[UUID] = mapped_column(
        ForeignKey("orders.id", ondelete="CASCADE"), nullable=False, index=True
    )
    menu_item_id: Mapped[UUID] = mapped_column(ForeignKey("menu_items.id"), nullable=False)
    item_name_snapshot: Mapped[str] = mapped_column(String(140), nullable=False)
    variant_id: Mapped[UUID | None] = mapped_column(ForeignKey("item_variants.id"), nullable=True)
    variant_name_snapshot: Mapped[str | None] = mapped_column(String(80), nullable=True)
    unit_price_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    addons_snapshot: Mapped[list[dict[str, Any]]] = mapped_column(
        JSONType, default=list, nullable=False
    )
    quantity: Mapped[int] = mapped_column(Integer, nullable=False)
    line_total_paise: Mapped[int] = mapped_column(Integer, nullable=False)
    special_instructions: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )

    order: Mapped[Order] = relationship(back_populates="items")


class OrderStatusHistory(UUIDMixin, Base):
    """Immutable audit trail of every order lifecycle state transition."""

    __tablename__ = "order_status_history"

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    order_id: Mapped[UUID] = mapped_column(
        ForeignKey("orders.id", ondelete="CASCADE"), nullable=False, index=True
    )
    from_status: Mapped[str | None] = mapped_column(String(24), nullable=True)
    to_status: Mapped[str] = mapped_column(String(24), nullable=False)
    changed_by_user_id: Mapped[UUID | None] = mapped_column(ForeignKey("users.id"), nullable=True)
    note: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utc_now, nullable=False
    )

    order: Mapped[Order] = relationship(back_populates="status_history")
