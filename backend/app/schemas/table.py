"""Table and QR code management schemas."""

from datetime import datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.schemas.restaurant import PublicRestaurantResponse


class TableCreate(BaseModel):
    table_number: str = Field(min_length=1, max_length=30)
    label: str | None = Field(default=None, max_length=80)
    capacity: int = Field(default=4, ge=1, le=50)
    is_active: bool = True


class TableUpdate(BaseModel):
    table_number: str | None = Field(default=None, min_length=1, max_length=30)
    label: str | None = Field(default=None, max_length=80)
    capacity: int | None = Field(default=None, ge=1, le=50)
    is_active: bool | None = None
    qr_active: bool | None = None


class QRCodeSummary(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    token: str
    is_active: bool
    last_scanned_at: datetime | None = None
    created_at: datetime


class OwnerTableResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    table_number: str
    label: str | None = None
    capacity: int
    is_active: bool
    active_qr: QRCodeSummary | None = None
    customer_qr_url: str | None = None


class PublicQRResolutionResponse(BaseModel):
    restaurant: PublicRestaurantResponse
    table_id: UUID
    table_number: str
    table_label: str | None = None
    qr_token: str
