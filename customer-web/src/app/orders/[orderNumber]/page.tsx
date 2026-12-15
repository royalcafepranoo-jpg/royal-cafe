"use client";

import { CheckCircle2, Clock, Radio, RefreshCw, XCircle } from "lucide-react";
import Link from "next/link";
import { useParams, useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useState } from "react";

import { buildOrderWebSocketUrl, fetchOrderTracking } from "@/lib/api";
import { formatINR } from "@/lib/format";
import type { OrderType, PublicOrder } from "@/types/api";

const STATUS_LABELS: Record<string, string> = {
  PENDING: "Pending Confirmation",
  ACCEPTED: "Accepted",
  PREPARING: "Preparing",
  READY: "Ready",
  OUT_FOR_DELIVERY: "Out for Delivery",
  DELIVERED: "Delivered",
  COLLECTED: "Collected",
  SERVED: "Served",
  REJECTED: "Rejected",
  CANCELLED: "Cancelled",
};

function getLifecycleSteps(orderType: OrderType): string[] {
  if (orderType === "DELIVERY") {
    return ["PENDING", "ACCEPTED", "PREPARING", "READY", "OUT_FOR_DELIVERY", "DELIVERED"];
  }
  if (orderType === "TAKEAWAY") {
    return ["PENDING", "ACCEPTED", "PREPARING", "READY", "COLLECTED"];
  }
  return ["PENDING", "ACCEPTED", "PREPARING", "READY", "SERVED"];
}

