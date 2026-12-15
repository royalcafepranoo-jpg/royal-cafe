"""Reliable owner notification dispatch (FCM HTTP v1 abstraction + retry ledger)."""

import json
import logging
from pathlib import Path
from typing import Protocol
from uuid import UUID

import httpx
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.models.audit import Notification
from app.models.enums import NotificationChannel, NotificationStatus, OrderStatus
from app.models.mixins import utc_now
from app.models.order import Order
from app.models.user import User

logger = logging.getLogger(__name__)


class FCMTransport(Protocol):
    """Transport interface for sending push messages to Android FCM tokens."""

    def send(
        self,
        *,
        tokens: list[str],
        title: str,
        body: str,
        data: dict[str, str],
        channel_id: str,
        sound: str,
    ) -> tuple[bool, str | None]: ...


class LoggingMockFCMTransport:
    """Local dev/test transport used when no Firebase service account JSON is configured."""

    def send(
        self,
        *,
        tokens: list[str],
        title: str,
        body: str,
        data: dict[str, str],
        channel_id: str,
        sound: str,
    ) -> tuple[bool, str | None]:
        logger.info(
            "Mock FCM dispatch executed",
            extra={
                "extra_data": {
                    "token_count": len(tokens),
                    "channel_id": channel_id,
                    "sound": sound,
                    "title": title,
                    "data": data,
                }
            },
        )
        return True, None


class FirebaseHTTPv1FCMTransport:
    """Sends real high-priority Android messages via Firebase Cloud Messaging HTTP v1 API."""

    def __init__(self, credentials_path: str = "", credentials_json: str = "") -> None:
        self.credentials_path = credentials_path
        self.credentials_json = credentials_json

    def _load_credentials_info(self) -> dict:
        if self.credentials_json.strip():
            return json.loads(self.credentials_json)
        return json.loads(Path(self.credentials_path).read_text(encoding="utf-8"))

    def send(
        self,
        *,
        tokens: list[str],
        title: str,
        body: str,
        data: dict[str, str],
        channel_id: str,
        sound: str,
    ) -> tuple[bool, str | None]:
        if not tokens:
            return False, "No registered FCM device tokens."

        try:
            from google.auth.transport.requests import Request as GoogleAuthRequest
            from google.oauth2 import service_account
        except ImportError:
            return False, "google-auth package is not installed for FCM HTTP v1 transport."

        try:
            creds_data = self._load_credentials_info()
            project_id = creds_data["project_id"]
            credentials = service_account.Credentials.from_service_account_info(
                creds_data,
                scopes=["https://www.googleapis.com/auth/firebase.messaging"],
            )
            credentials.refresh(GoogleAuthRequest())
            endpoint = f"https://fcm.googleapis.com/v1/projects/{project_id}/messages:send"
            headers = {"Authorization": f"Bearer {credentials.token}"}

            any_success = False
            errors: list[str] = []
            with httpx.Client(timeout=8.0) as client:
                for token in tokens:
                    # Send high-priority data-only payload so Android always invokes
                    # FirebaseMessaging.onBackgroundMessage (even when app is closed)
                    # to trigger full-screen intent + continuous ringing.
                    data_payload = {
                        **data,
                        "title": title,
                        "body": body,
                        "channel_id": channel_id,
                        "sound": sound,
                    }
                    payload = {
                        "message": {
                            "token": token,
                            "data": data_payload,
                            "android": {
                                "priority": "HIGH",
                                "ttl": "120s",
                            },
                        }
                    }
                    resp = client.post(endpoint, headers=headers, json=payload)
                    if resp.status_code == 200:
                        any_success = True
                    else:
                        errors.append(f"HTTP {resp.status_code}: {resp.text[:160]}")

            if any_success:
                return True, "; ".join(errors) if errors else None
            return False, "; ".join(errors) or "FCM send failed."
        except Exception as exc:
            return False, str(exc)


def _resolve_credentials_path(raw_path: str) -> Path | None:
    if not raw_path:
        return None
    candidate = Path(raw_path)
    if candidate.is_file():
        return candidate
    backend_root = Path(__file__).resolve().parents[2]
    rel = backend_root / raw_path
    return rel if rel.is_file() else None


def get_fcm_transport() -> FCMTransport:
    """Return configured FCM transport (HTTP v1 if credentials JSON/file exist, else mock)."""
    settings = get_settings()
    if settings.fcm_credentials_json.strip():
        return FirebaseHTTPv1FCMTransport(credentials_json=settings.fcm_credentials_json)
    resolved = _resolve_credentials_path(settings.fcm_credentials_path)
    if resolved is not None:
        return FirebaseHTTPv1FCMTransport(credentials_path=str(resolved))
    return LoggingMockFCMTransport()


def collect_restaurant_fcm_tokens(db: Session, restaurant_id: UUID) -> list[str]:
    """Gather unique active FCM tokens across owner/manager/staff users of a restaurant."""
    users = db.scalars(
        select(User).where(
            User.restaurant_id == restaurant_id,
            User.deleted_at.is_(None),
            User.is_active.is_(True),
        )
    ).all()
    seen: list[str] = []
    for user in users:
        for tok in user.fcm_tokens or []:
            if isinstance(tok, str) and tok and tok not in seen:
                seen.append(tok)
    return seen


def dispatch_notification(
    db: Session,
    notification: Notification,
    transport: FCMTransport | None = None,
) -> Notification:
    """Attempt FCM delivery for a persisted notification record and update attempt status."""
    active_transport = transport or get_fcm_transport()
    tokens = collect_restaurant_fcm_tokens(db, notification.restaurant_id)
    notification.attempts += 1

    if not tokens:
        notification.status = NotificationStatus.FAILED.value
        notification.last_error = "No registered owner FCM tokens."
        return notification

    data_strings = {k: str(v) for k, v in (notification.payload or {}).items()}
    data_strings["notification_id"] = str(notification.id)
    data_strings["event_type"] = notification.event_type

    ok, err = active_transport.send(
        tokens=tokens,
        title=notification.title,
        body=notification.body,
        data=data_strings,
        channel_id="new_orders_alarm_v2",
        sound="order_alert",
    )
    if ok:
        notification.status = NotificationStatus.SENT.value
        notification.sent_at = utc_now()
        notification.last_error = err
    else:
        notification.status = NotificationStatus.FAILED.value
        notification.last_error = err or "FCM dispatch error"
    return notification


def retry_unacknowledged_order_notifications(
    db: Session,
    restaurant_id: UUID,
    *,
    max_attempts: int = 5,
    transport: FCMTransport | None = None,
) -> int:
    """Retry unacknowledged notifications for orders that are still PENDING owner action."""
    candidates = db.scalars(
        select(Notification)
        .join(Order, Notification.order_id == Order.id)
        .where(
            Notification.restaurant_id == restaurant_id,
            Notification.channel == NotificationChannel.FCM.value,
            Notification.status.in_(
                [NotificationStatus.PENDING.value, NotificationStatus.FAILED.value]
            ),
            Notification.attempts < max_attempts,
            Order.status == OrderStatus.PENDING.value,
        )
    ).all()

    retried = 0
    for note in candidates:
        dispatch_notification(db, note, transport=transport)
        retried += 1
    if retried:
        db.commit()
    return retried
