"""Owner endpoints for restaurant table management and printable QR codes."""

from typing import Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Query, Response, status
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.api.deps import require_roles
from app.core.database import get_db
from app.core.exceptions import AppError
from app.core.security import generate_qr_token
from app.models.audit import AuditLog
from app.models.enums import UserRole
from app.models.mixins import utc_now
from app.models.restaurant import Restaurant
from app.models.table import QRCode, RestaurantTable
from app.models.user import User
from app.schemas.common import MessageResponse
from app.schemas.table import OwnerTableResponse, QRCodeSummary, TableCreate, TableUpdate
from app.services.qr_service import (
    build_customer_qr_url,
    render_printable_qr_png,
    render_qr_svg,
)

router = APIRouter(prefix="/owner/tables", tags=["Owner Tables & QR"])


def _serialize_table(table: RestaurantTable) -> OwnerTableResponse:
    ordered_qrs = sorted(table.qr_codes, key=lambda q: q.created_at, reverse=True)
    active_qr = next((qr for qr in ordered_qrs if qr.is_active), None)
    if active_qr is None and table.qr_codes:
        active_qr = sorted(table.qr_codes, key=lambda q: q.created_at, reverse=True)[0]

    return OwnerTableResponse(
        id=table.id,
        table_number=table.table_number,
        label=table.label,
        capacity=table.capacity,
        is_active=table.is_active,
        active_qr=QRCodeSummary.model_validate(active_qr) if active_qr else None,
        customer_qr_url=build_customer_qr_url(active_qr.token) if active_qr else None,
    )


