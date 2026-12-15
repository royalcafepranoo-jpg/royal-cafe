"""Owner endpoints for managing categories, menu items, variants, add-ons, and image uploads."""

import uuid
from pathlib import Path
from uuid import UUID

from fastapi import APIRouter, Depends, File, UploadFile, status
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.api.deps import require_roles
from app.core.config import get_settings
from app.core.database import get_db
from app.core.exceptions import AppError
from app.models.audit import AuditLog
from app.models.enums import UserRole
from app.models.menu import Category, ItemAddon, ItemVariant, MenuItem
from app.models.mixins import utc_now
from app.models.user import User
from app.schemas.common import MessageResponse
from app.schemas.menu import (
    AvailabilityToggleRequest,
    CategoryCreate,
    CategoryResponse,
    CategoryUpdate,
    ImageUploadResponse,
    ItemAddonCreate,
    ItemAddonResponse,
    ItemAddonUpdate,
    ItemVariantCreate,
    ItemVariantResponse,
    ItemVariantUpdate,
    MenuItemCreate,
    MenuItemResponse,
    MenuItemUpdate,
)

router = APIRouter(prefix="/owner", tags=["Owner Menu"])

ALLOWED_IMAGE_TYPES: dict[str, str] = {
    "image/jpeg": ".jpg",
    "image/jpg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
}


def _matches_image_signature(content_type: str, data: bytes) -> bool:
    """Verify binary magic bytes match the declared JPEG, PNG, or WebP MIME type."""
    if content_type in {"image/jpeg", "image/jpg"}:
        return data.startswith(b"\xff\xd8\xff")
    if content_type == "image/png":
        return data.startswith(b"\x89PNG\r\n\x1a\n")
    if content_type == "image/webp":
        return len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP"
    return False