function OrderTrackingContent() {
  const params = useParams<{ orderNumber: string }>();
  const searchParams = useSearchParams();
  const orderNumber = decodeURIComponent(params.orderNumber);

  const [phone, setPhone] = useState<string>("");
  const [phoneInput, setPhoneInput] = useState<string>("");
  const [order, setOrder] = useState<PublicOrder | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [wsLive, setWsLive] = useState(false);

  useEffect(() => {
    const queryPhone = searchParams.get("phone");
    if (queryPhone) {
      setPhone(queryPhone);
      setPhoneInput(queryPhone);
      return;
    }
    try {
      const saved = sessionStorage.getItem(`order_phone_${orderNumber}`);
      if (saved) {
        setPhone(saved);
        setPhoneInput(saved);
      } else {
        setLoading(false);
      }
    } catch {
      setLoading(false);
    }
  }, [orderNumber, searchParams]);

  const loadOrder = useCallback(async () => {
    if (!phone) return;
    setError(null);
    try {
      const res = await fetchOrderTracking(orderNumber, phone);
      setOrder(res);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load order status.");
    } finally {
      setLoading(false);
    }
  }, [orderNumber, phone]);

  useEffect(() => {
    if (!phone) return;
    setLoading(true);
    void loadOrder();

    let ws: WebSocket | null = null;
    try {
      ws = new WebSocket(buildOrderWebSocketUrl(orderNumber, phone));
      ws.onopen = () => setWsLive(true);
      ws.onclose = () => setWsLive(false);
      ws.onerror = () => setWsLive(false);
      ws.onmessage = (event) => {
        try {
          const msg = JSON.parse(event.data as string) as { event?: string };
          if (msg.event === "order.updated" || msg.event === "order.snapshot") {
            void loadOrder();
          }
        } catch {
          // Ignore malformed WS message
        }
      };
    } catch {
      setWsLive(false);
    }

    const timer = setInterval(() => void loadOrder(), 10000);
    return () => {
      clearInterval(timer);
      if (ws && ws.readyState <= WebSocket.OPEN) {
        ws.close();
      }
    };
  }, [orderNumber, phone, loadOrder]);

  if (!phone) {
    return (
      <div className="mx-auto max-w-md space-y-4 px-4 py-12">
        <h1 className="font-display text-2xl font-bold text-brand-ink">Verify Mobile Number</h1>
        <p className="text-sm text-brand-muted">
          Enter the mobile number used for order <span className="font-semibold">{orderNumber}</span>.
        </p>
        <form
          onSubmit={(e) => {
            e.preventDefault();
            setPhone(phoneInput.trim());
          }}
          className="space-y-3 rounded-xl border border-brand-border bg-white p-5"
        >
          <input
            type="tel"
            required
            value={phoneInput}
            onChange={(e) => setPhoneInput(e.target.value)}
            placeholder="9876543210"
            className="min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
          />
          <button
            type="submit"
            className="min-h-[46px] w-full rounded-full bg-brand-accent px-4 py-2 text-sm font-semibold text-white"
          >
            View Order Status
          </button>
        </form>
      </div>
    );
  }

  if (loading && !order) {
    return (
      <div className="mx-auto max-w-2xl px-4 py-10">
        <div className="h-64 animate-pulse rounded-2xl bg-stone-200" />
      </div>
    );
  }

  if (error && !order) {
    return (
      <div className="mx-auto max-w-xl px-4 py-12 text-center">
        <p className="font-display text-lg font-semibold text-red-900">{error}</p>
        <Link
          href="/orders"
          className="mt-4 inline-flex min-h-[44px] items-center rounded-full bg-brand-accent px-5 py-2 text-sm font-semibold text-white"
        >
          Try Another Order
        </Link>
      </div>
    );
  }

  if (!order) return null;

  const isTerminalNegative = order.status === "REJECTED" || order.status === "CANCELLED";
  const steps = getLifecycleSteps(order.order_type);
  const currentIdx = steps.indexOf(order.status);

  return (
    <div className="mx-auto max-w-3xl space-y-6 px-4 py-6 sm:px-6">
      <div className="flex flex-wrap items-start justify-between gap-4 rounded-2xl border border-brand-border bg-white p-6">
        <div className="space-y-1">
          <div className="flex items-center gap-2">
            {isTerminalNegative ? (
              <XCircle className="h-5 w-5 text-red-700" aria-hidden="true" />
            ) : order.status === "PENDING" ? (
              <Clock className="h-5 w-5 text-brand-accent" aria-hidden="true" />
            ) : (
              <CheckCircle2 className="h-5 w-5 text-emerald-700" aria-hidden="true" />
            )}
            <h1 className="font-display text-2xl font-bold text-brand-ink">
              {STATUS_LABELS[order.status] ?? order.status}
            </h1>
          </div>
          <p className="text-sm text-brand-muted">
            Order <span className="font-semibold text-brand-ink">{order.order_number}</span> ·{" "}
            {order.order_type.replaceAll("_", " ")}
            {order.table_number ? ` · ${order.table_number}` : ""}
          </p>
          {order.estimated_prep_minutes && !isTerminalNegative && (
            <p className="text-xs font-medium text-brand-accent">
              Estimated preparation time: {order.estimated_prep_minutes} mins
            </p>
          )}
          {order.rejection_reason && (
            <p className="mt-2 rounded-lg bg-red-50 px-3 py-2 text-xs text-red-900">
              Reason: {order.rejection_reason}
            </p>
          )}
        </div>

        <div className="flex items-center gap-2">
          <span
            className={`inline-flex items-center gap-1 rounded-full px-2.5 py-1 text-xs font-medium ${
              wsLive ? "bg-emerald-50 text-emerald-800" : "bg-stone-100 text-brand-muted"
            }`}
          >
            <Radio className="h-3 w-3" aria-hidden="true" />
            {wsLive ? "Live" : "Auto-refresh"}
          </span>

          <button
            type="button"
            onClick={() => void loadOrder()}
            className="inline-flex min-h-[40px] items-center gap-1.5 rounded-lg border border-brand-border px-3 py-2 text-xs font-semibold text-brand-ink hover:bg-black/5"
          >
            <RefreshCw className="h-3.5 w-3.5" aria-hidden="true" />
            <span>Refresh</span>
          </button>
        </div>
      </div>

      {!isTerminalNegative && (
        <section className="rounded-2xl border border-brand-border bg-white p-6">
          <h2 className="font-display text-base font-semibold text-brand-ink">Order Progress</h2>
          <ol className="mt-4 space-y-3">
            {steps.map((step, index) => {
              const reached = currentIdx >= index;
              return (
                <li key={step} className="flex items-center gap-3 text-sm">
                  <span
                    className={`flex h-6 w-6 shrink-0 items-center justify-center rounded-full text-xs font-bold ${
                      reached
                        ? "bg-brand-accent text-white"
                        : "border border-brand-border bg-brand-surface text-brand-muted"
                    }`}
                  >
                    {index + 1}
                  </span>
                  <span className={reached ? "font-semibold text-brand-ink" : "text-brand-muted"}>
                    {STATUS_LABELS[step] ?? step}
                  </span>
                </li>
              );
            })}
          </ol>
        </section>
      )}

      <section className="space-y-4 rounded-2xl border border-brand-border bg-white p-6">
        <div className="flex items-center justify-between">
          <h2 className="font-display text-base font-semibold text-brand-ink">Order Receipt</h2>
          <span className="text-xs font-medium text-brand-muted">
            {order.payment_method} · {order.payment_status.replaceAll("_", " ")}
          </span>
        </div>

        <ul className="divide-y divide-brand-border text-sm">
          {order.items.map((item) => (
            <li key={item.id} className="flex justify-between gap-3 py-2.5">
              <div>
                <p className="font-medium text-brand-ink">
                  {item.quantity} × {item.item_name_snapshot}
                  {item.variant_name_snapshot ? ` (${item.variant_name_snapshot})` : ""}
                </p>
                {item.addons_snapshot.length > 0 && (
                  <p className="text-xs text-brand-muted">
                    Add-ons: {item.addons_snapshot.map((a) => a.name).join(", ")}
                  </p>
                )}
              </div>
              <span className="tabular-price shrink-0 font-medium text-brand-ink">
                {formatINR(item.line_total_paise)}
              </span>
            </li>
          ))}
        </ul>

        <dl className="space-y-1.5 border-t border-brand-border pt-3 text-sm">
          <div className="flex justify-between">
            <dt className="text-brand-muted">Subtotal</dt>
            <dd className="tabular-price">{formatINR(order.subtotal_paise)}</dd>
          </div>
          {order.tax_paise > 0 && (
            <div className="flex justify-between">
              <dt className="text-brand-muted">Taxes</dt>
              <dd className="tabular-price">{formatINR(order.tax_paise)}</dd>
            </div>
          )}
          {order.delivery_fee_paise > 0 && (
            <div className="flex justify-between">
              <dt className="text-brand-muted">Delivery Fee</dt>
              <dd className="tabular-price">{formatINR(order.delivery_fee_paise)}</dd>
            </div>
          )}
          <div className="flex justify-between border-t border-brand-border pt-2.5 text-base font-bold text-brand-ink">
            <dt>Total</dt>
            <dd className="tabular-price">{formatINR(order.total_paise)}</dd>
          </div>
        </dl>
      </section>
    </div>
  );
}

export default function OrderTrackingPage() {
  return (
    <Suspense
      fallback={
        <div className="mx-auto max-w-2xl px-4 py-10">
          <div className="h-64 animate-pulse rounded-2xl bg-stone-200" />
        </div>
      }
    >
      <OrderTrackingContent />
    </Suspense>
  );
}
