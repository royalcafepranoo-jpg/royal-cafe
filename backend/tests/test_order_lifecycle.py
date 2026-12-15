"""Phase 1 order lifecycle state machine tests."""

import pytest

from app.core.exceptions import AppError
from app.models.enums import OrderStatus, OrderType
from app.services.order_lifecycle import validate_order_transition


def test_delivery_order_happy_path_transitions() -> None:
    assert (
        validate_order_transition(OrderStatus.PENDING, OrderStatus.ACCEPTED, OrderType.DELIVERY)
        == OrderStatus.ACCEPTED
    )
    assert (
        validate_order_transition(OrderStatus.ACCEPTED, OrderStatus.PREPARING, OrderType.DELIVERY)
        == OrderStatus.PREPARING
    )
    assert (
        validate_order_transition(OrderStatus.PREPARING, OrderStatus.READY, OrderType.DELIVERY)
        == OrderStatus.READY
    )
    assert (
        validate_order_transition(
            OrderStatus.READY, OrderStatus.OUT_FOR_DELIVERY, OrderType.DELIVERY
        )
        == OrderStatus.OUT_FOR_DELIVERY
    )
    assert (
        validate_order_transition(
            OrderStatus.OUT_FOR_DELIVERY, OrderStatus.DELIVERED, OrderType.DELIVERY
        )
        == OrderStatus.DELIVERED
    )


def test_dine_in_and_takeaway_completion_transitions() -> None:
    assert (
        validate_order_transition(OrderStatus.READY, OrderStatus.SERVED, OrderType.DINE_IN)
        == OrderStatus.SERVED
    )
    assert (
        validate_order_transition(OrderStatus.READY, OrderStatus.COLLECTED, OrderType.TAKEAWAY)
        == OrderStatus.COLLECTED
    )


def test_invalid_cross_channel_and_terminal_transitions_rejected() -> None:
    with pytest.raises(AppError) as exc_info:
        validate_order_transition(
            OrderStatus.READY, OrderStatus.OUT_FOR_DELIVERY, OrderType.DINE_IN
        )
    assert exc_info.value.code == "INVALID_ORDER_TRANSITION"
    assert exc_info.value.status_code == 409

    with pytest.raises(AppError):
        validate_order_transition(OrderStatus.REJECTED, OrderStatus.ACCEPTED, OrderType.TAKEAWAY)

    with pytest.raises(AppError):
        validate_order_transition(OrderStatus.PENDING, OrderStatus.READY, OrderType.DELIVERY)
