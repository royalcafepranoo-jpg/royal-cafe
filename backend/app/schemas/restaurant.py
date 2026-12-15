"""Restaurant public configuration and owner management schemas."""

from typing import Any
from uuid import UUID

from pydantic import BaseModel, Field


class TaxConfigSchema(BaseModel):
    tax_enabled: bool = False
    tax_rate_bps: int = Field(default=0, ge=0, le=5000)
    tax_label: str = Field(default="Tax", min_length=1, max_length=40)


class ThemeConfigSchema(BaseModel):
    primary_color: str | None = Field(default=None, max_length=20)
    accent_color: str | None = Field(default=None, max_length=20)
    surface_color: str | None = Field(default=None, max_length=20)


class MapPublicConfig(BaseModel):
    provider: str
    public_api_key: str = ""


class PublicRestaurantResponse(BaseModel):
    id: UUID
    slug: str
    name: str
    description: str | None = None
    logo_url: str | None = None
    banner_url: str | None = None
    phone: str | None = None
    email: str | None = None
    address_line: str | None = None
    latitude: float | None = None
    longitude: float | None = None
    opening_hours: dict[str, Any] = {}
    theme_config: dict[str, Any] = {}
    tax_config: dict[str, Any] = {}
    delivery_enabled: bool
    takeaway_enabled: bool
    dine_in_enabled: bool
    cod_enabled: bool
    online_payment_enabled: bool
    is_accepting_orders: bool
    map_config: MapPublicConfig


class OwnerRestaurantUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=160)
    description: str | None = Field(default=None, max_length=2000)
    logo_url: str | None = Field(default=None, max_length=500)
    banner_url: str | None = Field(default=None, max_length=500)
    phone: str | None = Field(default=None, max_length=20)
    email: str | None = Field(default=None, max_length=160)
    address_line: str | None = Field(default=None, max_length=500)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    opening_hours: dict[str, Any] | None = None
    theme_config: ThemeConfigSchema | dict[str, Any] | None = None
    tax_config: TaxConfigSchema | None = None
    delivery_enabled: bool | None = None
    takeaway_enabled: bool | None = None
    dine_in_enabled: bool | None = None
    cod_enabled: bool | None = None
    online_payment_enabled: bool | None = None
    is_accepting_orders: bool | None = None
