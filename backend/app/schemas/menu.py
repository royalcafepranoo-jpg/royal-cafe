"""Menu category, item, variant, and add-on schemas."""

from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.models.enums import DietaryType


class ItemVariantBase(BaseModel):
    name: str = Field(min_length=1, max_length=80)
    price_delta_paise: int = Field(default=0, ge=-1000000, le=10000000)
    is_default: bool = False
    is_available: bool = True


class ItemVariantCreate(ItemVariantBase):
    pass


class ItemVariantUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=80)
    price_delta_paise: int | None = Field(default=None, ge=-1000000, le=10000000)
    is_default: bool | None = None
    is_available: bool | None = None


class ItemVariantResponse(ItemVariantBase):
    model_config = ConfigDict(from_attributes=True)
    id: UUID


class ItemAddonBase(BaseModel):
    name: str = Field(min_length=1, max_length=80)
    price_paise: int = Field(ge=0, le=10000000)
    is_available: bool = True


class ItemAddonCreate(ItemAddonBase):
    pass


class ItemAddonUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=80)
    price_paise: int | None = Field(default=None, ge=0, le=10000000)
    is_available: bool | None = None


class ItemAddonResponse(ItemAddonBase):
    model_config = ConfigDict(from_attributes=True)
    id: UUID


class CategoryBase(BaseModel):
    name: str = Field(min_length=1, max_length=100)
    description: str | None = Field(default=None, max_length=1000)
    sort_order: int = Field(default=0, ge=0, le=10000)
    is_active: bool = True


class CategoryCreate(CategoryBase):
    pass


class CategoryUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=100)
    description: str | None = Field(default=None, max_length=1000)
    sort_order: int | None = Field(default=None, ge=0, le=10000)
    is_active: bool | None = None


class CategoryResponse(CategoryBase):
    model_config = ConfigDict(from_attributes=True)
    id: UUID


class MenuItemCreate(BaseModel):
    category_id: UUID
    name: str = Field(min_length=1, max_length=140)
    description: str | None = Field(default=None, max_length=2000)
    image_url: str | None = Field(default=None, max_length=500)
    base_price_paise: int = Field(ge=0, le=100000000)
    dietary_type: DietaryType = DietaryType.NONE
    is_available: bool = True
    is_featured: bool = False
    sort_order: int = Field(default=0, ge=0, le=10000)
    variants: list[ItemVariantCreate] = []
    addons: list[ItemAddonCreate] = []


class MenuItemUpdate(BaseModel):
    category_id: UUID | None = None
    name: str | None = Field(default=None, min_length=1, max_length=140)
    description: str | None = Field(default=None, max_length=2000)
    image_url: str | None = Field(default=None, max_length=500)
    base_price_paise: int | None = Field(default=None, ge=0, le=100000000)
    dietary_type: DietaryType | None = None
    is_available: bool | None = None
    is_featured: bool | None = None
    sort_order: int | None = Field(default=None, ge=0, le=10000)


class AvailabilityToggleRequest(BaseModel):
    is_available: bool


class MenuItemResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    category_id: UUID
    name: str
    description: str | None = None
    image_url: str | None = None
    base_price_paise: int
    dietary_type: str
    is_available: bool
    is_featured: bool
    sort_order: int
    variants: list[ItemVariantResponse] = []
    addons: list[ItemAddonResponse] = []


class PublicMenuResponse(BaseModel):
    categories: list[CategoryResponse]
    items: list[MenuItemResponse]


class ImageUploadResponse(BaseModel):
    url: str
    filename: str
    content_type: str
    size_bytes: int
