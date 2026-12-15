"""Notification schemas for owner push alerts and acknowledgment."""

from datetime import datetime
from typing import Any
from uuid import UUID

from pydantic import BaseModel, ConfigDict


class NotificationResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    order_id: UUID | None = None
    channel: str
    event_type: str
    title: str
    body: str
    payload: dict[str, Any]
    status: str
    attempts: int
    last_error: str | None = None
    sent_at: datetime | None = None
    acknowledged_at: datetime | None = None
    created_at: datetime


class DashboardSummaryResponse(BaseModel):
    today_orders_count: int
    today_sales_paise: int
    pending_count: int
    preparing_count: int
    ready_count: int
    completed_count: int
    cancelled_or_rejected_count: int
