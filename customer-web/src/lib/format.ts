import type { CartItem } from "@/types/api";

const BACKEND_ORIGIN =
  process.env.NEXT_PUBLIC_BACKEND_ORIGIN?.replace(/\/$/, "") ?? "http://localhost:8000";

export function formatINR(paise: number): string {
  const rupees = paise / 100;
  return new Intl.NumberFormat("en-IN", {
    style: "currency",
    currency: "INR",
    minimumFractionDigits: paise % 100 === 0 ? 0 : 2,
    maximumFractionDigits: 2,
  }).format(rupees);
}

export function resolveMediaUrl(url: string | null | undefined, fallback: string): string {
  if (!url) return fallback;
  if (url.startsWith("http://") || url.startsWith("https://") || url.startsWith("/images/")) {
    return url;
  }
  // /menu-photos/ is served by this website (public/menu-photos), so dishes have
  // pictures even while the API server is waking up.
  if (url.startsWith("/uploads/")) {
    return `${BACKEND_ORIGIN}${url}`;
  }
  return url;
}

export function buildCartItemKey(
  menuItemId: string,
  variantId: string | null,
  addonIds: string[],
  specialInstructions: string,
): string {
  const sortedAddons = [...addonIds].sort().join(",");
  return `${menuItemId}::${variantId ?? "base"}::${sortedAddons}::${specialInstructions.trim()}`;
}

export function computeCartLineTotalPaise(item: Pick<CartItem, "unit_price_paise" | "addons" | "quantity">): number {
  const addonsSum = item.addons.reduce((acc, addon) => acc + addon.price_paise, 0);
  return (item.unit_price_paise + addonsSum) * item.quantity;
}

export function computeCartSubtotalPaise(items: CartItem[]): number {
  return items.reduce((sum, item) => sum + computeCartLineTotalPaise(item), 0);
}

export function createIdempotencyKey(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `ord-${Date.now()}-${Math.random().toString(36).slice(2, 12)}`;
}
