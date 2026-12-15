"use client";

import { Plus } from "lucide-react";

import { DietaryMark } from "@/components/DietaryMark";
import { DishImage } from "@/components/DishImage";
import { useStore } from "@/context/StoreContext";
import { formatINR } from "@/lib/format";
import type { MenuItem } from "@/types/api";

interface DishCardProps {
  item: MenuItem;
  onSelect: (item: MenuItem) => void;
}

export function DishCard({ item, onSelect }: DishCardProps) {
  const { addToCart } = useStore();
  const availableVariants = item.variants.filter((v) => v.is_available);
  const hasOptions = availableVariants.length > 0 || item.addons.some((a) => a.is_available);
  const hasPriceRange = availableVariants.some((v) => v.price_delta_paise > 0);
  const sizeLabel = availableVariants.length > 1 ? `${availableVariants.length} options` : null;

  const handleQuickAdd = () => {
    if (!item.is_available) return;
    if (hasOptions) {
      onSelect(item);
      return;
    }
    addToCart({
      item,
      unitPricePaise: item.base_price_paise,
      addons: [],
      quantity: 1,
    });
  };

  return (
    <article
      className={`group relative flex flex-col overflow-hidden rounded-2xl border border-brand-border bg-white shadow-soft transition-[transform,box-shadow] duration-300 ${
        item.is_available ? "hover:-translate-y-0.5 hover:shadow-lift" : "opacity-70"
      }`}
    >
      <button
        type="button"
        onClick={() => onSelect(item)}
        className="relative aspect-[4/3] w-full overflow-hidden bg-[#F3ECDD]"
        aria-label={`View details for ${item.name}`}
      >
        <DishImage
          name={item.name}
          imageUrl={item.image_url}
          className="group-hover:scale-[1.04]"
        />
        <span className="absolute left-3 top-3 inline-flex items-center rounded-full bg-white/95 p-1 shadow-sm">
          <DietaryMark type={item.dietary_type} />
        </span>
        {item.is_featured && item.is_available && (
          <span className="absolute right-3 top-3 rounded-full bg-brand-primary/90 px-2.5 py-1 text-[11px] font-semibold uppercase tracking-wider text-brand-gold">
            Bestseller
          </span>
        )}
        {!item.is_available && (
          <span className="absolute inset-0 flex items-center justify-center bg-white/55">
            <span className="rounded-full bg-brand-ink px-3 py-1 text-xs font-semibold text-white">
              Sold out
            </span>
          </span>
        )}
      </button>

      <div className="flex flex-1 flex-col p-4">
        <button type="button" onClick={() => onSelect(item)} className="text-left">
          <h3 className="font-display text-lg font-semibold leading-snug text-brand-ink">
            {item.name}
          </h3>
          {item.description && (
            <p className="mt-1 line-clamp-2 text-sm leading-relaxed text-brand-muted">
              {item.description}
            </p>
          )}
        </button>

        <div className="mt-auto flex items-end justify-between gap-3 pt-4">
          <div>
            {hasPriceRange && (
              <span className="block text-[11px] font-medium uppercase tracking-wide text-brand-muted">
                From
              </span>
            )}
            <span className="tabular-price text-lg font-bold text-brand-ink">
              {formatINR(item.base_price_paise)}
            </span>
            {sizeLabel && (
              <span className="ml-2 text-xs text-brand-muted">· {sizeLabel}</span>
            )}
          </div>

          <button
            type="button"
            disabled={!item.is_available}
            onClick={handleQuickAdd}
            className="inline-flex min-h-[44px] items-center justify-center gap-1.5 rounded-full bg-brand-primary px-4 text-sm font-semibold text-white transition-colors hover:bg-brand-accent disabled:cursor-not-allowed disabled:bg-stone-300 disabled:text-stone-600"
            aria-label={
              item.is_available
                ? `${hasOptions ? "Choose options for" : "Add"} ${item.name}`
                : `${item.name} unavailable`
            }
          >
            {item.is_available ? (
              <>
                <Plus className="h-4 w-4" aria-hidden="true" />
                <span>{hasOptions ? "Choose" : "Add"}</span>
              </>
            ) : (
              <span>Unavailable</span>
            )}
          </button>
        </div>
      </div>
    </article>
  );
}
