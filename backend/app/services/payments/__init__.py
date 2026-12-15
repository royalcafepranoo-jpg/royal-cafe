"""Payment provider factory."""

from app.core.config import get_settings
from app.services.payments.base import PaymentProvider
from app.services.payments.mock_provider import MockSandboxProvider
from app.services.payments.razorpay_provider import RazorpayProvider


def get_payment_provider() -> PaymentProvider:
    """Return configured payment gateway adapter (mock sandbox or Razorpay)."""
    settings = get_settings()
    if settings.payment_provider == "razorpay":
        return RazorpayProvider(
            key_id=settings.razorpay_key_id,
            key_secret=settings.razorpay_key_secret,
            webhook_secret=settings.razorpay_webhook_secret,
        )
    return MockSandboxProvider()
