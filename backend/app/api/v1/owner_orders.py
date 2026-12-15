"""Owner endpoints for listing, accepting, rejecting, and progressing orders."""

from datetime import UTC, datetime
from uuid import UUID

from fastapi import APIRouter, Depends, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.api.deps import require_roles
from app.api.v1.public_orders import _serialize_order
from app.core.database import get_db
from app.core.exceptions import AppError
from app.models.audit import AuditLog
from app.models.delivery import DeliveryAssignment
from app.models.enums import (
    DeliveryStatus,
    OrderPaymentStatus,
    OrderStatus,
    OrderType,
    PaymentMethod,
    PaymentTransactionStatus,
    UserRole,
)
from app.models.mixins import utc_now
from app.models.order import Order, OrderStatusHistory
from app.models.payment import Payment
from app.models.table import RestaurantTable
from app.models.user import User
from app.schemas.order import PublicOrderResponse
from app.schemas.owner_order import (
    AcceptOrderRequest,
    RejectOrderRequest,
    TransitionOrderStatusRequest,
)
from app.services.guest_visits import visit_numbers
from app.services.order_lifecycle import validate_order_transition
from app.services.payments import get_payment_provider
from app.services.ws_manager import ws_manager

router = APIRouter(prefix="/owner/orders", tags=["Owner Orders"])


