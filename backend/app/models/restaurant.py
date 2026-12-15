"""Restaurant configuration and branding model."""

from typing import Any

from geoalchemy2 import Geography
from sqlalchemy import Boolean, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.core.database import Base
from app.models.mixins import JSONType, TimestampMixin, UUIDMixin


class Restaurant(UUIDMixin, TimestampMixin, Base):
    """Stores restaurant profile, configurable branding, hours, taxes, and channel toggles."""

    __tablename__ = "restaurants"

    slug: Mapped[str] = mapped_column(String(80), unique=True, nullable=False, index=True)
    name: Mapped[str] = mapped_column(String(160), nullable=False)
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    logo_url: Mapped[str | None] = mapped_column(String(500), nullable=True)
    banner_url: Mapped[str | None] = mapped_column(String(500), nullable=True)
    phone: Mapped[str | None] = mapped_column(String(20), nullable=True)
    email: Mapped[str | None] = mapped_column(String(160), nullable=True)
    address_line: Mapped[str | None] = mapped_column(Text, nullable=True)
    location: Mapped[Any | None] = mapped_column(
        Geography(geometry_type="POINT", srid=4326, spatial_index=True), nullable=True
    )

    opening_hours: Mapped[dict[str, Any]] = mapped_column(JSONType, default=dict, nullable=False)
    theme_config: Mapped[dict[str, Any]] = mapped_column(JSONType, default=dict, nullable=False)
    tax_config: Mapped[dict[str, Any]] = mapped_column(
        JSONType,
        default=lambda: {"tax_enabled": False, "tax_rate_bps": 0, "tax_label": "Tax"},
        nullable=False,
    )

    delivery_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    takeaway_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    dine_in_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    cod_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    online_payment_enabled: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    is_accepting_orders: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
