"use client";

import { ArrowRight } from "lucide-react";
import { useRouter } from "next/navigation";
import { useState } from "react";

import { RecentOrders } from "@/components/order/RecentOrders";

export default function TrackOrderLookupPage() {
  const router = useRouter();
  const [orderNumber, setOrderNumber] = useState("");
  const [phone, setPhone] = useState("");

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!orderNumber.trim() || !phone.trim()) return;
    router.push(
      `/orders/${encodeURIComponent(orderNumber.trim())}?phone=${encodeURIComponent(phone.trim())}`,
    );
  };

  return (
    <div className="mx-auto max-w-md space-y-6 px-4 py-10 sm:px-6">
      <RecentOrders />

      <div>
        <h1 className="font-display text-2xl font-bold text-brand-ink">Track Your Order</h1>
        <p className="mt-1 text-sm text-brand-muted">
          Enter your order number and mobile number to see live preparation status.
        </p>
      </div>

      <form
        onSubmit={handleSubmit}
        className="space-y-4 rounded-xl border border-brand-border bg-white p-5"
      >
        <div>
          <label htmlFor="track-order-number" className="block text-sm font-medium text-brand-ink">
            Order Number
          </label>
          <input
            id="track-order-number"
            type="text"
            required
            value={orderNumber}
            onChange={(e) => setOrderNumber(e.target.value)}
            placeholder="ORD-20261207-0001-A1B2"
            className="mt-1.5 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
          />
        </div>

        <div>
          <label htmlFor="track-phone" className="block text-sm font-medium text-brand-ink">
            Mobile Number
          </label>
          <input
            id="track-phone"
            type="tel"
            required
            value={phone}
            onChange={(e) => setPhone(e.target.value)}
            placeholder="9876543210"
            className="mt-1.5 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
          />
        </div>

        <button
          type="submit"
          className="inline-flex min-h-[48px] w-full items-center justify-center gap-2 rounded-full bg-brand-accent px-5 py-3 text-sm font-semibold text-white hover:bg-brand-accent-hover"
        >
          <span>Check Status</span>
          <ArrowRight className="h-4 w-4" aria-hidden="true" />
        </button>
      </form>
    </div>
  );
}
