"""Owner endpoints for drawing, editing, and managing PostGIS polygon delivery zones."""

from uuid import UUID

from fastapi import APIRouter, Depends, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import require_roles
from app.core.database import get_db
from app.core.exceptions import AppError
from app.models.audit import AuditLog
from app.models.delivery import DeliveryZone
from app.models.enums import UserRole
from app.models.mixins import utc_now
from app.models.user import User
from app.schemas.common import MessageResponse
from app.schemas.delivery import (
    DeliveryZoneCreate,
    DeliveryZoneResponse,
    DeliveryZoneUpdate,
)
from app.services.geospatial import boundary_to_geojson, geojson_to_wkt_polygon

router = APIRouter(prefix="/owner/delivery-zones", tags=["Owner Delivery Zones"])


def serialize_zone(zone: DeliveryZone) -> DeliveryZoneResponse:
    return DeliveryZoneResponse(
        id=zone.id,
        name=zone.name,
        boundary=boundary_to_geojson(zone.boundary),
        delivery_fee_paise=zone.delivery_fee_paise,
        min_order_paise=zone.min_order_paise,
        estimated_delivery_minutes=zone.estimated_delivery_minutes,
        is_active=zone.is_active,
    )


def _get_zone_or_404(db: Session, restaurant_id: UUID, zone_id: UUID) -> DeliveryZone:
    zone = db.scalar(
        select(DeliveryZone).where(
            DeliveryZone.id == zone_id,
            DeliveryZone.restaurant_id == restaurant_id,
            DeliveryZone.deleted_at.is_(None),
        )
    )
    if zone is None:
        raise AppError(
            code="DELIVERY_ZONE_NOT_FOUND",
            message="Delivery zone was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    return zone


@router.get("", response_model=list[DeliveryZoneResponse])
def list_delivery_zones(
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> list[DeliveryZoneResponse]:
    zones = db.scalars(
        select(DeliveryZone)
        .where(
            DeliveryZone.restaurant_id == current_user.restaurant_id,
            DeliveryZone.deleted_at.is_(None),
        )
        .order_by(DeliveryZone.created_at.asc())
    ).all()
    return [serialize_zone(z) for z in zones]


@router.post("", response_model=DeliveryZoneResponse, status_code=status.HTTP_201_CREATED)
def create_delivery_zone(
    payload: DeliveryZoneCreate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> DeliveryZoneResponse:
    wkt_polygon = geojson_to_wkt_polygon(payload.boundary)
    zone = DeliveryZone(
        restaurant_id=current_user.restaurant_id,
        name=payload.name.strip(),
        boundary=wkt_polygon,
        delivery_fee_paise=payload.delivery_fee_paise,
        min_order_paise=payload.min_order_paise,
        estimated_delivery_minutes=payload.estimated_delivery_minutes,
        is_active=payload.is_active,
    )
    db.add(zone)
    db.flush()
    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="DELIVERY_ZONE_CREATED",
            entity_type="delivery_zone",
            entity_id=str(zone.id),
            metadata_json={"name": zone.name, "delivery_fee_paise": zone.delivery_fee_paise},
        )
    )
    db.commit()
    db.refresh(zone)
    return serialize_zone(zone)


@router.patch("/{zone_id}", response_model=DeliveryZoneResponse)
def update_delivery_zone(
    zone_id: UUID,
    payload: DeliveryZoneUpdate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> DeliveryZoneResponse:
    zone = _get_zone_or_404(db, current_user.restaurant_id, zone_id)
    data = payload.model_dump(exclude_unset=True)

    if payload.boundary is not None:
        zone.boundary = geojson_to_wkt_polygon(payload.boundary)
    data.pop("boundary", None)

    for field_name, value in data.items():
        if field_name == "name" and isinstance(value, str):
            value = value.strip()
        setattr(zone, field_name, value)

    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="DELIVERY_ZONE_UPDATED",
            entity_type="delivery_zone",
            entity_id=str(zone.id),
            metadata_json={"updated_fields": sorted(data.keys())},
        )
    )
    db.commit()
    db.refresh(zone)
    return serialize_zone(zone)


@router.delete("/{zone_id}", response_model=MessageResponse)
def delete_delivery_zone(
    zone_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> MessageResponse:
    zone = _get_zone_or_404(db, current_user.restaurant_id, zone_id)
    zone.deleted_at = utc_now()
    zone.is_active = False
    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="DELIVERY_ZONE_DELETED",
            entity_type="delivery_zone",
            entity_id=str(zone.id),
            metadata_json={"name": zone.name},
        )
    )
    db.commit()
    return MessageResponse(message="Delivery zone deleted.")
