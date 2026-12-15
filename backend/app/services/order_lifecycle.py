"""Strict server-side order lifecycle state machine."""

from app.core.exceptions import AppError
from app.models.enums import OrderStatus, OrderType

ALLOWED_TRANSITIONS: dict[OrderStatus, dict[OrderType, set[OrderStatus]]] = {
    OrderStatus.PENDING: {
        OrderType.DINE_IN: {OrderStatus.ACCEPTED, OrderStatus.REJECTED, OrderStatus.CANCELLED},
        OrderType.DELIVERY: {OrderStatus.ACCEPTED, OrderStatus.REJECTED, OrderStatus.CANCELLED},
        OrderType.TAKEAWAY: {OrderStatus.ACCEPTED, OrderStatus.REJECTED, OrderStatus.CANCELLED},
    },
    OrderStatus.ACCEPTED: {
        OrderType.DINE_IN: {OrderStatus.PREPARING, OrderStatus.CANCELLED},
        OrderType.DELIVERY: {OrderStatus.PREPARING, OrderStatus.CANCELLED},
        OrderType.TAKEAWAY: {OrderStatus.PREPARING, OrderStatus.CANCELLED},
    },
    OrderStatus.PREPARING: {
        OrderType.DINE_IN: {OrderStatus.READY},
        OrderType.DELIVERY: {OrderStatus.READY},
        OrderType.TAKEAWAY: {OrderStatus.READY},
    },
    OrderStatus.READY: {
        OrderType.DINE_IN: {OrderStatus.SERVED},
        OrderType.DELIVERY: {OrderStatus.OUT_FOR_DELIVERY},
        OrderType.TAKEAWAY: {OrderStatus.COLLECTED},
    },
    OrderStatus.OUT_FOR_DELIVERY: {
        OrderType.DELIVERY: {OrderStatus.DELIVERED},
    },
    OrderStatus.DELIVERED: {},
    OrderStatus.COLLECTED: {},
    OrderStatus.SERVED: {},
    OrderStatus.REJECTED: {},
    OrderStatus.CANCELLED: {},
}

TERMINAL_STATUSES: frozenset[OrderStatus] = frozenset(
    {
        OrderStatus.DELIVERED,
        OrderStatus.COLLECTED,
        OrderStatus.SERVED,
        OrderStatus.REJECTED,
        OrderStatus.CANCELLED,
    }
)


def validate_order_transition(
    current_status: OrderStatus | str,
    target_status: OrderStatus | str,
    order_type: OrderType | str,
) -> OrderStatus:
    """Validate an order status transition for the given order channel."""
    current = OrderStatus(current_status)
    target = OrderStatus(target_status)
    channel = OrderType(order_type)

    allowed = ALLOWED_TRANSITIONS.get(current, {}).get(channel, set())
    if target not in allowed:
        raise AppError(
            code="INVALID_ORDER_TRANSITION",
            message=(
                f"Cannot transition {channel.value} order from {current.value} to {target.value}."
            ),
            status_code=409,
            details={
                "order_type": channel.value,
                "current_status": current.value,
                "target_status": target.value,
                "allowed_targets": sorted(s.value for s in allowed),
            },
        )
    return target
