"""Payment order creation, signature verification, sandbox simulation, and webhooks."""

import json
import secrets
from typing import Any

from fastapi import APIRouter, Depends, Header, Request, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.database import get_db
from app.core.exceptions import AppError
from app.core.rate_limit import limiter
from app.models.audit import AuditLog
from app.models.enums import (
    OrderPaymentStatus,
    OrderStatus,
    PaymentMethod,
    PaymentTransactionStatus,
)
from app.models.mixins import utc_now
from app.models.order import Order
from app.models.payment import Payment
from app.schemas.payment import (
    CreatePaymentOrderRequest,
    CreatePaymentOrderResponse,
    PaymentStatusResponse,
    SandboxSimulateRequest,
    SandboxSimulateResponse,
    VerifyPaymentRequest,
)
from app.services.payments import get_payment_provider
from app.services.payments.mock_provider import MockSandboxProvider
from app.services.ws_manager import ws_manager

router = APIRouter(prefix="/payments", tags=["Payments"])


def _get_online_order_and_payment(db: Session, order_id: Any) -> tuple[Order, Payment]:
    order = db.scalar(select(Order).where(Order.id == order_id))
    if order is None:
        raise AppError(
            code="ORDER_NOT_FOUND",
            message="Order was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    if order.payment_method != PaymentMethod.ONLINE.value:
        raise AppError(
            code="NOT_ONLINE_PAYMENT_ORDER",
            message="This order uses Cash on Delivery, not online payment.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    if order.status in {OrderStatus.REJECTED.value, OrderStatus.CANCELLED.value}:
        raise AppError(
            code="ORDER_CLOSED",
            message="Cannot initiate payment for a rejected or cancelled order.",
            status_code=status.HTTP_409_CONFLICT,
        )

    payment = db.scalar(select(Payment).where(Payment.order_id == order.id))
    if payment is None:
        payment = Payment(
            restaurant_id=order.restaurant_id,
            order_id=order.id,
            provider="SANDBOX",
            method=PaymentMethod.ONLINE.value,
            status=PaymentTransactionStatus.CREATED.value,
            amount_paise=order.total_paise,
            currency="INR",
        )
        db.add(payment)
        db.flush()
    return order, payment


def _emit_payment_ws(order: Order) -> None:
    ws_manager.emit_sync(
        restaurant_id=order.restaurant_id,
        order_number=order.order_number,
        event="payment.updated",
        payload={
            "order_id": str(order.id),
            "order_number": order.order_number,
            "payment_status": order.payment_status,
            "status": order.status,
        },
    )


@router.post("/create-order", response_model=CreatePaymentOrderResponse)
@limiter.limit("30/minute")
def create_gateway_payment_order(
    request: Request,
    payload: CreatePaymentOrderRequest,
    db: Session = Depends(get_db),
) -> CreatePaymentOrderResponse:
    """Create a backend-verified payment order with the configured gateway."""
    _ = request
    order, payment = _get_online_order_and_payment(db, payload.order_id)

    if order.payment_status == OrderPaymentStatus.PAID.value:
        raise AppError(
            code="ORDER_ALREADY_PAID",
            message="Payment has already been captured for this order.",
            status_code=status.HTTP_409_CONFLICT,
        )

    provider = get_payment_provider()
    if payment.provider_order_id and payment.provider == provider.name:
        return CreatePaymentOrderResponse(
            order_id=order.id,
            order_number=order.order_number,
            provider=payment.provider,
            key_id=(
                get_settings().razorpay_key_id
                if provider.name == "RAZORPAY"
                else "rzp_test_local_sandbox"
            ),
            provider_order_id=payment.provider_order_id,
            amount_paise=order.total_paise,
            currency=payment.currency,
            mock_sandbox=provider.name == "MOCK",
        )

    gw_order = provider.create_order(
        amount_paise=order.total_paise,
        currency="INR",
        receipt=order.order_number,
    )
    payment.provider = gw_order.provider
    payment.provider_order_id = gw_order.provider_order_id
    payment.status = PaymentTransactionStatus.CREATED.value
    db.commit()

    return CreatePaymentOrderResponse(
        order_id=order.id,
        order_number=order.order_number,
        provider=gw_order.provider,
        key_id=gw_order.key_id,
        provider_order_id=gw_order.provider_order_id,
        amount_paise=gw_order.amount_paise,
        currency=gw_order.currency,
        mock_sandbox=gw_order.mock_sandbox,
    )


@router.post("/verify", response_model=PaymentStatusResponse)
@limiter.limit("30/minute")
def verify_online_payment(
    request: Request,
    payload: VerifyPaymentRequest,
    db: Session = Depends(get_db),
) -> PaymentStatusResponse:
    """Cryptographically verify gateway payment signature before marking order PAID."""
    _ = request
    order, payment = _get_online_order_and_payment(db, payload.order_id)

    if (
        order.payment_status == OrderPaymentStatus.PAID.value
        and payment.status == PaymentTransactionStatus.CAPTURED.value
    ):
        return PaymentStatusResponse(
            order_id=order.id,
            order_number=order.order_number,
            payment_method=order.payment_method,
            order_payment_status=order.payment_status,
            transaction_status=payment.status,
            provider=payment.provider,
            provider_order_id=payment.provider_order_id,
            provider_payment_id=payment.provider_payment_id,
        )

    if payment.provider_order_id != payload.provider_order_id:
        raise AppError(
            code="PAYMENT_ORDER_MISMATCH",
            message="Payment order reference does not match this order.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    provider = get_payment_provider()
    is_valid = provider.verify_payment_signature(
        provider_order_id=payload.provider_order_id,
        provider_payment_id=payload.provider_payment_id,
        provider_signature=payload.provider_signature,
    )
    if not is_valid:
        payment.status = PaymentTransactionStatus.FAILED.value
        payment.failure_reason = "Invalid gateway HMAC signature."
        order.payment_status = OrderPaymentStatus.FAILED.value
        db.add(
            AuditLog(
                restaurant_id=order.restaurant_id,
                actor_type="SYSTEM",
                action="PAYMENT_SIGNATURE_FAILED",
                entity_type="payment",
                entity_id=str(payment.id),
                metadata_json={"order_number": order.order_number},
            )
        )
        db.commit()
        raise AppError(
            code="INVALID_PAYMENT_SIGNATURE",
            message="Payment signature verification failed.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    payment.provider_payment_id = payload.provider_payment_id
    payment.provider_signature = payload.provider_signature
    payment.status = PaymentTransactionStatus.CAPTURED.value
    payment.collected_at = utc_now()
    order.payment_status = OrderPaymentStatus.PAID.value

    db.add(
        AuditLog(
            restaurant_id=order.restaurant_id,
            actor_type="CUSTOMER",
            action="PAYMENT_VERIFIED_CAPTURED",
            entity_type="payment",
            entity_id=str(payment.id),
            metadata_json={
                "order_number": order.order_number,
                "provider_payment_id": payload.provider_payment_id,
                "amount_paise": payment.amount_paise,
            },
        )
    )
    db.commit()
    _emit_payment_ws(order)

    return PaymentStatusResponse(
        order_id=order.id,
        order_number=order.order_number,
        payment_method=order.payment_method,
        order_payment_status=order.payment_status,
        transaction_status=payment.status,
        provider=payment.provider,
        provider_order_id=payment.provider_order_id,
        provider_payment_id=payment.provider_payment_id,
    )


@router.post("/sandbox-simulate", response_model=SandboxSimulateResponse)
def simulate_sandbox_payment(
    payload: SandboxSimulateRequest,
    db: Session = Depends(get_db),
) -> SandboxSimulateResponse:
    """Local sandbox helper (disabled in production) to test payment success or failure."""
    settings = get_settings()
    if settings.app_env == "production" or settings.payment_provider != "mock":
        raise AppError(
            code="SANDBOX_DISABLED",
            message="Sandbox simulation is disabled in this environment.",
            status_code=status.HTTP_403_FORBIDDEN,
        )

    order, payment = _get_online_order_and_payment(db, payload.order_id)
    if not payment.provider_order_id:
        gw_order = MockSandboxProvider().create_order(
            amount_paise=order.total_paise,
            currency="INR",
            receipt=order.order_number,
        )
        payment.provider = gw_order.provider
        payment.provider_order_id = gw_order.provider_order_id

    if payload.outcome == "failure":
        payment.status = PaymentTransactionStatus.FAILED.value
        payment.failure_reason = payload.failure_reason or "Customer cancelled sandbox checkout."
        order.payment_status = OrderPaymentStatus.FAILED.value
        db.commit()
        _emit_payment_ws(order)
        return SandboxSimulateResponse(
            order_id=order.id,
            provider_order_id=payment.provider_order_id,
            outcome="failure",
            details={"reason": payment.failure_reason},
        )

    payment_id = f"pay_mock_{secrets.token_hex(8)}"
    signature = MockSandboxProvider.sign_payment(payment.provider_order_id, payment_id)
    db.commit()
    return SandboxSimulateResponse(
        order_id=order.id,
        provider_order_id=payment.provider_order_id,
        provider_payment_id=payment_id,
        provider_signature=signature,
        outcome="success",
        details={"note": "Submit returned fields to /payments/verify to complete capture."},
    )


@router.post("/webhooks/{provider_name}")
async def handle_payment_webhook(
    provider_name: str,
    request: Request,
    x_razorpay_signature: str | None = Header(default=None, alias="X-Razorpay-Signature"),
    x_razorpay_event_id: str | None = Header(default=None, alias="x-razorpay-event-id"),
    db: Session = Depends(get_db),
) -> dict[str, str]:
    """Verify gateway webhook signature on raw request body and process events idempotently."""
    provider = get_payment_provider()
    if provider_name.upper() != provider.name:
        raise AppError(
            code="PROVIDER_MISMATCH",
            message="Webhook provider does not match active gateway configuration.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    raw_body = await request.body()
    if not x_razorpay_signature or not provider.verify_webhook_signature(
        raw_body=raw_body,
        header_signature=x_razorpay_signature,
    ):
        raise AppError(
            code="INVALID_WEBHOOK_SIGNATURE",
            message="Webhook signature verification failed.",
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    try:
        body = json.loads(raw_body.decode("utf-8"))
    except Exception as exc:
        raise AppError(
            code="INVALID_WEBHOOK_PAYLOAD",
            message="Webhook body must be valid JSON.",
            status_code=status.HTTP_400_BAD_REQUEST,
        ) from exc

    event_type = str(body.get("event", ""))
    entity = body.get("payload", {}).get("payment", {}).get("entity", {})
    refund_entity = body.get("payload", {}).get("refund", {}).get("entity", {})
    provider_order_id = entity.get("order_id")
    provider_payment_id = entity.get("id") or refund_entity.get("payment_id")

    payment: Payment | None = None
    if provider_order_id:
        payment = db.scalar(
            select(Payment).where(Payment.provider_order_id == str(provider_order_id))
        )
    elif provider_payment_id:
        payment = db.scalar(
            select(Payment).where(Payment.provider_payment_id == str(provider_payment_id))
        )

    if payment is None:
        return {"status": "ignored", "reason": "matching_payment_not_found"}

    processed_events = list((payment.raw_payload or {}).get("processed_event_ids", []))
    if x_razorpay_event_id and x_razorpay_event_id in processed_events:
        return {"status": "duplicate_ignored"}

    order = db.scalar(select(Order).where(Order.id == payment.order_id))
    if order is None:
        return {"status": "ignored"}

    if event_type == "payment.captured":
        payment.provider_payment_id = str(provider_payment_id or payment.provider_payment_id or "")
        payment.status = PaymentTransactionStatus.CAPTURED.value
        payment.collected_at = utc_now()
        order.payment_status = OrderPaymentStatus.PAID.value
    elif event_type == "payment.failed":
        if order.payment_status != OrderPaymentStatus.PAID.value:
            payment.status = PaymentTransactionStatus.FAILED.value
            payment.failure_reason = str(entity.get("error_description") or "Payment failed")
            order.payment_status = OrderPaymentStatus.FAILED.value
    elif event_type == "refund.processed":
        payment.refund_id = str(refund_entity.get("id") or payment.refund_id or "")
        payment.refund_amount_paise = int(refund_entity.get("amount") or payment.amount_paise)
        payment.status = PaymentTransactionStatus.REFUNDED.value
        order.payment_status = OrderPaymentStatus.REFUNDED.value

    if x_razorpay_event_id:
        processed_events.append(x_razorpay_event_id)
    payment.raw_payload = {
        **(payment.raw_payload or {}),
        "last_event": event_type,
        "processed_event_ids": processed_events[-25:],
    }

    db.add(
        AuditLog(
            restaurant_id=order.restaurant_id,
            actor_type="WEBHOOK",
            action=f"WEBHOOK_{event_type.upper().replace('.', '_')}",
            entity_type="payment",
            entity_id=str(payment.id),
            metadata_json={"event_id": x_razorpay_event_id, "order_number": order.order_number},
        )
    )
    db.commit()
    _emit_payment_ws(order)
    return {"status": "processed"}
