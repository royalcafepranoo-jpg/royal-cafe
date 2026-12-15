"""Razorpay REST API payment gateway adapter."""

import hashlib
import hmac

import httpx
from fastapi import status

from app.core.exceptions import AppError
from app.services.payments.base import GatewayOrderResult, GatewayRefundResult


class RazorpayProvider:
    """Razorpay sandbox/production gateway adapter using HMAC-SHA256 verification."""

    name = "RAZORPAY"
    base_url = "https://api.razorpay.com/v1"

    def __init__(
        self,
        *,
        key_id: str,
        key_secret: str,
        webhook_secret: str,
    ) -> None:
        if not key_id or not key_secret:
            raise AppError(
                code="PAYMENT_GATEWAY_MISCONFIGURED",
                message="Razorpay API credentials are not configured.",
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            )
        self.key_id = key_id
        self.key_secret = key_secret
        self.webhook_secret = webhook_secret

    def create_order(
        self,
        *,
        amount_paise: int,
        currency: str,
        receipt: str,
    ) -> GatewayOrderResult:
        with httpx.Client(timeout=10.0) as client:
            resp = client.post(
                f"{self.base_url}/orders",
                auth=(self.key_id, self.key_secret),
                json={
                    "amount": amount_paise,
                    "currency": currency,
                    "receipt": receipt[:40],
                },
            )
        if resp.status_code not in {200, 201}:
            raise AppError(
                code="GATEWAY_ORDER_FAILED",
                message="Could not initialize payment order with Razorpay.",
                status_code=status.HTTP_502_BAD_GATEWAY,
                details={"gateway_status": resp.status_code},
            )
        data = resp.json()
        return GatewayOrderResult(
            provider=self.name,
            key_id=self.key_id,
            provider_order_id=data["id"],
            amount_paise=int(data["amount"]),
            currency=str(data["currency"]),
            mock_sandbox=False,
        )

    def verify_payment_signature(
        self,
        *,
        provider_order_id: str,
        provider_payment_id: str,
        provider_signature: str,
    ) -> bool:
        message = f"{provider_order_id}|{provider_payment_id}".encode()
        expected = hmac.new(
            self.key_secret.encode("utf-8"),
            message,
            hashlib.sha256,
        ).hexdigest()
        return hmac.compare_digest(expected, provider_signature)

    def verify_webhook_signature(
        self,
        *,
        raw_body: bytes,
        header_signature: str,
    ) -> bool:
        if not self.webhook_secret:
            return False
        expected = hmac.new(
            self.webhook_secret.encode("utf-8"),
            raw_body,
            hashlib.sha256,
        ).hexdigest()
        return hmac.compare_digest(expected, header_signature)

    def issue_refund(
        self,
        *,
        provider_payment_id: str,
        amount_paise: int,
        idempotency_key: str,
        reason: str | None = None,
    ) -> GatewayRefundResult:
        with httpx.Client(timeout=10.0) as client:
            resp = client.post(
                f"{self.base_url}/payments/{provider_payment_id}/refund",
                auth=(self.key_id, self.key_secret),
                headers={"X-Idempotency-Key": idempotency_key},
                json={
                    "amount": amount_paise,
                    "speed": "optimum",
                    "notes": {"reason": reason or "Order rejected or cancelled"},
                },
            )
        if resp.status_code not in {200, 201}:
            raise AppError(
                code="GATEWAY_REFUND_FAILED",
                message="Could not initiate refund with Razorpay.",
                status_code=status.HTTP_502_BAD_GATEWAY,
                details={"gateway_status": resp.status_code},
            )
        data = resp.json()
        return GatewayRefundResult(
            refund_id=str(data["id"]),
            status=str(data.get("status", "processed")),
            amount_paise=int(data.get("amount", amount_paise)),
        )
