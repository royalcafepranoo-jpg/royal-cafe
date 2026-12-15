"""WebSocket endpoints for live owner order queue and customer order tracking."""

from uuid import UUID

import jwt
from fastapi import APIRouter, Depends, Query, WebSocket, WebSocketDisconnect, status
from sqlalchemy import select
from sqlalchemy.orm import Session, sessionmaker

from app.core.database import get_session_factory
from app.core.security import decode_token
from app.models.order import Order
from app.models.user import User
from app.services.ws_manager import ws_manager

router = APIRouter(prefix="/ws", tags=["WebSockets"])


def _normalize_phone_ws(raw_phone: str) -> str | None:
    digits = "".join(ch for ch in raw_phone if ch.isdigit())
    if len(digits) == 12 and digits.startswith("91"):
        digits = digits[2:]
    elif len(digits) == 11 and digits.startswith("0"):
        digits = digits[1:]
    if len(digits) != 10:
        return None
    return f"+91{digits}"


@router.websocket("/owner/orders")
async def owner_orders_ws(
    websocket: WebSocket,
    token: str = Query(...),
    session_factory: sessionmaker[Session] = Depends(get_session_factory),
) -> None:
    """Authenticated owner/staff stream for real-time new orders and updates."""
    try:
        claims = decode_token(token)
        if claims.get("type") != "access" or not claims.get("sub"):
            await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
            return
        user_id = UUID(str(claims["sub"]))
    except (jwt.PyJWTError, ValueError):
        await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
        return

    with session_factory() as db:
        user = db.scalar(
            select(User).where(
                User.id == user_id,
                User.deleted_at.is_(None),
                User.is_active.is_(True),
            )
        )
        if user is None:
            await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
            return
        restaurant_id = user.restaurant_id

    await ws_manager.connect_owner(restaurant_id, websocket)
    try:
        await websocket.send_json({"event": "connected", "restaurant_id": str(restaurant_id)})
        while True:
            text_msg = await websocket.receive_text()
            if text_msg == "ping":
                await websocket.send_json({"event": "pong"})
    except WebSocketDisconnect:
        ws_manager.disconnect_owner(restaurant_id, websocket)


@router.websocket("/orders/{order_number}")
async def customer_order_ws(
    websocket: WebSocket,
    order_number: str,
    phone: str | None = Query(default=None),
    token: str | None = Query(default=None),
    session_factory: sessionmaker[Session] = Depends(get_session_factory),
) -> None:
    """Customer live order tracking stream, verified by phone or tracking token."""
    if token is not None and len(token) >= 16:
        proof = Order.tracking_token == token
    else:
        normalized_phone = _normalize_phone_ws(phone or "")
        if normalized_phone is None:
            await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
            return
        proof = Order.customer_phone == normalized_phone

    with session_factory() as db:
        order = db.scalar(
            select(Order).where(
                Order.order_number == order_number.strip(),
                proof,
            )
        )
        if order is None:
            await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
            return
        initial_payload = {
            "order_number": order.order_number,
            "status": order.status,
            "payment_status": order.payment_status,
            "estimated_prep_minutes": order.estimated_prep_minutes,
        }

    await ws_manager.connect_customer(order_number.strip(), websocket)
    try:
        await websocket.send_json({"event": "order.snapshot", "data": initial_payload})
        while True:
            text_msg = await websocket.receive_text()
            if text_msg == "ping":
                await websocket.send_json({"event": "pong"})
    except WebSocketDisconnect:
        ws_manager.disconnect_customer(order_number.strip(), websocket)
