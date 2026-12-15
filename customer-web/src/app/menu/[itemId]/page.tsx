"use client";

import { ArrowLeft, Minus, Plus } from "lucide-react";
import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useEffect, useMemo, useState } from "react";

import { DietaryMark } from "@/components/DietaryMark";
import { DishImage } from "@/components/DishImage";
import { useStore } from "@/context/StoreContext";
import { fetchMenuItem } from "@/lib/api";
import { formatINR } from "@/lib/format";
import type { CartAddonSelection, MenuItem } from "@/types/api";

export default function MenuItemDetailPage() {
  const params = useParams<{ itemId: string }>();
  const router = useRouter();
  const { addToCart } = useStore();

  const [item, setItem] = useState<MenuItem | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [selectedVariantId, setSelectedVariantId] = useState<string | null>(null);
  const [selectedAddonIds, setSelectedAddonIds] = useState<string[]>([]);
  const [quantity, setQuantity] = useState(1);
  const [specialInstructions, setSpecialInstructions] = useState("");

  useEffect(() => {
    if (!params?.itemId) return;
    setLoading(true);
    fetchMenuItem(params.itemId)
      .then((res) => {
        setItem(res);
        const variants = res.variants.filter((v) => v.is_available);
        const def = variants.find((v) => v.is_default) ?? variants[0] ?? null;
        setSelectedVariantId(def ? def.id : null);
      })
      .catch((err) => {
        setError(err instanceof Error ? err.message : "Dish not found.");
      })
      .finally(() => setLoading(false));
  }, [params?.itemId]);

  const availableVariants = useMemo(
    () => (item?.variants ?? []).filter((v) => v.is_available),
    [item],
  );
  const availableAddons = useMemo(
    () => (item?.addons ?? []).filter((a) => a.is_available),
    [item],
  );

  if (loading) {
    return (
      <div className="mx-auto max-w-2xl px-4 py-8">
        <div className="h-80 animate-pulse rounded-2xl bg-stone-200" />
      </div>
    );
  }

  if (error || !item) {
    return (
      <div className="mx-auto max-w-xl px-4 py-12 text-center">
        <p className="font-display text-lg font-semibold text-brand-ink">{error ?? "Dish unavailable"}</p>
        <Link
          href="/menu"
          className="mt-4 inline-flex min-h-[44px] items-center rounded-full bg-brand-accent px-4 py-2 text-sm font-semibold text-white"
        >
          Back to Menu
        </Link>
      </div>
    );
  }

  const activeVariant = availableVariants.find((v) => v.id === selectedVariantId) ?? null;
  const unitPricePaise = Math.max(
    0,
    item.base_price_paise + (activeVariant ? activeVariant.price_delta_paise : 0),
  );
  const selectedAddons: CartAddonSelection[] = availableAddons
    .filter((a) => selectedAddonIds.includes(a.id))
    .map((a) => ({ id: a.id, name: a.name, price_paise: a.price_paise }));
  const totalPaise =
    (unitPricePaise + selectedAddons.reduce((s, a) => s + a.price_paise, 0)) * quantity;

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
    router.push("/menu");
  };

  return (
    <div className="mx-auto max-w-2xl space-y-6 px-4 py-6 sm:px-6">
      <Link
        href="/menu"
        className="inline-flex min-h-[40px] items-center gap-1.5 text-sm font-medium text-brand-muted hover:text-brand-ink"
      >
        <ArrowLeft className="h-4 w-4" aria-hidden="true" />
        Back to Menu
      </Link>

      <div className="overflow-hidden rounded-3xl border border-brand-border bg-white shadow-soft">
        <div className="aspect-[16/10] w-full overflow-hidden bg-[#F3ECDD]">
          <DishImage name={item.name} imageUrl={item.image_url} priority />
        </div>

        <div className="space-y-5 p-6">
          <div>
            <div className="flex items-center gap-2">
              <DietaryMark type={item.dietary_type} />
              <h1 className="font-display text-2xl font-bold text-brand-ink">{item.name}</h1>
            </div>
            <p className="tabular-price mt-1 text-lg font-semibold text-brand-ink">
              {formatINR(unitPricePaise)}
            </p>
            {item.description && (
              <p className="mt-2 text-sm leading-relaxed text-brand-muted">{item.description}</p>
            )}
          </div>

          {availableVariants.length > 0 && (
            <fieldset className="space-y-2 border-t border-brand-border pt-4">
              <legend className="text-sm font-semibold text-brand-ink">Select Portion</legend>
              {availableVariants.map((variant) => {
                const price = Math.max(0, item.base_price_paise + variant.price_delta_paise);
                return (
                  <label
                    key={variant.id}
                    className="flex min-h-[44px] cursor-pointer items-center justify-between rounded-lg border border-brand-border px-3 py-2 text-sm"
                  >
                    <span className="flex items-center gap-2.5">
                      <input
                        type="radio"
                        name="variant"
                        checked={variant.id === selectedVariantId}
                        onChange={() => setSelectedVariantId(variant.id)}
                        className="h-4 w-4 accent-[#B45309]"
                      />
                      {variant.name}
                    </span>
                    <span className="tabular-price font-medium">{formatINR(price)}</span>
                  </label>
                );
              })}
            </fieldset>
          )}

          {availableAddons.length > 0 && (
            <fieldset className="space-y-2 border-t border-brand-border pt-4">
              <legend className="text-sm font-semibold text-brand-ink">Optional Add-ons</legend>
              {availableAddons.map((addon) => (
                <label
                  key={addon.id}
                  className="flex min-h-[44px] cursor-pointer items-center justify-between rounded-lg border border-brand-border px-3 py-2 text-sm"
                >
                  <span className="flex items-center gap-2.5">
                    <input
                      type="checkbox"
                      checked={selectedAddonIds.includes(addon.id)}
                      onChange={() =>
                        setSelectedAddonIds((prev) =>
                          prev.includes(addon.id)
                            ? prev.filter((x) => x !== addon.id)
                            : [...prev, addon.id],
                        )
                      }
                      className="h-4 w-4 accent-[#B45309]"
                    />
                    {addon.name}
                  </span>
                  <span className="tabular-price">+{formatINR(addon.price_paise)}</span>
                </label>
              ))}
            </fieldset>
          )}

          <div>
            <label htmlFor="detail-notes" className="block text-sm font-semibold text-brand-ink">
              Special instructions
            </label>
            <input
              id="detail-notes"
              type="text"
              maxLength={500}
              value={specialInstructions}
              onChange={(e) => setSpecialInstructions(e.target.value)}
              placeholder="E.g. mild spice, pack gravy separately"
              className="mt-1.5 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
            />
          </div>

          <div className="flex items-center gap-3 border-t border-brand-border pt-4">
            <div className="flex min-h-[48px] items-center rounded-lg border border-brand-border bg-brand-surface px-1">
              <button
                type="button"
                onClick={() => setQuantity((q) => Math.max(1, q - 1))}
                aria-label="Decrease quantity"
                className="inline-flex h-10 w-10 items-center justify-center rounded-md"
              >
                <Minus className="h-4 w-4" />
              </button>
              <span className="tabular-price w-8 text-center text-sm font-semibold">{quantity}</span>
              <button
                type="button"
                onClick={() => setQuantity((q) => Math.min(50, q + 1))}
                aria-label="Increase quantity"
                className="inline-flex h-10 w-10 items-center justify-center rounded-md"
              >
                <Plus className="h-4 w-4" />
              </button>
            </div>

            <button
              type="button"
              disabled={!item.is_available}
              onClick={handleAdd}
              className="min-h-[48px] flex-1 rounded-full bg-brand-accent px-5 py-3 text-sm font-semibold text-white hover:bg-brand-accent-hover disabled:bg-stone-300 disabled:text-stone-600"
            >
              {item.is_available ? `Add to Cart · ${formatINR(totalPaise)}` : "Sold Out"}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
