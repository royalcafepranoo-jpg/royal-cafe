"use client";

import { ArrowRight, ShoppingBag } from "lucide-react";
import Link from "next/link";
import { usePathname } from "next/navigation";

import { useStore } from "@/context/StoreContext";
import { formatINR } from "@/lib/format";

export function FloatingCartBar() {
  const pathname = usePathname();
  const { itemCount, subtotalPaise } = useStore();

  if (itemCount === 0 || pathname === "/cart" || pathname === "/checkout") {
    return null;
  }

  return (
    <div className="fixed inset-x-3 bottom-3 z-40 md:inset-x-auto md:bottom-6 md:right-6 md:w-96">
      <Link
        href="/cart"
        className="flex min-h-[56px] w-full items-center justify-between rounded-2xl bg-brand-primary px-5 py-3 text-white shadow-lift ring-1 ring-brand-gold/30 transition-colors hover:bg-[#1d2647]"
      >
        <div className="flex items-center gap-2.5">
          <span className="inline-flex h-9 w-9 items-center justify-center rounded-full bg-brand-gold/15 text-brand-gold">
            <ShoppingBag className="h-5 w-5" aria-hidden="true" />
          </span>
          <div className="text-left">
            <p className="text-xs font-medium text-white/75">
              {itemCount} {itemCount === 1 ? "item" : "items"} in cart
            </p>
            <p className="tabular-price text-sm font-bold">{formatINR(subtotalPaise)}</p>
          </div>
        </div>
        <span className="inline-flex items-center gap-1 text-sm font-semibold text-brand-gold">
          View Cart
          <ArrowRight className="h-4 w-4" aria-hidden="true" />
        </span>
      </Link>
    </div>
  );
}
