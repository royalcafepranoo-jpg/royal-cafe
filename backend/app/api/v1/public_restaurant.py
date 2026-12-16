"""Public customer endpoints for restaurant branding, hours, and menu browsing."""

from uuid import UUID

from fastapi import APIRouter, Depends, Query, status
from geoalchemy2.elements import WKBElement, WKTElement
from geoalchemy2.shape import to_shape
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.api.deps import get_active_restaurant
from app.api.v1.owner_delivery import serialize_zone
from app.core.config import get_settings
from app.core.database import get_db
from app.core.exceptions import AppError
from app.models.delivery import DeliveryZone
from app.models.enums import DietaryType
from app.models.menu import Category, MenuItem
from app.models.mixins import utc_now
from app.models.restaurant import Restaurant
from app.models.table import QRCode, RestaurantTable
from app.schemas.delivery import (
    DeliveryCheckRequest,
    DeliveryCheckResponse,
    DeliveryZoneResponse,
)
from app.schemas.menu import CategoryResponse, MenuItemResponse, PublicMenuResponse
from app.schemas.restaurant import MapPublicConfig, PublicRestaurantResponse
from app.schemas.table import PublicQRResolutionResponse
from app.services import road_routing
from app.services.geospatial import find_matching_delivery_zone_with_reason

router = APIRouter(prefix="/public", tags=["Public Customer"])


def extract_lat_lng(point_value: object) -> tuple[float | None, float | None]:
    """Safely extract (lat, lng) from a PostGIS Geography/Geometry or WKT string."""
    if point_value is None:
        return None, None
    try:
        if isinstance(point_value, WKBElement | WKTElement):
            geom = to_shape(point_value)
            return float(geom.y), float(geom.x)
        if isinstance(point_value, str) and point_value.upper().startswith("POINT"):
            coords = point_value[point_value.find("(") + 1 : point_value.find(")")].split()
            return float(coords[1]), float(coords[0])
    except Exception:
        return None, None
    return None, None


def serialize_restaurant(restaurant: Restaurant) -> PublicRestaurantResponse:
    """Serialize Restaurant ORM model into public/owner configuration response."""
    settings = get_settings()
    lat, lng = extract_lat_lng(restaurant.location)
    return PublicRestaurantResponse(
        id=restaurant.id,
        slug=restaurant.slug,
        name=restaurant.name,
        description=restaurant.description,
        logo_url=restaurant.logo_url,
        banner_url=restaurant.banner_url,
        phone=restaurant.phone,
        email=restaurant.email,
        address_line=restaurant.address_line,
        latitude=lat,
        longitude=lng,
        opening_hours=restaurant.opening_hours or {},
        theme_config=restaurant.theme_config or {},
        tax_config=restaurant.tax_config or {},
        delivery_enabled=restaurant.delivery_enabled,
        takeaway_enabled=restaurant.takeaway_enabled,
        dine_in_enabled=restaurant.dine_in_enabled,
        cod_enabled=restaurant.cod_enabled,
        online_payment_enabled=restaurant.online_payment_enabled,
        is_accepting_orders=restaurant.is_accepting_orders,
        map_config=MapPublicConfig(
            provider=settings.map_provider,
            public_api_key=settings.map_public_api_key,
        ),
    )


@router.get("/restaurant", response_model=PublicRestaurantResponse)
def get_public_restaurant(
    restaurant: Restaurant = Depends(get_active_restaurant),
) -> PublicRestaurantResponse:
    """Return restaurant details, opening hours, theme, tax config, and channel availability."""
    return serialize_restaurant(restaurant)


@router.get("/menu", response_model=PublicMenuResponse)
def get_public_menu(
    category_id: UUID | None = Query(default=None),
    search: str | None = Query(default=None, max_length=100),
    dietary: DietaryType | None = Query(default=None),
    featured: bool | None = Query(default=None),
    restaurant: Restaurant = Depends(get_active_restaurant),
    db: Session = Depends(get_db),
) -> PublicMenuResponse:
    """Return active categories and menu items with optional filtering."""
    categories = db.scalars(
        select(Category)
        .where(
            Category.restaurant_id == restaurant.id,
            Category.deleted_at.is_(None),
            Category.is_active.is_(True),
        )
        .order_by(Category.sort_order.asc(), Category.name.asc())
    ).all()

    active_category_ids = {c.id for c in categories}
    stmt = (
        select(MenuItem)
        .options(selectinload(MenuItem.variants), selectinload(MenuItem.addons))
        .where(
            MenuItem.restaurant_id == restaurant.id,
            MenuItem.deleted_at.is_(None),
            MenuItem.category_id.in_(active_category_ids) if active_category_ids else False,
        )
        .order_by(MenuItem.sort_order.asc(), MenuItem.name.asc())
    )

    if category_id is not None:
        stmt = stmt.where(MenuItem.category_id == category_id)
    if dietary is not None:
        stmt = stmt.where(MenuItem.dietary_type == dietary.value)
    if featured is not None:
        stmt = stmt.where(MenuItem.is_featured.is_(featured))
    if search and search.strip():
        pattern = f"%{search.strip()}%"
        stmt = stmt.where(MenuItem.name.ilike(pattern) | MenuItem.description.ilike(pattern))

    items = db.scalars(stmt).all()
    return PublicMenuResponse(
        categories=[CategoryResponse.model_validate(c) for c in categories],
        items=[MenuItemResponse.model_validate(item) for item in items],
    )


