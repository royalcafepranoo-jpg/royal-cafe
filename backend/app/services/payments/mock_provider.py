"""Local deterministic sandbox payment provider using real HMAC-SHA256 verification."""

import hashlib
import hmac
import secrets

from app.services.payments.base import GatewayOrderResult, GatewayRefundResult

_SANDBOX_KEY_ID = "rzp_test_local_sandbox"
_SANDBOX_KEY_SECRET = "local_sandbox_secret_do_not_use_in_prod"
_SANDBOX_WEBHOOK_SECRET = "local_sandbox_webhook_secret"


class MockSandboxProvider:
    """Simulates Razorpay order/signature/webhook/refund flows locally without external secrets."""

    name = "MOCK"

    def create_order(
        self,
        *,
        amount_paise: int,
        currency: str,
        receipt: str,
    ) -> GatewayOrderResult:
        order_id = f"order_mock_{secrets.token_hex(8)}"
        return GatewayOrderResult(
            provider=self.name,
            key_id=_SANDBOX_KEY_ID,
            provider_order_id=order_id,
            amount_paise=amount_paise,
            currency=currency,
            mock_sandbox=True,
        )

    @staticmethod
    def sign_payment(provider_order_id: str, provider_payment_id: str) -> str:
        message = f"{provider_order_id}|{provider_payment_id}".encode()
        return hmac.new(
            _SANDBOX_KEY_SECRET.encode("utf-8"),
            message,
            hashlib.sha256,
        ).hexdigest()

    @staticmethod
    def sign_webhook(raw_body: bytes) -> str:
        return hmac.new(
            _SANDBOX_WEBHOOK_SECRET.encode("utf-8"),
            raw_body,
            hashlib.sha256,
        ).hexdigest()

    def verify_payment_signature(
        self,
        *,
        provider_order_id: str,
        provider_payment_id: str,
        provider_signature: str,
    ) -> bool:
        expected = self.sign_payment(provider_order_id, provider_payment_id)
        return hmac.compare_digest(expected, provider_signature)

    def verify_webhook_signature(
        self,
        *,
        raw_body: bytes,
        header_signature: str,
    ) -> bool:
        expected = self.sign_webhook(raw_body)
        return hmac.compare_digest(expected, header_signature)

    def issue_refund(
        self,
        *,
        provider_payment_id: str,
        amount_paise: int,
        idempotency_key: str,
        reason: str | None = None,
    ) -> GatewayRefundResult:
        _ = (provider_payment_id, idempotency_key, reason)
        return GatewayRefundResult(
            refund_id=f"rfnd_mock_{secrets.token_hex(8)}",
            status="processed",
            amount_paise=amount_paise,
        )
