"use client";

import { Minus, Plus, X } from "lucide-react";
import { useEffect, useMemo, useState } from "react";

import { DietaryMark } from "@/components/DietaryMark";
import { DishImage } from "@/components/DishImage";
import { useStore } from "@/context/StoreContext";
import { formatINR } from "@/lib/format";
import type { CartAddonSelection, MenuItem } from "@/types/api";

interface ItemDetailSheetProps {
  item: MenuItem | null;
  onClose: () => void;
}

export function ItemDetailSheet({ item, onClose }: ItemDetailSheetProps) {
  const { addToCart } = useStore();

  const availableVariants = useMemo(
    () => (item?.variants ?? []).filter((v) => v.is_available),
    [item],
  );
  const availableAddons = useMemo(
    () => (item?.addons ?? []).filter((a) => a.is_available),
    [item],
  );

  const [selectedVariantId, setSelectedVariantId] = useState<string | null>(null);
  const [selectedAddonIds, setSelectedAddonIds] = useState<string[]>([]);
  const [quantity, setQuantity] = useState(1);
  const [specialInstructions, setSpecialInstructions] = useState("");

  useEffect(() => {
    if (!item) return;
    const defaultVariant =
      availableVariants.find((v) => v.is_default) ?? availableVariants[0] ?? null;
    setSelectedVariantId(defaultVariant ? defaultVariant.id : null);
    setSelectedAddonIds([]);
    setQuantity(1);
    setSpecialInstructions("");
  }, [item, availableVariants]);

  if (!item) return null;

  const activeVariant = availableVariants.find((v) => v.id === selectedVariantId) ?? null;
  const unitPricePaise = Math.max(
    0,
    item.base_price_paise + (activeVariant ? activeVariant.price_delta_paise : 0),
  );
  const selectedAddons: CartAddonSelection[] = availableAddons
    .filter((a) => selectedAddonIds.includes(a.id))
    .map((a) => ({ id: a.id, name: a.name, price_paise: a.price_paise }));

  const addonsTotalPaise = selectedAddons.reduce((sum, a) => sum + a.price_paise, 0);
  const totalPaise = (unitPricePaise + addonsTotalPaise) * quantity;

  const toggleAddon = (id: string) => {
    setSelectedAddonIds((prev) =>
      prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id],
    );
  };

  const handleAdd = () => {
    if (!item.is_available) return;
    addToCart({
      item,
      variantId: activeVariant?.id ?? null,
      variantName: activeVariant?.name ?? null,
      unitPricePaise,
      addons: selectedAddons,
      quantity,
      specialInstructions,
    });
    onClose();
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-brand-primary/60 backdrop-blur-sm sm:items-center sm:p-4"
      role="dialog"
      aria-modal="true"
      aria-labelledby="item-detail-title"
    >
      <div className="max-h-[92vh] w-full overflow-y-auto rounded-t-3xl bg-white shadow-lift sm:max-w-lg sm:rounded-3xl">
        <div className="relative aspect-[4/3] w-full overflow-hidden bg-[#F3ECDD]">
          <DishImage name={item.name} imageUrl={item.image_url} priority />
          <button
            type="button"
            onClick={onClose}
            aria-label="Close dish details"
            className="absolute right-3 top-3 inline-flex h-10 w-10 items-center justify-center rounded-full bg-white/95 text-brand-ink shadow-sm hover:bg-white"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="space-y-5 p-5">
          <div>
            <div className="flex items-center gap-2">
              <DietaryMark type={item.dietary_type} />
              <h2
                id="item-detail-title"
                className="font-display text-2xl font-bold text-brand-ink"
              >
                {item.name}
              </h2>
            </div>
            <p className="tabular-price mt-1 text-base font-semibold text-brand-ink">
              {formatINR(unitPricePaise)}
            </p>
            {item.description && (
              <p className="mt-2 text-sm leading-relaxed text-brand-muted">{item.description}</p>
            )}
          </div>

          {availableVariants.length > 0 && (
            <fieldset className="space-y-2 border-t border-brand-border pt-4">
              <legend className="text-sm font-semibold text-brand-ink">Select Portion</legend>
              <div className="space-y-2">
                {availableVariants.map((variant) => {
                  const price = Math.max(0, item.base_price_paise + variant.price_delta_paise);
                  const checked = variant.id === selectedVariantId;
                  return (
                    <label
                      key={variant.id}
                      className={`flex min-h-[44px] cursor-pointer items-center justify-between rounded-lg border px-3 py-2 text-sm ${
                        checked
                          ? "border-brand-accent bg-amber-50/50 font-medium"
                          : "border-brand-border hover:border-brand-muted"
                      }`}
                    >
                      <span className="flex items-center gap-2.5">
                        <input
                          type="radio"
                          name="variant"
                          checked={checked}
                          onChange={() => setSelectedVariantId(variant.id)}
                          className="h-4 w-4 accent-[#B45309]"
                        />
                        {variant.name}
                      </span>
                      <span className="tabular-price font-medium text-brand-ink">
                        {formatINR(price)}
                      </span>
                    </label>
                  );
                })}
              </div>
            </fieldset>
          )}

          {availableAddons.length > 0 && (
            <fieldset className="space-y-2 border-t border-brand-border pt-4">
              <legend className="text-sm font-semibold text-brand-ink">Optional Add-ons</legend>
              <div className="space-y-2">
                {availableAddons.map((addon) => {
                  const checked = selectedAddonIds.includes(addon.id);
                  return (
                    <label
                      key={addon.id}
                      className={`flex min-h-[44px] cursor-pointer items-center justify-between rounded-lg border px-3 py-2 text-sm ${
                        checked
                          ? "border-brand-accent bg-amber-50/50 font-medium"
                          : "border-brand-border hover:border-brand-muted"
                      }`}
                    >
                      <span className="flex items-center gap-2.5">
                        <input
                          type="checkbox"
                          checked={checked}
                          onChange={() => toggleAddon(addon.id)}
                          className="h-4 w-4 rounded accent-[#B45309]"
                        />
                        {addon.name}
                      </span>
                      <span className="tabular-price text-brand-ink">
                        +{formatINR(addon.price_paise)}
                      </span>
                    </label>
                  );
                })}
              </div>
            </fieldset>
          )}

          <div className="border-t border-brand-border pt-4">
            <label
              htmlFor="dish-special-instructions"
              className="block text-sm font-semibold text-brand-ink"
            >
              Special instructions
            </label>
            <input
              id="dish-special-instructions"
              type="text"
              maxLength={500}
              value={specialInstructions}
              onChange={(e) => setSpecialInstructions(e.target.value)}
              placeholder="E.g. less spicy, no onions, extra crispy"
              className="mt-1.5 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm text-brand-ink placeholder:text-brand-muted/70"
            />
          </div>

          <div className="flex items-center gap-3 border-t border-brand-border pt-4">
            <div className="flex min-h-[48px] items-center rounded-lg border border-brand-border bg-brand-surface px-1">
              <button
                type="button"
                onClick={() => setQuantity((q) => Math.max(1, q - 1))}
                aria-label="Decrease quantity"
                className="inline-flex h-10 w-10 items-center justify-center text-brand-ink hover:bg-black/5 rounded-md"
              >
                <Minus className="h-4 w-4" />
              </button>
              <span className="tabular-price w-8 text-center text-sm font-semibold">
                {quantity}
              </span>
              <button
                type="button"
                onClick={() => setQuantity((q) => Math.min(50, q + 1))}
                aria-label="Increase quantity"
                className="inline-flex h-10 w-10 items-center justify-center text-brand-ink hover:bg-black/5 rounded-md"
              >
                <Plus className="h-4 w-4" />
              </button>
            </div>

            <button
              type="button"
              disabled={!item.is_available}
              onClick={handleAdd}
              className="min-h-[48px] flex-1 rounded-full bg-brand-accent px-4 py-3 text-sm font-semibold text-white transition-colors hover:bg-brand-accent-hover disabled:cursor-not-allowed disabled:bg-stone-300 disabled:text-stone-600"
            >
              {item.is_available ? (
                <span className="tabular-price">Add to Cart · {formatINR(totalPaise)}</span>
              ) : (
                "Currently Sold Out"
              )}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
