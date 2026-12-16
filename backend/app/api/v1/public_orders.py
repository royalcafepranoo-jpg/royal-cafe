"""Public guest endpoints for cart quoting, order creation, and order tracking."""

import secrets
from datetime import UTC, datetime
from uuid import UUID

from fastapi import APIRouter, Depends, Header, Query, Request, status
from geoalchemy2.elements import WKTElement
from sqlalchemy import func, select
from sqlalchemy.orm import Session, selectinload

from app.api.deps import get_active_restaurant
from app.core.database import get_db
from app.core.exceptions import AppError
from app.core.rate_limit import limiter
from app.models.audit import AuditLog, Notification
from app.models.customer import Customer
from app.models.delivery import DeliveryAssignment, DeliveryZone
from app.models.enums import (
    DeliveryStatus,
    NotificationChannel,
    NotificationStatus,
    OrderPaymentStatus,
    OrderStatus,
    OrderType,
    PaymentMethod,
    PaymentTransactionStatus,
)
from app.models.order import Order, OrderItem, OrderStatusHistory
from app.models.payment import Payment
from app.models.restaurant import Restaurant
from app.models.table import QRCode, RestaurantTable
from app.schemas.order import (
    CartQuoteRequest,
    CartQuoteResponse,
    CreateOrderRequest,
    OrderItemResponse,
    OrderStatusHistoryResponse,
    PublicOrderResponse,
)
from app.services import road_routing
from app.services.geospatial import find_matching_delivery_zone_with_reason
from app.services.notification_service import dispatch_notification
from app.services.pricing import compute_order_pricing, to_quote_response
from app.services.ws_manager import ws_manager

router = APIRouter(prefix="/public", tags=["Public Orders"])


def _generate_order_number(db: Session, restaurant_id: UUID) -> str:
    today_prefix = datetime.now(UTC).strftime("ORD-%Y%m%d")
    count_today = db.scalar(
        select(func.count(Order.id)).where(
            Order.restaurant_id == restaurant_id,
            Order.order_number.like(f"{today_prefix}-%"),
        )
    )
    seq = int(count_today or 0) + 1
    suffix = secrets.token_hex(2).upper()
    return f"{today_prefix}-{seq:04d}-{suffix}"


def _serialize_order(order: Order, table_number: str | None = None) -> PublicOrderResponse:
    return PublicOrderResponse(
        id=order.id,
        order_number=order.order_number,
        order_type=order.order_type,
        status=order.status,
        customer_name=order.customer_name,
        customer_phone=order.customer_phone,
        tracking_token=order.tracking_token,
        table_number=table_number,
        delivery_address_snapshot=order.delivery_address_snapshot,
        subtotal_paise=order.subtotal_paise,
        tax_paise=order.tax_paise,
        delivery_fee_paise=order.delivery_fee_paise,
        discount_paise=order.discount_paise,
        total_paise=order.total_paise,
        payment_method=order.payment_method,
        payment_status=order.payment_status,
        special_instructions=order.special_instructions,
        estimated_prep_minutes=order.estimated_prep_minutes,
        rejection_reason=order.rejection_reason,
        created_at=order.created_at,
        accepted_at=order.accepted_at,
        ready_at=order.ready_at,
        completed_at=order.completed_at,
        items=[OrderItemResponse.model_validate(i) for i in order.items],
        status_history=[
            OrderStatusHistoryResponse.model_validate(h)
            for h in sorted(order.status_history, key=lambda row: row.created_at)
        ],
    )


