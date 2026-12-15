"use client";

import { ArrowRight, Minus, Plus, ShoppingBag, Trash2 } from "lucide-react";
import Link from "next/link";
import { useEffect, useState } from "react";

import { DietaryMark } from "@/components/DietaryMark";
import { useStore } from "@/context/StoreContext";
import { quoteCart } from "@/lib/api";
import { computeCartLineTotalPaise, formatINR } from "@/lib/format";
import type { CartQuoteResponse, OrderType } from "@/types/api";

export default function CartPage() {
  const { items, restaurant, orderType, setOrderType, updateQuantity, removeItem, subtotalPaise } =
    useStore();

  const [quote, setQuote] = useState<CartQuoteResponse | null>(null);
  const [quoteError, setQuoteError] = useState<string | null>(null);
  const [quoting, setQuoting] = useState(false);

  useEffect(() => {
    if (items.length === 0) {
      setQuote(null);
      setQuoteError(null);
      return;
    }
    let active = true;
    setQuoting(true);
    setQuoteError(null);
    quoteCart({ orderType, items })
      .then((res) => {
        if (active) setQuote(res);
      })
      .catch((err) => {
        if (active) {
          setQuote(null);
          setQuoteError(err instanceof Error ? err.message : "Could not calculate server total.");
        }
      })
      .finally(() => {
        if (active) setQuoting(false);
      });
    return () => {
      active = false;
    };
  }, [items, orderType]);

  if (items.length === 0) {
    return (
      <div className="mx-auto max-w-xl px-4 py-16 text-center">
        <div className="mx-auto flex h-14 w-14 items-center justify-center rounded-full bg-amber-50 text-brand-accent">
          <ShoppingBag className="h-6 w-6" aria-hidden="true" />
        </div>
        <h1 className="mt-4 font-display text-2xl font-semibold text-brand-ink">
          Your cart is empty
        </h1>
        <p className="mt-2 text-sm text-brand-muted">
          Add dishes from the menu to review taxes, delivery charges, and place your order.
        </p>
        <Link
          href="/menu"
          className="mt-6 inline-flex min-h-[48px] items-center rounded-full bg-brand-accent px-6 py-3 text-sm font-semibold text-white hover:bg-brand-accent-hover"
        >
          Browse Menu
        </Link>
      </div>
    );
  }

  const availableChannels: Array<{ type: OrderType; label: string; enabled: boolean }> = [
    { type: "DELIVERY", label: "Delivery", enabled: restaurant?.delivery_enabled ?? true },
    { type: "TAKEAWAY", label: "Takeaway", enabled: restaurant?.takeaway_enabled ?? true },
  ];

  return (
    <div className="mx-auto max-w-4xl space-y-6 px-4 py-6 sm:px-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="font-display text-2xl font-bold tracking-tight text-brand-ink sm:text-3xl">
          Your Cart
        </h1>
        <Link
          href="/menu"
          className="text-sm font-semibold text-brand-accent hover:text-brand-accent-hover"
        >
          Add more items
        </Link>
      </div>

      {/* Order Type Toggle */}
      <div className="flex gap-2" role="group" aria-label="Order channel">
        {availableChannels
          .filter((ch) => ch.enabled)
          .map((ch) => (
            <button
              key={ch.type}
              type="button"
              onClick={() => setOrderType(ch.type)}
              className={`min-h-[42px] rounded-lg border px-4 text-sm font-semibold transition-colors ${
                orderType === ch.type
                  ? "border-brand-primary bg-brand-primary text-white"
                  : "border-brand-border bg-white text-brand-ink hover:border-brand-muted"
              }`}
            >
              {ch.label}
            </button>
          ))}
      </div>

      <div className="grid gap-6 lg:grid-cols-12">
        {/* Selected Items */}
        <div className="space-y-3 lg:col-span-7">
          {items.map((item) => (
            <div
              key={item.key}
              className="flex flex-col gap-3 rounded-xl border border-brand-border bg-white p-4"
            >
              <div className="flex items-start justify-between gap-3">
                <div className="space-y-1">
                  <div className="flex items-center gap-2">
                    <DietaryMark type={item.dietary_type} />
                    <h2 className="font-display text-base font-semibold text-brand-ink">
                      {item.item_name}
                    </h2>
                  </div>
                  {item.variant_name && (
                    <p className="text-xs text-brand-muted">Portion: {item.variant_name}</p>
                  )}
                  {item.addons.length > 0 && (
                    <p className="text-xs text-brand-muted">
                      Add-ons: {item.addons.map((a) => a.name).join(", ")}
                    </p>
                  )}
                  {item.special_instructions && (
                    <p className="text-xs italic text-brand-muted">
                      Note: {item.special_instructions}
                    </p>
                  )}
                </div>

                <p className="tabular-price shrink-0 text-sm font-semibold text-brand-ink">
                  {formatINR(computeCartLineTotalPaise(item))}
                </p>
              </div>

              <div className="flex items-center justify-between border-t border-brand-border pt-3">
                <button
                  type="button"
                  onClick={() => removeItem(item.key)}
                  className="inline-flex min-h-[38px] items-center gap-1.5 rounded-md px-2 text-xs font-medium text-red-700 hover:bg-red-50"
                >
                  <Trash2 className="h-3.5 w-3.5" aria-hidden="true" />
                  <span>Remove</span>
                </button>

                <div className="flex items-center rounded-lg border border-brand-border bg-brand-surface">
                  <button
                    type="button"
                    onClick={() => updateQuantity(item.key, item.quantity - 1)}
                    aria-label={`Decrease ${item.item_name} quantity`}
                    className="inline-flex h-9 w-9 items-center justify-center rounded-md hover:bg-black/5"
                  >
                    <Minus className="h-3.5 w-3.5" />
                  </button>
                  <span className="tabular-price w-8 text-center text-sm font-semibold">
                    {item.quantity}
                  </span>
                  <button
                    type="button"
                    onClick={() => updateQuantity(item.key, item.quantity + 1)}
                    aria-label={`Increase ${item.item_name} quantity`}
                    className="inline-flex h-9 w-9 items-center justify-center rounded-md hover:bg-black/5"
                  >
                    <Plus className="h-3.5 w-3.5" />
                  </button>
                </div>
              </div>
            </div>
          ))}
        </div>

        {/* Server-Quoted Summary */}
        <aside className="lg:col-span-5">
          <div className="space-y-4 rounded-xl border border-brand-border bg-white p-5">
            <h2 className="font-display text-lg font-semibold text-brand-ink">Bill Summary</h2>

            {quoteError && (
              <div className="rounded-lg border border-red-200 bg-red-50 p-3 text-xs text-red-900">
                {quoteError}
              </div>
            )}

            <dl className="space-y-2.5 text-sm">
              <div className="flex justify-between">
                <dt className="text-brand-muted">Item Subtotal</dt>
                <dd className="tabular-price font-medium text-brand-ink">
                  {formatINR(quote ? quote.subtotal_paise : subtotalPaise)}
                </dd>
              </div>

              {quote && quote.tax_paise > 0 && (
                <div className="flex justify-between">
                  <dt className="text-brand-muted">
                    {quote.tax_label} ({(quote.tax_rate_bps / 100).toFixed(2).replace(/\.00$/, "")}%)
                  </dt>
                  <dd className="tabular-price font-medium text-brand-ink">
                    {formatINR(quote.tax_paise)}
                  </dd>
                </div>
              )}

              {orderType === "DELIVERY" && (
                <div className="flex justify-between">
                  <dt className="text-brand-muted">Delivery Charge</dt>
                  <dd className="tabular-price font-medium text-brand-ink">
                    {quote ? formatINR(quote.delivery_fee_paise) : "Calculated at checkout"}
                  </dd>
                </div>
              )}

              {quote && quote.discount_paise > 0 && (
                <div className="flex justify-between text-emerald-700">
                  <dt>Discount</dt>
                  <dd className="tabular-price font-medium">-{formatINR(quote.discount_paise)}</dd>
                </div>
              )}

              <div className="flex justify-between border-t border-brand-border pt-3 text-base font-bold text-brand-ink">
                <dt>Total Payable</dt>
                <dd className="tabular-price">
                  {quoting
                    ? "Calculating..."
                    : formatINR(quote ? quote.total_paise : subtotalPaise)}
                </dd>
              </div>
            </dl>

            <Link
              href="/checkout"
              className="inline-flex min-h-[48px] w-full items-center justify-center gap-2 rounded-full bg-brand-accent px-5 py-3 text-sm font-semibold text-white transition-colors hover:bg-brand-accent-hover"
            >
              <span>Proceed to Checkout</span>
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </Link>
          </div>
        </aside>
      </div>
    </div>
  );
}
