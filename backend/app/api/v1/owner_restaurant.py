"""Owner endpoints for configuring restaurant profile, branding, hours, taxes, and channels."""

from fastapi import APIRouter, Depends, status
from geoalchemy2.elements import WKTElement
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import require_roles
from app.api.v1.public_restaurant import serialize_restaurant
from app.core.database import get_db
from app.core.exceptions import AppError
from app.models.audit import AuditLog
from app.models.enums import UserRole
from app.models.restaurant import Restaurant
from app.models.user import User
from app.schemas.restaurant import OwnerRestaurantUpdate, PublicRestaurantResponse

router = APIRouter(prefix="/owner/restaurant", tags=["Owner Restaurant"])


def _get_owner_restaurant(db: Session, user: User) -> Restaurant:
    restaurant = db.scalar(select(Restaurant).where(Restaurant.id == user.restaurant_id))
    if restaurant is None:
        raise AppError(
            code="RESTAURANT_NOT_FOUND",
            message="Restaurant profile was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    return restaurant


@router.get("", response_model=PublicRestaurantResponse)
def get_owner_restaurant(
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> PublicRestaurantResponse:
    """Return full restaurant configuration for the authenticated owner/staff user."""
    restaurant = _get_owner_restaurant(db, current_user)
    return serialize_restaurant(restaurant)


@router.patch("", response_model=PublicRestaurantResponse)
def update_owner_restaurant(
    payload: OwnerRestaurantUpdate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> PublicRestaurantResponse:
    """Update restaurant profile, branding, hours, tax settings, channels, or location."""
    restaurant = _get_owner_restaurant(db, current_user)
    update_data = payload.model_dump(exclude_unset=True)

    lat = update_data.pop("latitude", None)
    lng = update_data.pop("longitude", None)
    if (lat is not None) != (lng is not None):
        raise AppError(
            code="INVALID_COORDINATES",
            message="Both latitude and longitude must be provided together.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    if lat is not None and lng is not None:
        restaurant.location = WKTElement(f"POINT({lng} {lat})", srid=4326)

    if "theme_config" in update_data and hasattr(update_data["theme_config"], "model_dump"):
        update_data["theme_config"] = update_data["theme_config"].model_dump()
    if "tax_config" in update_data and hasattr(update_data["tax_config"], "model_dump"):
        update_data["tax_config"] = update_data["tax_config"].model_dump()

    for field_name, value in update_data.items():
        setattr(restaurant, field_name, value)

    db.add(
        AuditLog(
            restaurant_id=restaurant.id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="RESTAURANT_CONFIG_UPDATED",
            entity_type="restaurant",
            entity_id=str(restaurant.id),
            metadata_json={"updated_fields": sorted(update_data.keys())},
        )
    )
    db.commit()
    db.refresh(restaurant)
    return serialize_restaurant(restaurant)