def _normalize_phone_query(raw_phone: str) -> str:
    digits = "".join(ch for ch in raw_phone if ch.isdigit())
    if len(digits) == 12 and digits.startswith("91"):
        digits = digits[2:]
    elif len(digits) == 11 and digits.startswith("0"):
        digits = digits[1:]
    if len(digits) != 10:
        raise AppError(
            code="INVALID_PHONE",
            message="Enter a valid 10-digit mobile number.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    return f"+91{digits}"


@router.post("/cart/quote", response_model=CartQuoteResponse)
def quote_cart(
    payload: CartQuoteRequest,
    restaurant: Restaurant = Depends(get_active_restaurant),
    db: Session = Depends(get_db),
) -> CartQuoteResponse:
    """Compute authoritative server-side subtotal, tax, delivery fee, and total."""
    delivery_fee_paise = 0
    zone_id: UUID | None = None
    zone_name: str | None = None

    if (
        payload.order_type == OrderType.DELIVERY
        and payload.latitude is not None
        and payload.longitude is not None
    ):
        if not restaurant.delivery_enabled:
            raise AppError(
                code="CHANNEL_DISABLED",
                message="Home delivery is currently disabled.",
                status_code=status.HTTP_409_CONFLICT,
            )
        zone, failure_reason = find_matching_delivery_zone_with_reason(
            db,
            restaurant.id,
            payload.latitude,
            payload.longitude,
            restaurant_location=restaurant.location,
            verify_road=False,
        )
        if zone is None:
            raise AppError(
                code="DELIVERY_OUT_OF_ZONE",
                message=failure_reason or "Selected location is outside our active delivery area.",
                status_code=status.HTTP_400_BAD_REQUEST,
            )
        delivery_fee_paise = zone.delivery_fee_paise
        zone_id = zone.id
        zone_name = zone.name

    computation = compute_order_pricing(
        db,
        restaurant,
        payload.items,
        delivery_fee_paise=delivery_fee_paise,
        delivery_zone_id=zone_id,
        delivery_zone_name=zone_name,
    )
    return to_quote_response(computation)


@router.post("/orders", response_model=PublicOrderResponse, status_code=status.HTTP_201_CREATED)
@limiter.limit("30/minute")
def create_public_order(
    request: Request,
    payload: CreateOrderRequest,
    idempotency_key: str = Header(..., alias="Idempotency-Key", min_length=8, max_length=64),
    restaurant: Restaurant = Depends(get_active_restaurant),
    db: Session = Depends(get_db),
) -> PublicOrderResponse:
    """Create a guest order with server-side price recalculation and idempotency protection."""
    existing = db.scalar(
        select(Order)
        .options(selectinload(Order.items), selectinload(Order.status_history))
        .where(
            Order.restaurant_id == restaurant.id,
            Order.idempotency_key == idempotency_key.strip(),
        )
    )
    if existing is not None:
        table_num = None
        if existing.table_id:
            table_num = db.scalar(
                select(RestaurantTable.table_number).where(RestaurantTable.id == existing.table_id)
            )
        return _serialize_order(existing, table_number=table_num)

    if not restaurant.is_accepting_orders:
        raise AppError(
            code="RESTAURANT_PAUSED",
            message="The restaurant is not accepting orders right now.",
            status_code=status.HTTP_409_CONFLICT,
        )

    if payload.order_type == OrderType.DINE_IN and not restaurant.dine_in_enabled:
        raise AppError(
            code="CHANNEL_DISABLED",
            message="Dine-in ordering is currently disabled.",
            status_code=status.HTTP_409_CONFLICT,
        )
    if payload.order_type == OrderType.DELIVERY and not restaurant.delivery_enabled:
        raise AppError(
            code="CHANNEL_DISABLED",
            message="Home delivery is currently disabled.",
            status_code=status.HTTP_409_CONFLICT,
        )
    if payload.order_type == OrderType.TAKEAWAY and not restaurant.takeaway_enabled:
        raise AppError(
            code="CHANNEL_DISABLED",
            message="Takeaway ordering is currently disabled.",
            status_code=status.HTTP_409_CONFLICT,
        )

    if payload.payment_method == PaymentMethod.COD and not restaurant.cod_enabled:
        raise AppError(
            code="PAYMENT_METHOD_DISABLED",
            message="Cash on delivery is currently disabled.",
            status_code=status.HTTP_409_CONFLICT,
        )
    if payload.payment_method == PaymentMethod.ONLINE and not restaurant.online_payment_enabled:
        raise AppError(
            code="PAYMENT_METHOD_DISABLED",
            message="Online payment is currently disabled.",
            status_code=status.HTTP_409_CONFLICT,
        )

    table: RestaurantTable | None = None
    if payload.order_type == OrderType.DINE_IN:
        if not payload.qr_token:
            raise AppError(
                code="QR_TOKEN_REQUIRED",
                message="Please scan your table QR code to place a dine-in order.",
                status_code=status.HTTP_400_BAD_REQUEST,
            )
        qr_row = db.scalar(
            select(QRCode).where(
                QRCode.restaurant_id == restaurant.id,
                QRCode.token == payload.qr_token.strip(),
                QRCode.is_active.is_(True),
            )
        )
        if qr_row is None:
            raise AppError(
                code="INVALID_QR_TOKEN",
                message="This table QR code is invalid or disabled.",
                status_code=status.HTTP_400_BAD_REQUEST,
            )
        table = db.scalar(
            select(RestaurantTable).where(
                RestaurantTable.id == qr_row.table_id,
                RestaurantTable.deleted_at.is_(None),
                RestaurantTable.is_active.is_(True),
            )
        )
        if table is None:
            raise AppError(
                code="TABLE_DISABLED",
                message="This table is currently unavailable for QR ordering.",
                status_code=status.HTTP_400_BAD_REQUEST,
            )

    delivery_snapshot: dict[str, object] | None = None
    delivery_point = None
    matched_zone: DeliveryZone | None = None
    if payload.order_type == OrderType.DELIVERY:
        if payload.delivery_address is None:
            raise AppError(
                code="DELIVERY_ADDRESS_REQUIRED",
                message="A delivery address is required for home delivery orders.",
                status_code=status.HTTP_400_BAD_REQUEST,
            )
        if payload.delivery_address.latitude is None or payload.delivery_address.longitude is None:
            raise AppError(
                code="DELIVERY_LOCATION_REQUIRED",
                message="Please select your delivery location on the map.",
                status_code=status.HTTP_400_BAD_REQUEST,
            )
        matched_zone, failure_reason = find_matching_delivery_zone_with_reason(
            db,
            restaurant.id,
            payload.delivery_address.latitude,
            payload.delivery_address.longitude,
            restaurant_location=restaurant.location,
            verify_road=True,
        )
        if matched_zone is None:
            raise AppError(
                code="DELIVERY_OUT_OF_ZONE",
                message=failure_reason or "Selected location is outside our active delivery area.",
                status_code=status.HTTP_400_BAD_REQUEST,
            )
        corridor_place = (
            matched_zone.name if matched_zone.zone_type == "ROAD_CORRIDOR" else None
        )
        explicit_place = (payload.delivery_address.delivery_place or "").strip() or None
        delivery_place = (
            explicit_place
            or road_routing.resolve_place_name_at_coords(
                payload.delivery_address.latitude,
                payload.delivery_address.longitude,
            )
            or matched_zone.name
        )
        delivery_snapshot = {
            **payload.delivery_address.model_dump(),
            "zone_id": str(matched_zone.id),
            "zone_name": matched_zone.name,
            "corridor_place": corridor_place,
            "delivery_place": delivery_place,
        }
        delivery_point = WKTElement(
            f"POINT({payload.delivery_address.longitude} {payload.delivery_address.latitude})",
            srid=4326,
        )

    computation = compute_order_pricing(
        db,
        restaurant,
        payload.items,
        delivery_fee_paise=matched_zone.delivery_fee_paise if matched_zone else 0,
        delivery_zone_id=matched_zone.id if matched_zone else None,
        delivery_zone_name=matched_zone.name if matched_zone else None,
    )
    if matched_zone is not None and computation.subtotal_paise < matched_zone.min_order_paise:
        min_rupees = matched_zone.min_order_paise / 100
        raise AppError(
            code="MIN_ORDER_NOT_MET",
            message=f"Minimum order for {matched_zone.name} is Rs. {min_rupees:.0f}.",
            status_code=status.HTTP_400_BAD_REQUEST,
            details={
                "min_order_paise": matched_zone.min_order_paise,
                "subtotal_paise": computation.subtotal_paise,
            },
        )

    customer_phone = payload.customer_phone or ""
    if payload.customer_name:
        customer_name = payload.customer_name.strip()
    elif table is not None:
        customer_name = f"Guest at {table.table_number}"
    else:
        customer_name = "Guest"

    # Table orders without a phone share one "walk-in" customer record.
    customer = db.scalar(
        select(Customer).where(
            Customer.restaurant_id == restaurant.id,
            Customer.phone == customer_phone,
            Customer.deleted_at.is_(None),
        )
    )
    if customer is None:
        customer = Customer(
            restaurant_id=restaurant.id,
            name=customer_name if customer_phone else "Walk-in guests",
            phone=customer_phone,
            email=payload.customer_email.strip().lower() if payload.customer_email else None,
        )
        db.add(customer)
        db.flush()
    elif customer_phone:
        customer.name = customer_name
        if payload.customer_email:
            customer.email = payload.customer_email.strip().lower()

    initial_payment_status = (
        OrderPaymentStatus.COD_PENDING.value
        if payload.payment_method == PaymentMethod.COD
        else OrderPaymentStatus.PENDING.value
    )
    order_number = _generate_order_number(db, restaurant.id)

    order = Order(
        restaurant_id=restaurant.id,
        order_number=order_number,
        idempotency_key=idempotency_key.strip(),
        customer_id=customer.id,
        table_id=table.id if table else None,
        delivery_zone_id=matched_zone.id if matched_zone else None,
        order_type=payload.order_type.value,
        status=OrderStatus.PENDING.value,
        customer_name=customer_name,
        customer_phone=customer_phone,
        tracking_token=secrets.token_urlsafe(24),
        guest_device_id=payload.guest_device_id,
        delivery_address_snapshot=delivery_snapshot,
        delivery_point=delivery_point,
        subtotal_paise=computation.subtotal_paise,
        tax_paise=computation.tax_paise,
        delivery_fee_paise=computation.delivery_fee_paise,
        discount_paise=computation.discount_paise,
        total_paise=computation.total_paise,
        payment_method=payload.payment_method.value,
        payment_status=initial_payment_status,
        special_instructions=payload.special_instructions,
    )
    db.add(order)
    db.flush()

    for line in computation.lines:
        db.add(
            OrderItem(
                restaurant_id=restaurant.id,
                order_id=order.id,
                menu_item_id=line.menu_item.id,
                item_name_snapshot=line.menu_item.name,
                variant_id=line.variant.id if line.variant else None,
                variant_name_snapshot=line.variant.name if line.variant else None,
                unit_price_paise=line.unit_price_paise,
                addons_snapshot=line.addons_snapshot,
                quantity=line.quantity,
                line_total_paise=line.line_total_paise,
                special_instructions=line.special_instructions,
            )
        )

    db.add(
        OrderStatusHistory(
            restaurant_id=restaurant.id,
            order_id=order.id,
            from_status=None,
            to_status=OrderStatus.PENDING.value,
            note="Order placed by customer; awaiting owner confirmation.",
        )
    )

    db.add(
        Payment(
            restaurant_id=restaurant.id,
            order_id=order.id,
            provider="COD" if payload.payment_method == PaymentMethod.COD else "SANDBOX",
            method=payload.payment_method.value,
            status=(
                PaymentTransactionStatus.COD_PENDING.value
                if payload.payment_method == PaymentMethod.COD
                else PaymentTransactionStatus.CREATED.value
            ),
            amount_paise=computation.total_paise,
            currency="INR",
        )
    )

    if payload.order_type == OrderType.DELIVERY:
        db.add(
            DeliveryAssignment(
                restaurant_id=restaurant.id,
                order_id=order.id,
                status=DeliveryStatus.PENDING.value,
            )
        )

    new_order_note = Notification(
        restaurant_id=restaurant.id,
        order_id=order.id,
        channel=NotificationChannel.FCM.value,
        event_type="NEW_ORDER",
        title=f"New {payload.order_type.value.replace('_', ' ')} Order #{order_number}",
        body=f"{order.customer_name} placed an order for Rs. {order.total_paise / 100:.2f}.",
        payload={
            "order_id": str(order.id),
            "order_number": order_number,
            "order_type": order.order_type,
            "total_paise": order.total_paise,
        },
        status=NotificationStatus.PENDING.value,
    )
    db.add(new_order_note)
    db.flush()
    dispatch_notification(db, new_order_note)

    db.add(
        AuditLog(
            restaurant_id=restaurant.id,
            actor_type="CUSTOMER",
            action="ORDER_CREATED",
            entity_type="order",
            entity_id=str(order.id),
            metadata_json={
                "order_number": order_number,
                "order_type": order.order_type,
                "total_paise": order.total_paise,
                "ip": request.client.host if request.client else None,
            },
        )
    )

    db.commit()
    created = db.scalar(
        select(Order)
        .options(selectinload(Order.items), selectinload(Order.status_history))
        .where(Order.id == order.id)
    )
    assert created is not None
    ws_manager.emit_sync(
        restaurant_id=restaurant.id,
        order_number=created.order_number,
        event="order.created",
        payload={
            "id": str(created.id),
            "order_number": created.order_number,
            "order_type": created.order_type,
            "status": created.status,
            "total_paise": created.total_paise,
        },
    )
    return _serialize_order(created, table_number=table.table_number if table else None)


@router.get("/orders/{order_number}", response_model=PublicOrderResponse)
def track_public_order(
    order_number: str,
    phone: str | None = Query(default=None, min_length=8, max_length=20),
    token: str | None = Query(default=None, min_length=16, max_length=64),
    restaurant: Restaurant = Depends(get_active_restaurant),
    db: Session = Depends(get_db),
) -> PublicOrderResponse:
    """Return live order tracking details, verified by the customer's phone or the
    tracking token their device received when placing the order."""
    if phone is None and token is None:
        raise AppError(
            code="VALIDATION_ERROR",
            message="Enter the mobile number used for this order.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    proof = (
        Order.tracking_token == token
        if token is not None
        else Order.customer_phone == _normalize_phone_query(phone or "")
    )
    order = db.scalar(
        select(Order)
        .options(selectinload(Order.items), selectinload(Order.status_history))
        .where(
            Order.restaurant_id == restaurant.id,
            Order.order_number == order_number.strip(),
            proof,
        )
    )
    if order is None:
        raise AppError(
            code="ORDER_NOT_FOUND",
            message="No matching order was found for that order number and phone number.",
            status_code=status.HTTP_404_NOT_FOUND,
        )

    table_num = None
    if order.table_id:
        table_num = db.scalar(
            select(RestaurantTable.table_number).where(RestaurantTable.id == order.table_id)
        )
    return _serialize_order(order, table_number=table_num)