@router.get("/menu/{item_id}", response_model=MenuItemResponse)
def get_public_menu_item(
    item_id: UUID,
    restaurant: Restaurant = Depends(get_active_restaurant),
    db: Session = Depends(get_db),
) -> MenuItemResponse:
    """Return detailed configuration for a single active menu item."""
    item = db.scalar(
        select(MenuItem)
        .join(Category, MenuItem.category_id == Category.id)
        .options(selectinload(MenuItem.variants), selectinload(MenuItem.addons))
        .where(
            MenuItem.id == item_id,
            MenuItem.restaurant_id == restaurant.id,
            MenuItem.deleted_at.is_(None),
            Category.deleted_at.is_(None),
            Category.is_active.is_(True),
        )
    )
    if item is None:
        raise AppError(
            code="MENU_ITEM_NOT_FOUND",
            message="Menu item was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    return MenuItemResponse.model_validate(item)


@router.get("/qr/{token}", response_model=PublicQRResolutionResponse)
def resolve_qr_token(
    token: str,
    db: Session = Depends(get_db),
) -> PublicQRResolutionResponse:
    """Resolve an unguessable table QR token to restaurant identity and table number."""
    qr = db.scalar(select(QRCode).where(QRCode.token == token.strip()))
    if qr is None or not qr.is_active:
        raise AppError(
            code="INVALID_QR_TOKEN",
            message="This QR code is invalid or has been disabled by the restaurant.",
            status_code=status.HTTP_404_NOT_FOUND,
        )

    table = db.scalar(
        select(RestaurantTable).where(
            RestaurantTable.id == qr.table_id,
            RestaurantTable.deleted_at.is_(None),
        )
    )
    if table is None or not table.is_active:
        raise AppError(
            code="TABLE_DISABLED",
            message="This table is currently not active for QR ordering.",
            status_code=status.HTTP_410_GONE,
        )

    restaurant = db.scalar(select(Restaurant).where(Restaurant.id == qr.restaurant_id))
    if restaurant is None:
        raise AppError(
            code="RESTAURANT_NOT_FOUND",
            message="Restaurant profile was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    if not restaurant.dine_in_enabled:
        raise AppError(
            code="DINE_IN_DISABLED",
            message="Dine-in ordering is currently paused.",
            status_code=status.HTTP_409_CONFLICT,
        )

    qr.last_scanned_at = utc_now()
    db.commit()

    return PublicQRResolutionResponse(
        restaurant=serialize_restaurant(restaurant),
        table_id=table.id,
        table_number=table.table_number,
        table_label=table.label,
        qr_token=qr.token,
    )


@router.get("/delivery/zones", response_model=list[DeliveryZoneResponse])
def list_public_delivery_zones(
    restaurant: Restaurant = Depends(get_active_restaurant),
    db: Session = Depends(get_db),
) -> list[DeliveryZoneResponse]:
    """Return active delivery boundaries and road corridors for customer map display."""
    if not restaurant.delivery_enabled:
        return []
    zones = db.scalars(
        select(DeliveryZone).where(
            DeliveryZone.restaurant_id == restaurant.id,
            DeliveryZone.deleted_at.is_(None),
            DeliveryZone.is_active.is_(True),
            DeliveryZone.road_available.is_(True),
        )
    ).all()
    return [serialize_zone(z) for z in zones]


@router.post("/delivery/check", response_model=DeliveryCheckResponse)
def check_delivery_eligibility(
    payload: DeliveryCheckRequest,
    restaurant: Restaurant = Depends(get_active_restaurant),
    db: Session = Depends(get_db),
) -> DeliveryCheckResponse:
    """Validate whether coordinates fall inside an active road corridor or delivery polygon."""
    if not restaurant.delivery_enabled:
        return DeliveryCheckResponse(
            eligible=False,
            reason="Home delivery is currently disabled by the restaurant.",
        )

    zone, failure_reason = find_matching_delivery_zone_with_reason(
        db,
        restaurant.id,
        payload.latitude,
        payload.longitude,
        restaurant_location=restaurant.location,
        verify_road=True,
    )
    if zone is None:
        return DeliveryCheckResponse(
            eligible=False,
            road_verified=False,
            reason=failure_reason or "Selected location is outside our active delivery area.",
        )

    resolved_place = road_routing.resolve_place_name_at_coords(
        payload.latitude, payload.longitude
    )
    return DeliveryCheckResponse(
        eligible=True,
        zone_id=zone.id,
        zone_name=zone.name,
        delivery_place=resolved_place or zone.name,
        delivery_fee_paise=zone.delivery_fee_paise,
        min_order_paise=zone.min_order_paise,
        estimated_delivery_minutes=zone.estimated_delivery_minutes,
        road_verified=True if zone.zone_type == "ROAD_CORRIDOR" else None,
        road_distance_meters=zone.road_distance_meters,
        reason=None,
    )