def _get_order_or_404(db: Session, restaurant_id: UUID, order_id: UUID) -> Order:
    order = db.scalar(
        select(Order)
        .options(selectinload(Order.items), selectinload(Order.status_history))
        .where(
            Order.id == order_id,
            Order.restaurant_id == restaurant_id,
        )
    )
    if order is None:
        raise AppError(
            code="ORDER_NOT_FOUND",
            message="Order was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    return order


def _table_number_map(db: Session, orders: list[Order]) -> dict[UUID, str]:
    table_ids = {o.table_id for o in orders if o.table_id is not None}
    if not table_ids:
        return {}
    rows = db.execute(
        select(RestaurantTable.id, RestaurantTable.table_number).where(
            RestaurantTable.id.in_(table_ids)
        )
    ).all()
    return {row[0]: row[1] for row in rows}


def _owner_serialize(db: Session, order: Order, table_num: str | None) -> PublicOrderResponse:
    """Order as the owner sees it, including which visit this is for the guest."""
    visit = visit_numbers(db, order.restaurant_id, [order]).get(order.id)
    return _serialize_order(order, table_number=table_num).model_copy(
        update={"visit_number": visit}
    )


def _emit_order_update(order: Order) -> None:
    ws_manager.emit_sync(
        restaurant_id=order.restaurant_id,
        order_number=order.order_number,
        event="order.updated",
        payload={
            "id": str(order.id),
            "order_number": order.order_number,
            "status": order.status,
            "payment_status": order.payment_status,
            "estimated_prep_minutes": order.estimated_prep_minutes,
            "rejection_reason": order.rejection_reason,
        },
    )


@router.get("", response_model=list[PublicOrderResponse])
def list_owner_orders(
    order_status: OrderStatus | None = Query(default=None, alias="status"),
    order_type: OrderType | None = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> list[PublicOrderResponse]:
    stmt = (
        select(Order)
        .options(selectinload(Order.items), selectinload(Order.status_history))
        .where(Order.restaurant_id == current_user.restaurant_id)
        .order_by(Order.created_at.desc())
        .limit(limit)
    )
    if order_status is not None:
        stmt = stmt.where(Order.status == order_status.value)
    if order_type is not None:
        stmt = stmt.where(Order.order_type == order_type.value)

    orders = db.scalars(stmt).all()
    tables = _table_number_map(db, list(orders))
    visits = visit_numbers(db, current_user.restaurant_id, list(orders))
    return [
        _serialize_order(o, table_number=tables.get(o.table_id) if o.table_id else None).model_copy(
            update={"visit_number": visits.get(o.id)}
        )
        for o in orders
    ]


@router.get("/{order_id}", response_model=PublicOrderResponse)
def get_owner_order_detail(
    order_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> PublicOrderResponse:
    order = _get_order_or_404(db, current_user.restaurant_id, order_id)
    table_num = None
    if order.table_id:
        table_num = db.scalar(
            select(RestaurantTable.table_number).where(RestaurantTable.id == order.table_id)
        )
    return _owner_serialize(db, order, table_num)


@router.post("/{order_id}/accept", response_model=PublicOrderResponse)
def accept_order(
    order_id: UUID,
    payload: AcceptOrderRequest,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> PublicOrderResponse:
    order = _get_order_or_404(db, current_user.restaurant_id, order_id)
    prev_status = order.status
    target = validate_order_transition(order.status, OrderStatus.ACCEPTED, order.order_type)

    order.status = target.value
    order.estimated_prep_minutes = payload.estimated_prep_minutes
    order.accepted_at = datetime.now(UTC)

    db.add(
        OrderStatusHistory(
            restaurant_id=order.restaurant_id,
            order_id=order.id,
            from_status=prev_status,
            to_status=target.value,
            changed_by_user_id=current_user.id,
            note=payload.note or f"Accepted ({payload.estimated_prep_minutes} mins prep)",
        )
    )
    db.add(
        AuditLog(
            restaurant_id=order.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="ORDER_ACCEPTED",
            entity_type="order",
            entity_id=str(order.id),
            metadata_json={"estimated_prep_minutes": payload.estimated_prep_minutes},
        )
    )
    db.commit()
    refreshed = _get_order_or_404(db, current_user.restaurant_id, order.id)
    _emit_order_update(refreshed)
    table_num = (
        db.scalar(
            select(RestaurantTable.table_number).where(RestaurantTable.id == refreshed.table_id)
        )
        if refreshed.table_id
        else None
    )
    return _owner_serialize(db, refreshed, table_num)


@router.post("/{order_id}/reject", response_model=PublicOrderResponse)
def reject_order(
    order_id: UUID,
    payload: RejectOrderRequest,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> PublicOrderResponse:
    order = _get_order_or_404(db, current_user.restaurant_id, order_id)
    prev_status = order.status
    target = validate_order_transition(order.status, OrderStatus.REJECTED, order.order_type)

    order.status = target.value
    order.rejection_reason = payload.reason.strip()
    order.completed_at = datetime.now(UTC)

    if order.payment_status == OrderPaymentStatus.PAID.value:
        payment = db.scalar(select(Payment).where(Payment.order_id == order.id))
        if payment is not None and payment.provider_payment_id:
            try:
                refund_res = get_payment_provider().issue_refund(
                    provider_payment_id=payment.provider_payment_id,
                    amount_paise=payment.amount_paise,
                    idempotency_key=f"reject-{order.id}",
                    reason=order.rejection_reason,
                )
                payment.refund_id = refund_res.refund_id
                payment.refund_amount_paise = refund_res.amount_paise
                if refund_res.status == "processed":
                    payment.status = PaymentTransactionStatus.REFUNDED.value
                    order.payment_status = OrderPaymentStatus.REFUNDED.value
                else:
                    payment.status = PaymentTransactionStatus.REFUND_INITIATED.value
                    order.payment_status = OrderPaymentStatus.REFUND_PENDING.value
            except Exception:
                payment.status = PaymentTransactionStatus.REFUND_INITIATED.value
                payment.refund_amount_paise = payment.amount_paise
                order.payment_status = OrderPaymentStatus.REFUND_PENDING.value
        else:
            order.payment_status = OrderPaymentStatus.REFUND_PENDING.value
            if payment is not None:
                payment.status = PaymentTransactionStatus.REFUND_INITIATED.value
                payment.refund_amount_paise = payment.amount_paise

    db.add(
        OrderStatusHistory(
            restaurant_id=order.restaurant_id,
            order_id=order.id,
            from_status=prev_status,
            to_status=target.value,
            changed_by_user_id=current_user.id,
            note=order.rejection_reason,
        )
    )
    db.add(
        AuditLog(
            restaurant_id=order.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="ORDER_REJECTED",
            entity_type="order",
            entity_id=str(order.id),
            metadata_json={"reason": order.rejection_reason},
        )
    )
    db.commit()
    refreshed = _get_order_or_404(db, current_user.restaurant_id, order.id)
    _emit_order_update(refreshed)
    table_num = (
        db.scalar(
            select(RestaurantTable.table_number).where(RestaurantTable.id == refreshed.table_id)
        )
        if refreshed.table_id
        else None
    )
    return _owner_serialize(db, refreshed, table_num)


@router.post("/{order_id}/status", response_model=PublicOrderResponse)
def transition_order_status(
    order_id: UUID,
    payload: TransitionOrderStatusRequest,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> PublicOrderResponse:
    order = _get_order_or_404(db, current_user.restaurant_id, order_id)
    prev_status = order.status
    target = validate_order_transition(order.status, payload.status, order.order_type)

    now = datetime.now(UTC)
    order.status = target.value
    if target == OrderStatus.READY:
        order.ready_at = now
    elif target in {
        OrderStatus.DELIVERED,
        OrderStatus.COLLECTED,
        OrderStatus.SERVED,
        OrderStatus.CANCELLED,
    }:
        order.completed_at = now

    if order.order_type == OrderType.DELIVERY.value:
        assignment = db.scalar(
            select(DeliveryAssignment).where(DeliveryAssignment.order_id == order.id)
        )
        if assignment is not None:
            if payload.driver_name:
                assignment.driver_name = payload.driver_name.strip()
            if payload.driver_phone:
                assignment.driver_phone = payload.driver_phone.strip()
            if target == OrderStatus.OUT_FOR_DELIVERY:
                assignment.status = DeliveryStatus.OUT_FOR_DELIVERY.value
                assignment.dispatched_at = now
            elif target == OrderStatus.DELIVERED:
                assignment.status = DeliveryStatus.DELIVERED.value
                assignment.delivered_at = now

    db.add(
        OrderStatusHistory(
            restaurant_id=order.restaurant_id,
            order_id=order.id,
            from_status=prev_status,
            to_status=target.value,
            changed_by_user_id=current_user.id,
            note=payload.note,
        )
    )
    db.commit()
    refreshed = _get_order_or_404(db, current_user.restaurant_id, order.id)
    _emit_order_update(refreshed)
    table_num = (
        db.scalar(
            select(RestaurantTable.table_number).where(RestaurantTable.id == refreshed.table_id)
        )
        if refreshed.table_id
        else None
    )
    return _owner_serialize(db, refreshed, table_num)


@router.post("/{order_id}/cod-collected", response_model=PublicOrderResponse)
def mark_cod_collected(
    order_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> PublicOrderResponse:
    """Record Cash on Delivery collection by owner/staff separately from online payments."""
    order = _get_order_or_404(db, current_user.restaurant_id, order_id)
    if order.payment_method != PaymentMethod.COD.value:
        raise AppError(
            code="NOT_COD_ORDER",
            message="Only Cash on Delivery orders can be marked as COD collected.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    if order.status in {OrderStatus.REJECTED.value, OrderStatus.CANCELLED.value}:
        raise AppError(
            code="ORDER_CLOSED",
            message="Cannot collect payment on a rejected or cancelled order.",
            status_code=status.HTTP_409_CONFLICT,
        )
    if order.payment_status == OrderPaymentStatus.COD_COLLECTED.value:
        raise AppError(
            code="COD_ALREADY_COLLECTED",
            message="Cash on delivery has already been marked collected for this order.",
            status_code=status.HTTP_409_CONFLICT,
        )

    now = utc_now()
    order.payment_status = OrderPaymentStatus.COD_COLLECTED.value
    payment = db.scalar(select(Payment).where(Payment.order_id == order.id))
    if payment is not None:
        payment.status = PaymentTransactionStatus.COD_COLLECTED.value
        payment.collected_by_user_id = current_user.id
        payment.collected_at = now

    db.add(
        AuditLog(
            restaurant_id=order.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="COD_COLLECTED",
            entity_type="order",
            entity_id=str(order.id),
            metadata_json={"order_number": order.order_number, "amount_paise": order.total_paise},
        )
    )
    db.commit()
    refreshed = _get_order_or_404(db, current_user.restaurant_id, order.id)
    _emit_order_update(refreshed)
    table_num = (
        db.scalar(
            select(RestaurantTable.table_number).where(RestaurantTable.id == refreshed.table_id)
        )
        if refreshed.table_id
        else None
    )
    return _owner_serialize(db, refreshed, table_num)
