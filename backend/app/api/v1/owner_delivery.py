"""Owner endpoints for drawing, marking road-corridor places, and managing delivery zones."""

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
from app.models.restaurant import Restaurant
from app.models.user import User
from app.schemas.common import MessageResponse
from app.schemas.delivery import (
    DeliveryZoneCreate,
    DeliveryZoneResponse,
    DeliveryZoneUpdate,
    RoadCorridorPreviewRequest,
    RoadCorridorPreviewResponse,
    RoadCorridorZoneCreate,
)
from app.services import road_routing
from app.services.geospatial import (
    boundary_to_geojson,
    build_road_corridor_polygon,
    extract_point_lat_lng,
    geojson_to_wkt_polygon,
)
from app.services.road_routing import RoutingUnavailableError

router = APIRouter(prefix="/owner/delivery-zones", tags=["Owner Delivery Zones"])


def serialize_zone(zone: DeliveryZone) -> DeliveryZoneResponse:
    raw_route = zone.route_coordinates if isinstance(zone.route_coordinates, list) else None
    zone_type = "ROAD_CORRIDOR" if zone.zone_type == "ROAD_CORRIDOR" else "POLYGON"
    return DeliveryZoneResponse(
        id=zone.id,
        name=zone.name,
        zone_type=zone_type,
        boundary=boundary_to_geojson(zone.boundary),
        target_latitude=zone.target_latitude,
        target_longitude=zone.target_longitude,
        corridor_radius_meters=zone.corridor_radius_meters,
        road_distance_meters=zone.road_distance_meters,
        route_coordinates=raw_route,
        road_available=zone.road_available,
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


def _resolve_restaurant_origin(
    db: Session,
    restaurant_id: UUID,
    override_lat: float | None = None,
    override_lng: float | None = None,
) -> tuple[float, float]:
    if (override_lat is not None) != (override_lng is not None):
        raise AppError(
            code="INVALID_COORDINATES",
            message="Both origin_latitude and origin_longitude must be provided together.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    if override_lat is not None and override_lng is not None:
        return override_lat, override_lng

    restaurant = db.scalar(select(Restaurant).where(Restaurant.id == restaurant_id))
    lat, lng = extract_point_lat_lng(restaurant.location if restaurant else None)
    if lat is None or lng is None:
        raise AppError(
            code="RESTAURANT_LOCATION_REQUIRED",
            message=(
                "Set your restaurant's location pin on the map before marking "
                "road delivery places."
            ),
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    return lat, lng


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


@router.post("/preview-road", response_model=RoadCorridorPreviewResponse)
def preview_road_corridor(
    payload: RoadCorridorPreviewRequest,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> RoadCorridorPreviewResponse:
    """Check if a drivable road reaches the marked place and preview its 100 m buffer."""
    origin_lat, origin_lng = _resolve_restaurant_origin(
        db,
        current_user.restaurant_id,
        payload.origin_latitude,
        payload.origin_longitude,
    )
    try:
        route = road_routing.fetch_driving_road(
            origin_lat,
            origin_lng,
            payload.target_latitude,
            payload.target_longitude,
        )
    except RoutingUnavailableError as exc:
        raise AppError(
            code="ROUTING_UNAVAILABLE",
            message=str(exc),
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        ) from exc

    if not route.road_available or not route.coordinates:
        return RoadCorridorPreviewResponse(
            road_available=False,
            reason=route.reason or "No drivable road connects the restaurant to this place.",
            origin_latitude=origin_lat,
            origin_longitude=origin_lng,
            target_latitude=payload.target_latitude,
            target_longitude=payload.target_longitude,
            corridor_radius_meters=payload.corridor_radius_meters,
        )

    boundary = build_road_corridor_polygon(
        db,
        route.coordinates,
        radius_meters=payload.corridor_radius_meters,
    )
    return RoadCorridorPreviewResponse(
        road_available=True,
        origin_latitude=origin_lat,
        origin_longitude=origin_lng,
        target_latitude=payload.target_latitude,
        target_longitude=payload.target_longitude,
        corridor_radius_meters=payload.corridor_radius_meters,
        road_distance_meters=route.distance_meters,
        estimated_travel_minutes=route.duration_minutes,
        route_coordinates=route.coordinates,
        boundary=boundary,
    )


@router.post(
    "/road-corridor",
    response_model=DeliveryZoneResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_road_corridor_zone(
    payload: RoadCorridorZoneCreate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> DeliveryZoneResponse:
    """Mark a destination place and cover its road + 100 m buffer when road is connected."""
    origin_lat, origin_lng = _resolve_restaurant_origin(db, current_user.restaurant_id)
    try:
        route = road_routing.fetch_driving_road(
            origin_lat,
            origin_lng,
            payload.target_latitude,
            payload.target_longitude,
        )
    except RoutingUnavailableError as exc:
        raise AppError(
            code="ROUTING_UNAVAILABLE",
            message=str(exc),
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        ) from exc

    if not route.road_available or not route.coordinates:
        raise AppError(
            code="NO_ROAD_AVAILABLE",
            message=route.reason or "No drivable road connects the restaurant to this place.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    boundary_geojson = build_road_corridor_polygon(
        db,
        route.coordinates,
        radius_meters=payload.corridor_radius_meters,
    )
    wkt_polygon = geojson_to_wkt_polygon(boundary_geojson)
    eta_minutes = (
        payload.estimated_delivery_minutes
        if payload.estimated_delivery_minutes is not None
        else route.duration_minutes
    )

    zone = DeliveryZone(
        restaurant_id=current_user.restaurant_id,
        name=payload.name.strip(),
        zone_type="ROAD_CORRIDOR",
        boundary=wkt_polygon,
        target_latitude=payload.target_latitude,
        target_longitude=payload.target_longitude,
        corridor_radius_meters=payload.corridor_radius_meters,
        road_distance_meters=route.distance_meters,
        route_coordinates=route.coordinates,
        road_available=True,
        delivery_fee_paise=payload.delivery_fee_paise,
        min_order_paise=payload.min_order_paise,
        estimated_delivery_minutes=eta_minutes,
        is_active=payload.is_active,
    )
    db.add(zone)
    db.flush()
    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="DELIVERY_ROAD_CORRIDOR_CREATED",
            entity_type="delivery_zone",
            entity_id=str(zone.id),
            metadata_json={
                "name": zone.name,
                "road_distance_meters": route.distance_meters,
                "corridor_radius_meters": payload.corridor_radius_meters,
            },
        )
    )
    db.commit()
    db.refresh(zone)
    return serialize_zone(zone)


@router.post("/{zone_id}/refresh-road", response_model=DeliveryZoneResponse)
def refresh_road_corridor_zone(
    zone_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> DeliveryZoneResponse:
    """Re-check road availability from restaurant to a marked place and update its corridor."""
    zone = _get_zone_or_404(db, current_user.restaurant_id, zone_id)
    if (
        zone.zone_type != "ROAD_CORRIDOR"
        or zone.target_latitude is None
        or zone.target_longitude is None
    ):
        raise AppError(
            code="NOT_A_ROAD_CORRIDOR",
            message="Road refresh is only supported for marked road places.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    origin_lat, origin_lng = _resolve_restaurant_origin(db, current_user.restaurant_id)
    try:
        route = road_routing.fetch_driving_road(
            origin_lat,
            origin_lng,
            zone.target_latitude,
            zone.target_longitude,
        )
    except RoutingUnavailableError as exc:
        raise AppError(
            code="ROUTING_UNAVAILABLE",
            message=str(exc),
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        ) from exc

    if not route.road_available or not route.coordinates:
        zone.road_available = False
        zone.is_active = False
    else:
        radius = zone.corridor_radius_meters or 100
        boundary_geojson = build_road_corridor_polygon(
            db,
            route.coordinates,
            radius_meters=radius,
        )
        zone.boundary = geojson_to_wkt_polygon(boundary_geojson)
        zone.route_coordinates = route.coordinates
        zone.road_distance_meters = route.distance_meters
        zone.road_available = True

    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="DELIVERY_ROAD_REFRESHED",
            entity_type="delivery_zone",
            entity_id=str(zone.id),
            metadata_json={"road_available": zone.road_available},
        )
    )
    db.commit()
    db.refresh(zone)
    return serialize_zone(zone)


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
        zone_type="POLYGON",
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

    if zone.zone_type == "ROAD_CORRIDOR" and not zone.road_available and zone.is_active:
        raise AppError(
            code="NO_ROAD_AVAILABLE",
            message=(
                "Cannot activate a marked place without an available road "
                "connection. Refresh road first."
            ),
            status_code=status.HTTP_400_BAD_REQUEST,
        )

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
