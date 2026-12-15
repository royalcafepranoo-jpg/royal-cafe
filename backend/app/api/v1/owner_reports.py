"""Owner notifications (ack, retry, list) and Phase 4 dashboard summary endpoints."""

from collections import defaultdict
from datetime import UTC, datetime, timedelta
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, Query, status
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.api.deps import require_roles
from app.core.database import get_db
from app.core.exceptions import AppError
from app.models.audit import Notification
from app.models.enums import (
    NotificationStatus,
    OrderPaymentStatus,
    OrderStatus,
    PaymentMethod,
    UserRole,
)
from app.models.mixins import utc_now
from app.models.order import Order
from app.models.user import User
from app.schemas.notification import DashboardSummaryResponse, NotificationResponse
from app.schemas.report import (
    BestSellerItem,
    DailySalesPoint,
    MonthlySalesPoint,
    OrderTypeBreakdownItem,
    PaymentBreakdownSummary,
    SalesReportResponse,
)
from app.services.notification_service import retry_unacknowledged_order_notifications

router = APIRouter(prefix="/owner", tags=["Owner Dashboard & Notifications"])


@router.get("/reports/dashboard", response_model=DashboardSummaryResponse)
def get_owner_dashboard_summary(
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> DashboardSummaryResponse:
    """Return today's order counts, today's sales, and live operational queue counts."""
    now_utc = datetime.now(UTC)
    start_of_day = now_utc.replace(hour=0, minute=0, second=0, microsecond=0)

    orders = db.scalars(
        select(Order).where(Order.restaurant_id == current_user.restaurant_id)
    ).all()

    today_orders_count = 0
    today_sales_paise = 0
    pending_count = 0
    preparing_count = 0
    ready_count = 0
    completed_count = 0
    cancelled_or_rejected_count = 0

    for order in orders:
        created = order.created_at
        if created.tzinfo is None:
            created = created.replace(tzinfo=UTC)
        is_today = created >= start_of_day

        if is_today:
            today_orders_count += 1
            if order.status not in {OrderStatus.REJECTED.value, OrderStatus.CANCELLED.value}:
                today_sales_paise += order.total_paise

        if order.status == OrderStatus.PENDING.value:
            pending_count += 1
        elif order.status in {OrderStatus.ACCEPTED.value, OrderStatus.PREPARING.value}:
            preparing_count += 1
        elif order.status in {OrderStatus.READY.value, OrderStatus.OUT_FOR_DELIVERY.value}:
            ready_count += 1
        elif order.status in {
            OrderStatus.DELIVERED.value,
            OrderStatus.COLLECTED.value,
            OrderStatus.SERVED.value,
        }:
            completed_count += 1
        elif order.status in {OrderStatus.REJECTED.value, OrderStatus.CANCELLED.value}:
            cancelled_or_rejected_count += 1

    return DashboardSummaryResponse(
        today_orders_count=today_orders_count,
        today_sales_paise=today_sales_paise,
        pending_count=pending_count,
        preparing_count=preparing_count,
        ready_count=ready_count,
        completed_count=completed_count,
        cancelled_or_rejected_count=cancelled_or_rejected_count,
    )


@router.get("/notifications/pending", response_model=list[NotificationResponse])
def list_pending_notifications(
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> list[NotificationResponse]:
    """List unacknowledged notifications for active orders."""
    rows = db.scalars(
        select(Notification)
        .where(
            Notification.restaurant_id == current_user.restaurant_id,
            Notification.status != NotificationStatus.ACKED.value,
        )
        .order_by(Notification.created_at.desc())
        .limit(50)
    ).all()
    return [NotificationResponse.model_validate(n) for n in rows]


@router.post("/notifications/{notification_id}/ack", response_model=NotificationResponse)
def acknowledge_notification(
    notification_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> NotificationResponse:
    """Acknowledge receipt of an order alert from the Owner Android App."""
    note = db.scalar(
        select(Notification).where(
            Notification.id == notification_id,
            Notification.restaurant_id == current_user.restaurant_id,
        )
    )
    if note is None:
        raise AppError(
            code="NOTIFICATION_NOT_FOUND",
            message="Notification record was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    note.status = NotificationStatus.ACKED.value
    note.acknowledged_at = utc_now()
    db.commit()
    db.refresh(note)
    return NotificationResponse.model_validate(note)


@router.post("/notifications/retry-pending")
def trigger_retry_pending_notifications(
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> dict[str, int]:
    """Retry unacknowledged FCM alerts for orders still awaiting confirmation."""
    retried = retry_unacknowledged_order_notifications(db, current_user.restaurant_id)
    return {"retried_count": retried}


@router.get("/reports/sales", response_model=SalesReportResponse)
def get_sales_report(
    days: int = Query(default=30, ge=1, le=365),
    months: int = Query(default=12, ge=1, le=36),
    range_days: int | None = Query(
        default=None,
        ge=1,
        le=3650,
        description=(
            "Limit the whole report (totals, payments, channels, best sellers) to the "
            "last N days. Daily sales then also cover the same N days. Omit for all time."
        ),
    ),
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> SalesReportResponse:
    """Return daily/monthly sales, channel split, payment breakdown, and best-selling items."""
    orders = db.scalars(
        select(Order)
        .options(selectinload(Order.items))
        .where(Order.restaurant_id == current_user.restaurant_id)
        .order_by(Order.created_at.desc())
    ).all()

    now_utc = datetime.now(UTC)
    range_cutoff = now_utc - timedelta(days=range_days) if range_days is not None else None
    if range_days is not None:
        days = range_days
    daily_cutoff = now_utc - timedelta(days=days)
    monthly_cutoff = now_utc - timedelta(days=months * 31)

    excluded = {OrderStatus.REJECTED.value, OrderStatus.CANCELLED.value}
    daily_map: dict[str, list[int]] = defaultdict(lambda: [0, 0])
    monthly_map: dict[str, list[int]] = defaultdict(lambda: [0, 0])
    type_map: dict[str, list[int]] = defaultdict(lambda: [0, 0])
    item_agg: dict[UUID, dict[str, Any]] = {}

    total_orders = 0
    total_revenue_paise = 0

    online_paid_count = 0
    online_paid_paise = 0
    online_pending_or_failed_count = 0
    refunded_or_pending_count = 0
    refunded_paise = 0
    cod_collected_count = 0
    cod_collected_paise = 0
    cod_pending_count = 0
    cod_pending_paise = 0

    for order in orders:
        created = order.created_at
        if created.tzinfo is None:
            created = created.replace(tzinfo=UTC)

        if range_cutoff is not None and created < range_cutoff:
            continue

        if order.payment_method == PaymentMethod.ONLINE.value:
            if order.payment_status == OrderPaymentStatus.PAID.value:
                online_paid_count += 1
                online_paid_paise += order.total_paise
            elif order.payment_status in {
                OrderPaymentStatus.REFUNDED.value,
                OrderPaymentStatus.REFUND_PENDING.value,
            }:
                refunded_or_pending_count += 1
                refunded_paise += order.total_paise
            else:
                online_pending_or_failed_count += 1
        else:
            if order.status not in excluded:
                if order.payment_status == OrderPaymentStatus.COD_COLLECTED.value:
                    cod_collected_count += 1
                    cod_collected_paise += order.total_paise
                else:
                    cod_pending_count += 1
                    cod_pending_paise += order.total_paise

        if order.status in excluded:
            continue

        total_orders += 1
        total_revenue_paise += order.total_paise

        type_bucket = type_map[order.order_type]
        type_bucket[0] += 1
        type_bucket[1] += order.total_paise

        if created >= daily_cutoff:
            day_key = created.strftime("%Y-%m-%d")
            daily_map[day_key][0] += 1
            daily_map[day_key][1] += order.total_paise

        if created >= monthly_cutoff:
            month_key = created.strftime("%Y-%m")
            monthly_map[month_key][0] += 1
            monthly_map[month_key][1] += order.total_paise

        for line in order.items:
            entry = item_agg.get(line.menu_item_id)
            if entry is None:
                entry = {
                    "name": line.item_name_snapshot,
                    "qty": 0,
                    "rev": 0,
                }
                item_agg[line.menu_item_id] = entry
            entry["qty"] += line.quantity
            entry["rev"] += line.line_total_paise

    best_sellers = sorted(
        [
            BestSellerItem(
                menu_item_id=item_id,
                item_name=str(vals["name"]),
                quantity_sold=int(vals["qty"]),
                revenue_paise=int(vals["rev"]),
            )
            for item_id, vals in item_agg.items()
        ],
        key=lambda b: (b.quantity_sold, b.revenue_paise),
        reverse=True,
    )[:10]

    return SalesReportResponse(
        total_orders=total_orders,
        total_revenue_paise=total_revenue_paise,
        daily_sales=[
            DailySalesPoint(date=d, order_count=v[0], revenue_paise=v[1])
            for d, v in sorted(daily_map.items(), reverse=True)
        ],
        monthly_sales=[
            MonthlySalesPoint(month=m, order_count=v[0], revenue_paise=v[1])
            for m, v in sorted(monthly_map.items(), reverse=True)
        ],
        orders_by_type=[
            OrderTypeBreakdownItem(order_type=t, order_count=v[0], revenue_paise=v[1])
            for t, v in sorted(type_map.items())
        ],
        payment_breakdown=PaymentBreakdownSummary(
            online_paid_count=online_paid_count,
            online_paid_paise=online_paid_paise,
            online_pending_or_failed_count=online_pending_or_failed_count,
            refunded_or_pending_count=refunded_or_pending_count,
            refunded_paise=refunded_paise,
            cod_collected_count=cod_collected_count,
            cod_collected_paise=cod_collected_paise,
            cod_pending_count=cod_pending_count,
            cod_pending_paise=cod_pending_paise,
        ),
        best_selling_items=best_sellers,
    )
