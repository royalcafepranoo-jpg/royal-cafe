"use client";

import { ChevronRight, RotateCcw } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";

import { useStore } from "@/context/StoreContext";
import { formatINR } from "@/lib/format";
import { accessQuery, loadRecentOrders, type RecentOrder } from "@/lib/guestProfile";

const TYPE_LABELS: Record<string, string> = {
  DINE_IN: "Table",
  TAKEAWAY: "Takeaway",
  DELIVERY: "Delivery",
};

/** Puts a past order's dishes back in the cart and opens it. */
export function useOrderAgain() {
  const router = useRouter();
  const { addCartLines } = useStore();
  return (order: RecentOrder) => {
    addCartLines(order.lines);
    router.push("/cart");
  };
}

/**
 * Orders this device placed recently, with one-tap tracking and "Order again".
 * Renders nothing for first-time guests.
 */
export function RecentOrders() {
  const [orders, setOrders] = useState<RecentOrder[]>([]);
  const orderAgain = useOrderAgain();

  useEffect(() => {
    setOrders(loadRecentOrders());
  }, []);

  if (orders.length === 0) return null;

  return (
    <section className="space-y-3">
      <h2 className="font-display text-lg font-semibold text-brand-ink">Your recent orders</h2>
      <ul className="space-y-3">
        {orders.map((o) => {
          const summary = o.lines
            .map((l) => `${l.quantity}× ${l.item_name}`)
            .join(", ");
          const date = new Date(o.placedAt);
          return (
            <li key={o.orderNumber} className="rounded-xl border border-brand-border bg-white p-4 shadow-soft">
              <div className="flex items-start justify-between gap-3">
                <div className="min-w-0">
                  <p className="truncate text-sm font-semibold text-brand-ink">{summary || o.orderNumber}</p>
                  <p className="mt-0.5 text-xs text-brand-muted">
                    {TYPE_LABELS[o.orderType] ?? o.orderType} ·{" "}
                    {Number.isNaN(date.getTime())
                      ? ""
                      : date.toLocaleDateString("en-IN", { day: "numeric", month: "short" })}{" "}
                    · <span className="tabular-price">{formatINR(o.totalPaise)}</span>
                  </p>
                </div>
              </div>
              <div className="mt-3 flex gap-2">
                {o.lines.length > 0 && (
                  <button
                    type="button"
                    onClick={() => orderAgain(o)}
                    className="inline-flex min-h-[44px] flex-1 items-center justify-center gap-1.5 rounded-full bg-brand-accent px-4 text-sm font-semibold text-white hover:bg-brand-accent-hover"
                  >
                    <RotateCcw className="h-4 w-4" aria-hidden="true" />
                    Order again
                  </button>
                )}
                <Link
                  href={`/orders/${encodeURIComponent(o.orderNumber)}?${accessQuery(o)}`}
                  className="inline-flex min-h-[44px] items-center justify-center gap-1 rounded-full border border-brand-border px-4 text-sm font-semibold text-brand-ink hover:bg-black/5"
                >
                  Track
                  <ChevronRight className="h-4 w-4" aria-hidden="true" />
                </Link>
              </div>
            </li>
          );
        })}
      </ul>
    </section>
  );
}