def _get_table_or_404(db: Session, restaurant_id: UUID, table_id: UUID) -> RestaurantTable:
    table = db.scalar(
        select(RestaurantTable)
        .options(selectinload(RestaurantTable.qr_codes))
        .where(
            RestaurantTable.id == table_id,
            RestaurantTable.restaurant_id == restaurant_id,
            RestaurantTable.deleted_at.is_(None),
        )
    )
    if table is None:
        raise AppError(
            code="TABLE_NOT_FOUND",
            message="Table was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    return table


@router.get("", response_model=list[OwnerTableResponse])
def list_tables(
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> list[OwnerTableResponse]:
    tables = db.scalars(
        select(RestaurantTable)
        .options(selectinload(RestaurantTable.qr_codes))
        .where(
            RestaurantTable.restaurant_id == current_user.restaurant_id,
            RestaurantTable.deleted_at.is_(None),
        )
        .order_by(RestaurantTable.table_number.asc())
    ).all()
    return [_serialize_table(t) for t in tables]


@router.post("", response_model=OwnerTableResponse, status_code=status.HTTP_201_CREATED)
def create_table(
    payload: TableCreate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> OwnerTableResponse:
    table_num = payload.table_number.strip()
    existing = db.scalar(
        select(RestaurantTable).where(
            RestaurantTable.restaurant_id == current_user.restaurant_id,
            RestaurantTable.table_number == table_num,
            RestaurantTable.deleted_at.is_(None),
        )
    )
    if existing is not None:
        raise AppError(
            code="DUPLICATE_TABLE_NUMBER",
            message=f"Table '{table_num}' already exists.",
            status_code=status.HTTP_409_CONFLICT,
        )

    table = RestaurantTable(
        restaurant_id=current_user.restaurant_id,
        table_number=table_num,
        label=payload.label.strip() if payload.label else None,
        capacity=payload.capacity,
        is_active=payload.is_active,
    )
    db.add(table)
    db.flush()

    qr = QRCode(
        restaurant_id=current_user.restaurant_id,
        table_id=table.id,
        token=generate_qr_token(),
        is_active=True,
    )
    db.add(qr)
    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="TABLE_CREATED",
            entity_type="restaurant_table",
            entity_id=str(table.id),
            metadata_json={"table_number": table_num},
        )
    )
    db.commit()
    return _serialize_table(_get_table_or_404(db, current_user.restaurant_id, table.id))


@router.patch("/{table_id}", response_model=OwnerTableResponse)
def update_table(
    table_id: UUID,
    payload: TableUpdate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> OwnerTableResponse:
    table = _get_table_or_404(db, current_user.restaurant_id, table_id)
    data = payload.model_dump(exclude_unset=True)
    qr_active = data.pop("qr_active", None)

    if "table_number" in data and data["table_number"]:
        new_num = data["table_number"].strip()
        conflict = db.scalar(
            select(RestaurantTable).where(
                RestaurantTable.restaurant_id == current_user.restaurant_id,
                RestaurantTable.table_number == new_num,
                RestaurantTable.id != table.id,
                RestaurantTable.deleted_at.is_(None),
            )
        )
        if conflict is not None:
            raise AppError(
                code="DUPLICATE_TABLE_NUMBER",
                message=f"Table '{new_num}' already exists.",
                status_code=status.HTTP_409_CONFLICT,
            )
        data["table_number"] = new_num

    for field_name, value in data.items():
        setattr(table, field_name, value)

    if qr_active is not None:
        latest_qr = next(
            iter(sorted(table.qr_codes, key=lambda q: q.created_at, reverse=True)),
            None,
        )
        if latest_qr is not None:
            latest_qr.is_active = qr_active

    db.commit()
    return _serialize_table(_get_table_or_404(db, current_user.restaurant_id, table.id))


@router.delete("/{table_id}", response_model=MessageResponse)
def delete_table(
    table_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> MessageResponse:
    table = _get_table_or_404(db, current_user.restaurant_id, table_id)
    table.deleted_at = utc_now()
    table.is_active = False
    for qr in table.qr_codes:
        qr.is_active = False
    db.commit()
    return MessageResponse(message="Table deleted.")


@router.post("/{table_id}/rotate-qr", response_model=OwnerTableResponse)
def rotate_table_qr(
    table_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> OwnerTableResponse:
    """Revoke previous QR codes for this table and issue a fresh unguessable token."""
    table = _get_table_or_404(db, current_user.restaurant_id, table_id)
    for qr in table.qr_codes:
        qr.is_active = False

    new_qr = QRCode(
        restaurant_id=current_user.restaurant_id,
        table_id=table.id,
        token=generate_qr_token(),
        is_active=True,
    )
    db.add(new_qr)
    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="TABLE_QR_ROTATED",
            entity_type="restaurant_table",
            entity_id=str(table.id),
            metadata_json={"table_number": table.table_number},
        )
    )
    db.commit()
    return _serialize_table(_get_table_or_404(db, current_user.restaurant_id, table.id))


@router.get("/{table_id}/qr-image")
def download_table_qr_image(
    table_id: UUID,
    format: Literal["png", "svg"] = Query(default="png"),
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> Response:
    """Return printable PNG or SVG QR image for the table's active QR token."""
    table = _get_table_or_404(db, current_user.restaurant_id, table_id)
    ordered_qrs = sorted(table.qr_codes, key=lambda x: x.created_at, reverse=True)
    active_qr = next((q for q in ordered_qrs if q.is_active), None)
    if active_qr is None:
        raise AppError(
            code="QR_DISABLED",
            message="No active QR code exists for this table.",
            status_code=status.HTTP_409_CONFLICT,
        )

    restaurant = db.scalar(select(Restaurant).where(Restaurant.id == current_user.restaurant_id))
    restaurant_name = restaurant.name if restaurant else "Restaurant"
    url = build_customer_qr_url(active_qr.token)
    safe_slug = table.table_number.lower().replace(" ", "-")

    if format == "svg":
        svg_bytes = render_qr_svg(url)
        return Response(
            content=svg_bytes,
            media_type="image/svg+xml",
            headers={"Content-Disposition": f'attachment; filename="{safe_slug}-qr.svg"'},
        )

    png_bytes = render_printable_qr_png(url, restaurant_name, table.table_number)
    return Response(
        content=png_bytes,
        media_type="image/png",
        headers={"Content-Disposition": f'attachment; filename="{safe_slug}-qr.png"'},
    )
