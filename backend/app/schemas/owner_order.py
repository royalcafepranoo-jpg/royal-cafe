"""Schemas for owner order operations and status transitions."""

from pydantic import BaseModel, Field

from app.models.enums import OrderStatus


class AcceptOrderRequest(BaseModel):
    estimated_prep_minutes: int = Field(ge=5, le=180)
    note: str | None = Field(default=None, max_length=500)


class RejectOrderRequest(BaseModel):
    reason: str = Field(min_length=3, max_length=500)


class TransitionOrderStatusRequest(BaseModel):
    status: OrderStatus
    note: str | None = Field(default=None, max_length=500)
    driver_name: str | None = Field(default=None, max_length=120)
    driver_phone: str | None = Field(default=None, max_length=20)
