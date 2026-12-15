"""Payment order creation, signature verification, and webhook schemas."""

from typing import Any
from uuid import UUID

from pydantic import BaseModel, Field


class CreatePaymentOrderRequest(BaseModel):
    order_id: UUID


class CreatePaymentOrderResponse(BaseModel):
    order_id: UUID
    order_number: str
    provider: str
    key_id: str
    provider_order_id: str
    amount_paise: int
    currency: str
    mock_sandbox: bool


class VerifyPaymentRequest(BaseModel):
    order_id: UUID
    provider_order_id: str = Field(min_length=4, max_length=120)
    provider_payment_id: str = Field(min_length=4, max_length=120)
    provider_signature: str = Field(min_length=16, max_length=256)


class PaymentStatusResponse(BaseModel):
    order_id: UUID
    order_number: str
    payment_method: str
    order_payment_status: str
    transaction_status: str
    provider: str
    provider_order_id: str | None = None
    provider_payment_id: str | None = None


class SandboxSimulateRequest(BaseModel):
    order_id: UUID
    outcome: str = Field(pattern="^(success|failure)$")
    failure_reason: str | None = Field(default=None, max_length=300)


class SandboxSimulateResponse(BaseModel):
    order_id: UUID
    provider_order_id: str
    provider_payment_id: str | None = None
    provider_signature: str | None = None
    outcome: str
    details: dict[str, Any] = {}
