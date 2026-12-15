"""Cart quote, guest order creation, and order tracking schemas."""

from datetime import datetime
from typing import Any
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.models.enums import OrderType, PaymentMethod


class CartLineInput(BaseModel):
    menu_item_id: UUID
    variant_id: UUID | None = None
    addon_ids: list[UUID] = []
    quantity: int = Field(ge=1, le=50)
    special_instructions: str | None = Field(default=None, max_length=500)


class DeliveryLocationInput(BaseModel):
    address_line1: str = Field(min_length=3, max_length=255)
    address_line2: str | None = Field(default=None, max_length=255)
    landmark: str | None = Field(default=None, max_length=160)
    city: str | None = Field(default=None, max_length=100)
    pincode: str | None = Field(default=None, max_length=12)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)


class CartQuoteRequest(BaseModel):
    order_type: OrderType
    items: list[CartLineInput] = Field(min_length=1, max_length=50)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)


class QuotedAddonSchema(BaseModel):
    id: UUID
    name: str
    price_paise: int


class QuotedLineSchema(BaseModel):
    menu_item_id: UUID
    item_name: str
    variant_id: UUID | None = None
    variant_name: str | None = None
    unit_price_paise: int
    addons: list[QuotedAddonSchema] = []
    quantity: int
    line_total_paise: int
    special_instructions: str | None = None


class CartQuoteResponse(BaseModel):
    items: list[QuotedLineSchema]
    subtotal_paise: int
    tax_label: str
    tax_rate_bps: int
    tax_paise: int
    delivery_fee_paise: int
    discount_paise: int
    total_paise: int
    delivery_zone_id: UUID | None = None
    delivery_zone_name: str | None = None


class CreateOrderRequest(BaseModel):
    order_type: OrderType
    payment_method: PaymentMethod
    customer_name: str = Field(min_length=2, max_length=120)
    customer_phone: str = Field(min_length=8, max_length=20)
    customer_email: str | None = Field(default=None, max_length=160)
    qr_token: str | None = Field(default=None, max_length=128)
    delivery_address: DeliveryLocationInput | None = None
    special_instructions: str | None = Field(default=None, max_length=1000)
    items: list[CartLineInput] = Field(min_length=1, max_length=50)

    @field_validator("customer_phone")
    @classmethod
    def normalize_phone(cls, value: str) -> str:
        digits = "".join(ch for ch in value if ch.isdigit())
        if len(digits) == 12 and digits.startswith("91"):
            digits = digits[2:]
        elif len(digits) == 11 and digits.startswith("0"):
            digits = digits[1:]
        if len(digits) != 10:
            raise ValueError("Enter a valid 10-digit Indian mobile number.")
        return f"+91{digits}"


class OrderItemResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    menu_item_id: UUID
    item_name_snapshot: str
    variant_id: UUID | None = None
    variant_name_snapshot: str | None = None
    unit_price_paise: int
    addons_snapshot: list[dict[str, Any]] = []
    quantity: int
    line_total_paise: int
    special_instructions: str | None = None


class OrderStatusHistoryResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    from_status: str | None = None
    to_status: str
    note: str | None = None
    created_at: datetime


class PublicOrderResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    order_number: str
    order_type: str
    status: str
    customer_name: str
    customer_phone: str
    table_number: str | None = None
    delivery_address_snapshot: dict[str, Any] | None = None
    subtotal_paise: int
    tax_paise: int
    delivery_fee_paise: int
    discount_paise: int
    total_paise: int
    payment_method: str
    payment_status: str
    special_instructions: str | None = None
    estimated_prep_minutes: int | None = None
    rejection_reason: str | None = None
    created_at: datetime
    accepted_at: datetime | None = None
    ready_at: datetime | None = None
    completed_at: datetime | None = None
    items: list[OrderItemResponse] = []
    status_history: list[OrderStatusHistoryResponse] = []
