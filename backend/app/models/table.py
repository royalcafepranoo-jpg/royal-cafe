"""Dine-in restaurant tables and unguessable QR code mappings."""

from datetime import datetime
from uuid import UUID

from sqlalchemy import Boolean, DateTime, ForeignKey, Index, Integer, String, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base
from app.models.mixins import SoftDeleteMixin, TimestampMixin, UUIDMixin


class RestaurantTable(UUIDMixin, TimestampMixin, SoftDeleteMixin, Base):
    """Physical table inside a restaurant."""

    __tablename__ = "restaurant_tables"
    __table_args__ = (
        Index(
            "uq_tables_restaurant_number_active",
            "restaurant_id",
            "table_number",
            unique=True,
            postgresql_where=text("deleted_at IS NULL"),
        ),
    )

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    table_number: Mapped[str] = mapped_column(String(30), nullable=False)
    label: Mapped[str | None] = mapped_column(String(80), nullable=True)
    capacity: Mapped[int] = mapped_column(Integer, default=4, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    qr_codes: Mapped[list["QRCode"]] = relationship(back_populates="table")


class QRCode(UUIDMixin, TimestampMixin, Base):
    """Cryptographically random QR token mapped to a specific table."""

    __tablename__ = "qr_codes"

    restaurant_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurants.id"), nullable=False, index=True
    )
    table_id: Mapped[UUID] = mapped_column(
        ForeignKey("restaurant_tables.id"), nullable=False, index=True
    )
    token: Mapped[str] = mapped_column(String(64), unique=True, nullable=False, index=True)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    last_scanned_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    table: Mapped[RestaurantTable] = relationship(back_populates="qr_codes")
