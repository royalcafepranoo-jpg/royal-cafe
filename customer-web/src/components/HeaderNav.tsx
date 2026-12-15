"use client";

import { QrCode, ShoppingBag, UtensilsCrossed, X } from "lucide-react";
import Link from "next/link";
import { usePathname } from "next/navigation";

import { useStore } from "@/context/StoreContext";
import { pickLogoImage } from "@/lib/dishImages";
import { resolveMediaUrl } from "@/lib/format";

export function HeaderNav() {
  const pathname = usePathname();
  const { restaurant, itemCount, tableNumber, clearQrSession } = useStore();
  const restaurantName = restaurant?.name ?? "Royal Cafe and Restaurant";
  const logoSrc = resolveMediaUrl(pickLogoImage(restaurant?.logo_url), "/images/royal-logo.jpg");

  return (
    <header className="sticky top-0 z-40 border-b border-brand-border/70 bg-brand-surface/80 backdrop-blur-md">
      <div className="mx-auto flex h-[68px] max-w-6xl items-center justify-between gap-3 px-4 sm:px-6">
        <Link href="/" className="flex min-w-0 items-center gap-3">
          <img
            src={logoSrc}
            alt={restaurantName}
            className="h-11 w-11 shrink-0 rounded-full border border-brand-gold/40 bg-white object-cover shadow-sm"
          />
          <div className="min-w-0">
            <p className="truncate font-display text-[15px] font-bold leading-tight tracking-tight text-brand-ink sm:text-xl">
              {restaurantName}
            </p>
            {restaurant && (
              <p className="flex items-center gap-1.5 whitespace-nowrap text-xs text-brand-muted">
                <span
                  className={`inline-block h-1.5 w-1.5 rounded-full ${
                    restaurant.is_accepting_orders ? "animate-pulse bg-emerald-600" : "bg-red-700"
                  }`}
                />
                {restaurant.is_accepting_orders ? "Open now" : "Orders paused"}
              </p>
            )}
          </div>
        </Link>

        <nav className="flex items-center gap-1 sm:gap-2" aria-label="Primary navigation">
          <Link
            href="/menu"
            className={`inline-flex min-h-[44px] items-center gap-1.5 rounded-full px-4 text-sm font-semibold transition-colors ${
              pathname.startsWith("/menu")
                ? "bg-brand-primary text-white"
                : "text-brand-ink hover:bg-brand-primary/5"
            }`}
          >
            <UtensilsCrossed className="h-4 w-4" aria-hidden="true" />
            <span>Menu</span>
          </Link>

          <Link
            href="/orders"
            className={`hidden min-h-[44px] items-center rounded-full px-4 text-sm font-semibold transition-colors sm:inline-flex ${
              pathname.startsWith("/orders")
                ? "bg-brand-primary text-white"
                : "text-brand-ink hover:bg-brand-primary/5"
            }`}
          >
            Track Order
          </Link>

          <Link
            href="/cart"
            className="relative inline-flex min-h-[44px] items-center gap-2 rounded-full border border-brand-border bg-white px-4 text-sm font-semibold text-brand-ink shadow-sm transition-colors hover:border-brand-gold"
            aria-label={`Shopping cart with ${itemCount} items`}
          >
            <ShoppingBag className="h-4 w-4" aria-hidden="true" />
            <span className={`tabular-price ${itemCount > 0 ? "inline-flex h-5 min-w-5 items-center justify-center rounded-full bg-brand-accent px-1.5 text-xs text-white" : ""}`}>
              {itemCount}
            </span>
          </Link>
        </nav>
      </div>

      {tableNumber && (
        <div className="border-t border-emerald-200 bg-emerald-50">
          <div className="mx-auto flex max-w-6xl items-center justify-between gap-3 px-4 py-1.5 text-xs text-emerald-950 sm:px-6">
            <span className="inline-flex items-center gap-1.5 font-semibold">
              <QrCode className="h-3.5 w-3.5 text-emerald-700" aria-hidden="true" />
              Dine-In Active · Ordering for {tableNumber}
            </span>
            <button
              type="button"
              onClick={clearQrSession}
              className="inline-flex items-center gap-1 rounded px-1.5 py-0.5 font-medium text-emerald-800 hover:bg-emerald-100"
              aria-label="Leave table QR mode"
            >
              <span>Exit Table</span>
              <X className="h-3 w-3" aria-hidden="true" />
            </button>
          </div>
        </div>
      )}
    </header>
  );
}