def _get_category_or_404(db: Session, restaurant_id: UUID, category_id: UUID) -> Category:
    category = db.scalar(
        select(Category).where(
            Category.id == category_id,
            Category.restaurant_id == restaurant_id,
            Category.deleted_at.is_(None),
        )
    )
    if category is None:
        raise AppError(
            code="CATEGORY_NOT_FOUND",
            message="Category was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    return category


def _get_item_or_404(db: Session, restaurant_id: UUID, item_id: UUID) -> MenuItem:
    item = db.scalar(
        select(MenuItem)
        .options(selectinload(MenuItem.variants), selectinload(MenuItem.addons))
        .where(
            MenuItem.id == item_id,
            MenuItem.restaurant_id == restaurant_id,
            MenuItem.deleted_at.is_(None),
        )
    )
    if item is None:
        raise AppError(
            code="MENU_ITEM_NOT_FOUND",
            message="Menu item was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    return item


@router.get("/categories", response_model=list[CategoryResponse])
def list_categories(
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> list[CategoryResponse]:
    rows = db.scalars(
        select(Category)
        .where(Category.restaurant_id == current_user.restaurant_id, Category.deleted_at.is_(None))
        .order_by(Category.sort_order.asc(), Category.name.asc())
    ).all()
    return [CategoryResponse.model_validate(c) for c in rows]


@router.post("/categories", response_model=CategoryResponse, status_code=status.HTTP_201_CREATED)
def create_category(
    payload: CategoryCreate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> CategoryResponse:
    category = Category(
        restaurant_id=current_user.restaurant_id,
        name=payload.name.strip(),
        description=payload.description,
        sort_order=payload.sort_order,
        is_active=payload.is_active,
    )
    db.add(category)
    db.flush()
    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="CATEGORY_CREATED",
            entity_type="category",
            entity_id=str(category.id),
            metadata_json={"name": category.name},
        )
    )
    db.commit()
    db.refresh(category)
    return CategoryResponse.model_validate(category)


@router.patch("/categories/{category_id}", response_model=CategoryResponse)
def update_category(
    category_id: UUID,
    payload: CategoryUpdate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> CategoryResponse:
    category = _get_category_or_404(db, current_user.restaurant_id, category_id)
    for field_name, value in payload.model_dump(exclude_unset=True).items():
        if field_name == "name" and isinstance(value, str):
            value = value.strip()
        setattr(category, field_name, value)
    db.commit()
    db.refresh(category)
    return CategoryResponse.model_validate(category)


@router.delete("/categories/{category_id}", response_model=MessageResponse)
def delete_category(
    category_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> MessageResponse:
    category = _get_category_or_404(db, current_user.restaurant_id, category_id)
    category.deleted_at = utc_now()
    category.is_active = False
    db.commit()
    return MessageResponse(message="Category deleted.")


@router.get("/menu-items", response_model=list[MenuItemResponse])
def list_menu_items(
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> list[MenuItemResponse]:
    items = db.scalars(
        select(MenuItem)
        .options(selectinload(MenuItem.variants), selectinload(MenuItem.addons))
        .where(MenuItem.restaurant_id == current_user.restaurant_id, MenuItem.deleted_at.is_(None))
        .order_by(MenuItem.sort_order.asc(), MenuItem.name.asc())
    ).all()
    return [MenuItemResponse.model_validate(item) for item in items]


@router.post("/menu-items", response_model=MenuItemResponse, status_code=status.HTTP_201_CREATED)
def create_menu_item(
    payload: MenuItemCreate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> MenuItemResponse:
    _get_category_or_404(db, current_user.restaurant_id, payload.category_id)
    item = MenuItem(
        restaurant_id=current_user.restaurant_id,
        category_id=payload.category_id,
        name=payload.name.strip(),
        description=payload.description,
        image_url=payload.image_url,
        base_price_paise=payload.base_price_paise,
        dietary_type=payload.dietary_type.value,
        is_available=payload.is_available,
        is_featured=payload.is_featured,
        sort_order=payload.sort_order,
    )
    db.add(item)
    db.flush()

    for variant in payload.variants:
        db.add(
            ItemVariant(
                restaurant_id=current_user.restaurant_id,
                menu_item_id=item.id,
                name=variant.name.strip(),
                price_delta_paise=variant.price_delta_paise,
                is_default=variant.is_default,
                is_available=variant.is_available,
            )
        )
    for addon in payload.addons:
        db.add(
            ItemAddon(
                restaurant_id=current_user.restaurant_id,
                menu_item_id=item.id,
                name=addon.name.strip(),
                price_paise=addon.price_paise,
                is_available=addon.is_available,
            )
        )

    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="MENU_ITEM_CREATED",
            entity_type="menu_item",
            entity_id=str(item.id),
            metadata_json={"name": item.name, "base_price_paise": item.base_price_paise},
        )
    )
    db.commit()
    loaded = _get_item_or_404(db, current_user.restaurant_id, item.id)
    return MenuItemResponse.model_validate(loaded)


@router.patch("/menu-items/{item_id}", response_model=MenuItemResponse)
def update_menu_item(
    item_id: UUID,
    payload: MenuItemUpdate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> MenuItemResponse:
    item = _get_item_or_404(db, current_user.restaurant_id, item_id)
    update_data = payload.model_dump(exclude_unset=True)
    if "category_id" in update_data:
        _get_category_or_404(db, current_user.restaurant_id, update_data["category_id"])
    for field_name, value in update_data.items():
        if field_name == "name" and isinstance(value, str):
            value = value.strip()
        if field_name == "dietary_type" and value is not None:
            value = value.value
        setattr(item, field_name, value)

    db.add(
        AuditLog(
            restaurant_id=current_user.restaurant_id,
            actor_user_id=current_user.id,
            actor_type=current_user.role,
            action="MENU_ITEM_UPDATED",
            entity_type="menu_item",
            entity_id=str(item.id),
            metadata_json={"updated_fields": sorted(update_data.keys())},
        )
    )
    db.commit()
    loaded = _get_item_or_404(db, current_user.restaurant_id, item.id)
    return MenuItemResponse.model_validate(loaded)


@router.patch("/menu-items/{item_id}/availability", response_model=MenuItemResponse)
def toggle_menu_item_availability(
    item_id: UUID,
    payload: AvailabilityToggleRequest,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER, UserRole.STAFF)),
    db: Session = Depends(get_db),
) -> MenuItemResponse:
    item = _get_item_or_404(db, current_user.restaurant_id, item_id)
    item.is_available = payload.is_available
    db.commit()
    loaded = _get_item_or_404(db, current_user.restaurant_id, item.id)
    return MenuItemResponse.model_validate(loaded)


@router.delete("/menu-items/{item_id}", response_model=MessageResponse)
def delete_menu_item(
    item_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> MessageResponse:
    item = _get_item_or_404(db, current_user.restaurant_id, item_id)
    item.deleted_at = utc_now()
    item.is_available = False
    db.commit()
    return MessageResponse(message="Menu item deleted.")


@router.post(
    "/menu-items/{item_id}/variants",
    response_model=ItemVariantResponse,
    status_code=status.HTTP_201_CREATED,
)
def add_item_variant(
    item_id: UUID,
    payload: ItemVariantCreate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> ItemVariantResponse:
    item = _get_item_or_404(db, current_user.restaurant_id, item_id)
    variant = ItemVariant(
        restaurant_id=current_user.restaurant_id,
        menu_item_id=item.id,
        name=payload.name.strip(),
        price_delta_paise=payload.price_delta_paise,
        is_default=payload.is_default,
        is_available=payload.is_available,
    )
    db.add(variant)
    db.commit()
    db.refresh(variant)
    return ItemVariantResponse.model_validate(variant)


@router.patch("/variants/{variant_id}", response_model=ItemVariantResponse)
def update_item_variant(
    variant_id: UUID,
    payload: ItemVariantUpdate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> ItemVariantResponse:
    variant = db.scalar(
        select(ItemVariant).where(
            ItemVariant.id == variant_id,
            ItemVariant.restaurant_id == current_user.restaurant_id,
        )
    )
    if variant is None:
        raise AppError(
            code="VARIANT_NOT_FOUND",
            message="Menu item variant was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    for field_name, value in payload.model_dump(exclude_unset=True).items():
        if field_name == "name" and isinstance(value, str):
            value = value.strip()
        setattr(variant, field_name, value)
    db.commit()
    db.refresh(variant)
    return ItemVariantResponse.model_validate(variant)


@router.delete("/variants/{variant_id}", response_model=MessageResponse)
def delete_item_variant(
    variant_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> MessageResponse:
    variant = db.scalar(
        select(ItemVariant).where(
            ItemVariant.id == variant_id,
            ItemVariant.restaurant_id == current_user.restaurant_id,
        )
    )
    if variant is None:
        raise AppError(
            code="VARIANT_NOT_FOUND",
            message="Menu item variant was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    db.delete(variant)
    db.commit()
    return MessageResponse(message="Variant deleted.")


@router.post(
    "/menu-items/{item_id}/addons",
    response_model=ItemAddonResponse,
    status_code=status.HTTP_201_CREATED,
)
def add_item_addon(
    item_id: UUID,
    payload: ItemAddonCreate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> ItemAddonResponse:
    item = _get_item_or_404(db, current_user.restaurant_id, item_id)
    addon = ItemAddon(
        restaurant_id=current_user.restaurant_id,
        menu_item_id=item.id,
        name=payload.name.strip(),
        price_paise=payload.price_paise,
        is_available=payload.is_available,
    )
    db.add(addon)
    db.commit()
    db.refresh(addon)
    return ItemAddonResponse.model_validate(addon)


@router.patch("/addons/{addon_id}", response_model=ItemAddonResponse)
def update_item_addon(
    addon_id: UUID,
    payload: ItemAddonUpdate,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> ItemAddonResponse:
    addon = db.scalar(
        select(ItemAddon).where(
            ItemAddon.id == addon_id,
            ItemAddon.restaurant_id == current_user.restaurant_id,
        )
    )
    if addon is None:
        raise AppError(
            code="ADDON_NOT_FOUND",
            message="Menu item add-on was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    for field_name, value in payload.model_dump(exclude_unset=True).items():
        if field_name == "name" and isinstance(value, str):
            value = value.strip()
        setattr(addon, field_name, value)
    db.commit()
    db.refresh(addon)
    return ItemAddonResponse.model_validate(addon)


@router.delete("/addons/{addon_id}", response_model=MessageResponse)
def delete_item_addon(
    addon_id: UUID,
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
    db: Session = Depends(get_db),
) -> MessageResponse:
    addon = db.scalar(
        select(ItemAddon).where(
            ItemAddon.id == addon_id,
            ItemAddon.restaurant_id == current_user.restaurant_id,
        )
    )
    if addon is None:
        raise AppError(
            code="ADDON_NOT_FOUND",
            message="Menu item add-on was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    db.delete(addon)
    db.commit()
    return MessageResponse(message="Add-on deleted.")


@router.post("/uploads/image", response_model=ImageUploadResponse)
async def upload_image(
    file: UploadFile = File(...),
    current_user: User = Depends(require_roles(UserRole.OWNER, UserRole.MANAGER)),
) -> ImageUploadResponse:
    """Upload a restaurant or food item image to local media storage."""
    settings = get_settings()
    content_type = (file.content_type or "").lower()
    extension = ALLOWED_IMAGE_TYPES.get(content_type)
    if extension is None:
        raise AppError(
            code="UNSUPPORTED_IMAGE_TYPE",
            message="Only JPEG, PNG, and WebP images are supported.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    data = await file.read()
    if not data:
        raise AppError(
            code="EMPTY_FILE",
            message="Uploaded file is empty.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    if not _matches_image_signature(content_type, data):
        raise AppError(
            code="INVALID_IMAGE_CONTENT",
            message="Uploaded file content does not match the declared image format.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )
    if len(data) > settings.max_upload_bytes:
        raise AppError(
            code="FILE_TOO_LARGE",
            message=f"Image exceeds maximum size of {settings.max_upload_bytes} bytes.",
            status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
        )

    rel_dir = Path(str(current_user.restaurant_id))
    target_dir = Path(settings.upload_dir) / rel_dir
    target_dir.mkdir(parents=True, exist_ok=True)
    filename = f"{uuid.uuid4().hex}{extension}"
    (target_dir / filename).write_bytes(data)

    return ImageUploadResponse(
        url=f"/uploads/{current_user.restaurant_id}/{filename}",
        filename=filename,
        content_type=content_type,
        size_bytes=len(data),
    )
