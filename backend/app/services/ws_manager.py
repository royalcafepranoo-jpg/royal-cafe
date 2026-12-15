"""In-process WebSocket connection manager for live customer and owner order updates."""

import asyncio
import logging
from collections import defaultdict
from typing import Any
from uuid import UUID

from fastapi import WebSocket

logger = logging.getLogger(__name__)


class OrderWebSocketManager:
    """Manages active WebSocket subscriptions for customer order tracking and owner queues."""

    def __init__(self) -> None:
        self._owner_connections: dict[UUID, set[WebSocket]] = defaultdict(set)
        self._customer_connections: dict[str, set[WebSocket]] = defaultdict(set)

    async def connect_owner(self, restaurant_id: UUID, websocket: WebSocket) -> None:
        await websocket.accept()
        self._owner_connections[restaurant_id].add(websocket)

    def disconnect_owner(self, restaurant_id: UUID, websocket: WebSocket) -> None:
        self._owner_connections[restaurant_id].discard(websocket)

    async def connect_customer(self, order_number: str, websocket: WebSocket) -> None:
        await websocket.accept()
        self._customer_connections[order_number].add(websocket)

    def disconnect_customer(self, order_number: str, websocket: WebSocket) -> None:
        self._customer_connections[order_number].discard(websocket)

    async def broadcast_order_event(
        self,
        *,
        restaurant_id: UUID,
        order_number: str,
        event: str,
        payload: dict[str, Any],
    ) -> None:
        message = {"event": event, "order_number": order_number, "data": payload}

        dead_owner: list[WebSocket] = []
        for ws in list(self._owner_connections.get(restaurant_id, ())):
            try:
                await ws.send_json(message)
            except Exception as exc:
                logger.debug("Owner WS send failed: %s", exc)
                dead_owner.append(ws)
        for ws in dead_owner:
            self.disconnect_owner(restaurant_id, ws)

        dead_customer: list[WebSocket] = []
        for ws in list(self._customer_connections.get(order_number, ())):
            try:
                await ws.send_json(message)
            except Exception as exc:
                logger.debug("Customer WS send failed: %s", exc)
                dead_customer.append(ws)
        for ws in dead_customer:
            self.disconnect_customer(order_number, ws)

    def emit_sync(
        self,
        *,
        restaurant_id: UUID,
        order_number: str,
        event: str,
        payload: dict[str, Any],
    ) -> None:
        """Schedule a WebSocket broadcast from a synchronous FastAPI route handler."""
        try:
            loop = asyncio.get_running_loop()
            loop.create_task(
                self.broadcast_order_event(
                    restaurant_id=restaurant_id,
                    order_number=order_number,
                    event=event,
                    payload=payload,
                )
            )
        except RuntimeError:
            # No active event loop (e.g. unit tests without ASGI WS loop); safe no-op
            pass


ws_manager = OrderWebSocketManager()
