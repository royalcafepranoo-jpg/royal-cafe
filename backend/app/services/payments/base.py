"""Payment provider protocol and shared dataclasses."""

from dataclasses import dataclass
from typing import Protocol


@dataclass(slots=True)
class GatewayOrderResult:
    provider: str
    key_id: str
    provider_order_id: str
    amount_paise: int
    currency: str
    mock_sandbox: bool


@dataclass(slots=True)
class GatewayRefundResult:
    refund_id: str
    status: str
    amount_paise: int


class PaymentProvider(Protocol):
    """Abstraction over Razorpay and local sandbox payment processing."""

    name: str

    def create_order(
        self,
        *,
        amount_paise: int,
        currency: str,
        receipt: str,
    ) -> GatewayOrderResult: ...

    def verify_payment_signature(
        self,
        *,
        provider_order_id: str,
        provider_payment_id: str,
        provider_signature: str,
    ) -> bool: ...

    def verify_webhook_signature(
        self,
        *,
        raw_body: bytes,
        header_signature: str,
    ) -> bool: ...

    def issue_refund(
        self,
        *,
        provider_payment_id: str,
        amount_paise: int,
        idempotency_key: str,
        reason: str | None = None,
    ) -> GatewayRefundResult: ...
