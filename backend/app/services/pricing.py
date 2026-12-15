"""Server-side pricing, availability validation, and tax computation."""

from dataclasses import dataclass
from uuid import UUID

from fastapi import status
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.core.exceptions import AppError
from app.models.menu import Category, ItemAddon, ItemVariant, MenuItem
from app.models.restaurant import Restaurant
from app.schemas.order import (
    CartLineInput,
    CartQuoteResponse,
    QuotedAddonSchema,
    QuotedLineSchema,
)


@dataclass(slots=True)
class PricedLineItem:
    menu_item: MenuItem
    variant: ItemVariant | None
    addons: list[ItemAddon]
    quantity: int
    unit_price_paise: int
    addons_snapshot: list[dict[str, object]]
    line_total_paise: int
    special_instructions: str | None


@dataclass(slots=True)
class PricedOrderComputation:
    lines: list[PricedLineItem]
    subtotal_paise: int
    tax_label: str
    tax_rate_bps: int
    tax_paise: int
    delivery_fee_paise: int
    discount_paise: int
    total_paise: int
    delivery_zone_id: UUID | None = None
    delivery_zone_name: str | None = None


def compute_order_pricing(
    db: Session,
    restaurant: Restaurant,
    line_inputs: list[CartLineInput],
    *,
    delivery_fee_paise: int = 0,
    delivery_zone_id: UUID | None = None,
    delivery_zone_name: str | None = None,
) -> PricedOrderComputation:
    """Validate menu items/variants/addons from PostgreSQL and compute exact totals in paise."""
    if not line_inputs:
        raise AppError(
            code="EMPTY_CART",
            message="Cart must contain at least one item.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    item_ids = list({item.menu_item_id for item in line_inputs})
    db_items = db.scalars(
        select(MenuItem)
        .join(Category, MenuItem.category_id == Category.id)
        .options(selectinload(MenuItem.variants), selectinload(MenuItem.addons))
        .where(
            MenuItem.id.in_(item_ids),
            MenuItem.restaurant_id == restaurant.id,
            MenuItem.deleted_at.is_(None),
            Category.deleted_at.is_(None),
            Category.is_active.is_(True),
        )
    ).all()
    items_by_id = {item.id: item for item in db_items}

    priced_lines: list[PricedLineItem] = []
    subtotal_paise = 0

    for line in line_inputs:
        menu_item = items_by_id.get(line.menu_item_id)
        if menu_item is None:
            raise AppError(
                code="MENU_ITEM_NOT_FOUND",
                message="One or more selected menu items could not be found.",
                status_code=status.HTTP_404_NOT_FOUND,
                details={"menu_item_id": str(line.menu_item_id)},
            )
        if not menu_item.is_available:
            raise AppError(
                code="MENU_ITEM_UNAVAILABLE",
                message=f"'{menu_item.name}' is currently unavailable.",
                status_code=status.HTTP_409_CONFLICT,
                details={"menu_item_id": str(menu_item.id), "item_name": menu_item.name},
            )

        selected_variant: ItemVariant | None = None
        unit_price_paise = menu_item.base_price_paise
        if line.variant_id is not None:
            variant_map = {v.id: v for v in menu_item.variants}
            selected_variant = variant_map.get(line.variant_id)
            if selected_variant is None or not selected_variant.is_available:
                raise AppError(
                    code="VARIANT_UNAVAILABLE",
                    message=f"Selected variation for '{menu_item.name}' is unavailable.",
                    status_code=status.HTTP_409_CONFLICT,
                    details={"variant_id": str(line.variant_id)},
                )
            unit_price_paise = max(
                0, menu_item.base_price_paise + selected_variant.price_delta_paise
            )

        addon_map = {a.id: a for a in menu_item.addons}
        selected_addons: list[ItemAddon] = []
        addons_unit_total = 0
        addons_snapshot: list[dict[str, object]] = []
        for addon_id in dict.fromkeys(line.addon_ids):
            addon = addon_map.get(addon_id)
            if addon is None or not addon.is_available:
                raise AppError(
                    code="ADDON_UNAVAILABLE",
                    message=f"Selected add-on for '{menu_item.name}' is unavailable.",
                    status_code=status.HTTP_409_CONFLICT,
                    details={"addon_id": str(addon_id)},
                )
            selected_addons.append(addon)
            addons_unit_total += addon.price_paise
            addons_snapshot.append(
                {
                    "id": str(addon.id),
                    "name": addon.name,
                    "price_paise": addon.price_paise,
                }
            )

        line_total_paise = (unit_price_paise + addons_unit_total) * line.quantity
        subtotal_paise += line_total_paise

        priced_lines.append(
            PricedLineItem(
                menu_item=menu_item,
                variant=selected_variant,
                addons=selected_addons,
                quantity=line.quantity,
                unit_price_paise=unit_price_paise,
                addons_snapshot=addons_snapshot,
                line_total_paise=line_total_paise,
                special_instructions=line.special_instructions,
            )
        )

    tax_cfg = restaurant.tax_config or {}
    tax_enabled = bool(tax_cfg.get("tax_enabled", False))
    tax_rate_bps = int(tax_cfg.get("tax_rate_bps", 0)) if tax_enabled else 0
    tax_label = str(tax_cfg.get("tax_label", "Tax"))
    tax_paise = (subtotal_paise * tax_rate_bps + 5000) // 10000 if tax_rate_bps > 0 else 0

    discount_paise = 0
    total_paise = max(0, subtotal_paise + tax_paise + delivery_fee_paise - discount_paise)

    return PricedOrderComputation(
        lines=priced_lines,
        subtotal_paise=subtotal_paise,
        tax_label=tax_label,
        tax_rate_bps=tax_rate_bps,
        tax_paise=tax_paise,
        delivery_fee_paise=delivery_fee_paise,
        discount_paise=discount_paise,
        total_paise=total_paise,
        delivery_zone_id=delivery_zone_id,
        delivery_zone_name=delivery_zone_name,
    )


def to_quote_response(computation: PricedOrderComputation) -> CartQuoteResponse:
    """Convert internal pricing computation into public CartQuoteResponse."""
    return CartQuoteResponse(
        items=[
            QuotedLineSchema(
                menu_item_id=line.menu_item.id,
                item_name=line.menu_item.name,
                variant_id=line.variant.id if line.variant else None,
                variant_name=line.variant.name if line.variant else None,
                unit_price_paise=line.unit_price_paise,
                addons=[
                    QuotedAddonSchema(
                        id=UUID(str(a["id"])),
                        name=str(a["name"]),
                        price_paise=int(a["price_paise"]),
                    )
                    for a in line.addons_snapshot
                ],
                quantity=line.quantity,
                line_total_paise=line.line_total_paise,
                special_instructions=line.special_instructions,
            )
            for line in computation.lines
        ],
        subtotal_paise=computation.subtotal_paise,
        tax_label=computation.tax_label,
        tax_rate_bps=computation.tax_rate_bps,
        tax_paise=computation.tax_paise,
        delivery_fee_paise=computation.delivery_fee_paise,
        discount_paise=computation.discount_paise,
        total_paise=computation.total_paise,
        delivery_zone_id=computation.delivery_zone_id,
        delivery_zone_name=computation.delivery_zone_name,
    )
