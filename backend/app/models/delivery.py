"""PostGIS delivery polygon zones and delivery dispatch assignments."""

from datetime import datetime
from typing import Any
from uuid import UUID

from geoalchemy2 import Geometry
from sqlalchemy import Boolean, CheckConstraint, DateTime, Float, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.core.database import Base
from app.models.enums import DeliveryStatus
from app.models.mixins import JSONType, SoftDeleteMixin, TimestampMixin, UUIDMixin


class DeliveryZone(UUIDMixin, TimestampMixin, SoftDeleteMixin, Base):
    """Owner-drawn polygon or road-corridor delivery boundary and fee calculation."""

    __tablename__ = "delivery_zones"
    __table_args__ = (
        CheckConstraint("delivery_fee_paise >= 0", name="ck_delivery_zones_fee_nonneg"),
        CheckConstraint("min_order_paise >= 0", name="ck_delivery_zones_min_order_nonneg"),
    )

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    name: Mapped[str] = mapped_column(String(100), nullable=False)
    zone_type: Mapped[str] = mapped_column(String(24), default="POLYGON", nullable=False)
    boundary: Mapped[Any] = mapped_column(
        Geometry(geometry_type="POLYGON", srid=4326, spatial_index=True), nullable=False
    )
    target_latitude: Mapped[float | None] = mapped_column(Float, nullable=True)
    target_longitude: Mapped[float | None] = mapped_column(Float, nullable=True)
    corridor_radius_meters: Mapped[int | None] = mapped_column(Integer, nullable=True)
    road_distance_meters: Mapped[int | None] = mapped_column(Integer, nullable=True)
    route_coordinates: Mapped[list[list[float]] | None] = mapped_column(JSONType, nullable=True)
    road_available: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    delivery_fee_paise: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    min_order_paise: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    estimated_delivery_minutes: Mapped[int | None] = mapped_column(Integer, nullable=True)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)


class DeliveryAssignment(UUIDMixin, TimestampMixin, Base):
    """Tracks rider/dispatch details for delivery orders."""

    __tablename__ = "delivery_assignments"

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    order_id: Mapped[UUID] = mapped_column(ForeignKey("orders.id"), unique=True, nullable=False)
    assigned_user_id: Mapped[UUID | None] = mapped_column(ForeignKey("users.id"), nullable=True)
    driver_name: Mapped[str | None] = mapped_column(String(120), nullable=True)
    driver_phone: Mapped[str | None] = mapped_column(String(20), nullable=True)
    status: Mapped[str] = mapped_column(String(24), default=DeliveryStatus.PENDING, nullable=False)
    dispatched_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    delivered_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    notes: Mapped[str | None] = mapped_column(Text, nullable=True)
