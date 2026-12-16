"use client";

import { CheckCircle2, Clock, Radio, RefreshCw, RotateCcw, XCircle } from "lucide-react";
import Link from "next/link";
import { useParams, useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useState } from "react";

import { OrderCelebration } from "@/components/order/OrderCelebration";
import { OrderStageArt } from "@/components/order/OrderStageArt";
import { OrderStepper } from "@/components/order/OrderStepper";
import { buildOrderWebSocketUrl, fetchOrderTracking } from "@/lib/api";
import { formatINR } from "@/lib/format";
import { useOrderAgain } from "@/components/order/RecentOrders";
import {
  findOrderAccess,
  loadRecentOrders,
  type OrderAccess,
  type RecentOrder,
} from "@/lib/guestProfile";
import {
  getLifecycleSteps,
  getOrderStage,
  getPrepCountdown,
  type OrderStage,
} from "@/lib/orderProgress";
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

/** Short labels so six steps fit side by side on a phone. */
const STEP_LABELS: Record<string, string> = {
  PENDING: "Placed",
  ACCEPTED: "Accepted",
  PREPARING: "Cooking",
  READY: "Ready",
  OUT_FOR_DELIVERY: "On the way",
  DELIVERED: "Delivered",
  COLLECTED: "Collected",
  SERVED: "Served",
};

/** Friendly headline and line under it for each stage. */
function stageCopy(stage: OrderStage, orderType: OrderType): { title: string; body: string } {
  switch (stage) {
    case "waiting":
      return {
        title: "Waiting for the restaurant",
        body: "We've sent your order to the kitchen. They usually confirm within a few minutes.",
      };
    case "cooking":
      return { title: "Your food is being prepared", body: "The kitchen is cooking your order." };
    case "ready":
      return orderType === "DELIVERY"
        ? { title: "Ready and packed", body: "Your order is waiting for a rider." }
        : orderType === "TAKEAWAY"
          ? { title: "Ready for pickup", body: "Come collect your order at the counter." }
          : { title: "Ready to serve", body: "Your food is on its way to your table." };
    case "on_the_way":
      return { title: "On the way", body: "Your rider has picked up the order." };
    case "done":
      return { title: "Enjoy your meal!", body: "Thanks for ordering with us." };
    default:
      return { title: "Order not completed", body: "This order was not accepted." };
  }
}

function OrderTrackingContent() {
  const params = useParams<{ orderNumber: string }>();
  const searchParams = useSearchParams();
  const orderNumber = decodeURIComponent(params.orderNumber);

  const [access, setAccess] = useState<OrderAccess | null>(null);
  const [phoneInput, setPhoneInput] = useState<string>("");
  const [order, setOrder] = useState<PublicOrder | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [wsLive, setWsLive] = useState(false);
  const [now, setNow] = useState(() => new Date());
  const [celebrate, setCelebrate] = useState(false);

  // Keeps the "minutes left" countdown moving between server updates.
  useEffect(() => {
    const t = setInterval(() => setNow(new Date()), 15000);
    return () => clearInterval(t);
  }, []);

  // Celebrate once, right after checkout (not on every refresh).
  useEffect(() => {
    if (searchParams.get("placed") !== "1") return;
    try {
      const key = `order_celebrated_${orderNumber}`;
      if (sessionStorage.getItem(key)) return;
      sessionStorage.setItem(key, "1");
    } catch {
      // Without storage we still celebrate once per page load.
    }
    setCelebrate(true);
  }, [orderNumber, searchParams]);
  const endCelebration = useCallback(() => setCelebrate(false), []);
  const orderAgain = useOrderAgain();
  const [recentOrders, setRecentOrders] = useState<RecentOrder[]>([]);
  useEffect(() => setRecentOrders(loadRecentOrders()), []);

  // Find proof that this order is ours: the link, this session, or what this
  // device remembered from placing it. Only ask for the phone as a last resort.
  useEffect(() => {
    const queryToken = searchParams.get("token");
    if (queryToken) {
      setAccess({ token: queryToken });
      return;
    }
    const queryPhone = searchParams.get("phone");
    if (queryPhone) {
      setAccess({ phone: queryPhone });
      setPhoneInput(queryPhone);
      return;
    }
    const remembered = findOrderAccess(orderNumber);
    if (remembered) {
      setAccess(remembered);
      return;
    }
    try {
      const saved = sessionStorage.getItem(`order_phone_${orderNumber}`);
      if (saved) {
        setAccess({ phone: saved });
        setPhoneInput(saved);
        return;
      }
    } catch {
      // fall through to asking
    }
    setLoading(false);
  }, [orderNumber, searchParams]);

  const loadOrder = useCallback(async () => {
    if (!access) return;
    setError(null);
    try {
      const res = await fetchOrderTracking(orderNumber, access);
      setOrder(res);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load order status.");
    } finally {
      setLoading(false);
    }
  }, [orderNumber, access]);

  useEffect(() => {
    if (!access) return;
    setLoading(true);
    void loadOrder();

    let ws: WebSocket | null = null;
    try {
      ws = new WebSocket(buildOrderWebSocketUrl(orderNumber, access));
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
  }, [orderNumber, access, loadOrder]);

  if (!access) {
    return (
      <div className="mx-auto max-w-md space-y-4 px-4 py-12">
        <h1 className="font-display text-2xl font-bold text-brand-ink">Verify Mobile Number</h1>
        <p className="text-sm text-brand-muted">
          Enter the mobile number used for order <span className="font-semibold">{orderNumber}</span>.
        </p>
        <form
          onSubmit={(e) => {
            e.preventDefault();
            setAccess({ phone: phoneInput.trim() });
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
  const stage = getOrderStage(order.status);
  const copy = stageCopy(stage, order.order_type);
  const countdown = getPrepCountdown(order, now);
  const recent = recentOrders.find((o) => o.orderNumber === order.order_number);

  return (
    <div className="mx-auto max-w-3xl space-y-6 px-4 py-6 sm:px-6">
      {celebrate && <OrderCelebration orderNumber={order.order_number} onDone={endCelebration} />}

      <section
        className="rounded-2xl border border-brand-border bg-white p-6 text-center shadow-soft"
        aria-live="polite"
      >
        <OrderStageArt key={stage} stage={stage} />
        <h2 className="mt-3 font-display text-xl font-bold text-brand-ink">{copy.title}</h2>
        <p className="mx-auto mt-1 max-w-sm text-sm text-brand-muted">{copy.body}</p>

        {countdown && (
          <div className="mx-auto mt-4 max-w-xs">
            <p className="text-sm font-semibold text-brand-accent">
              {countdown.overdue
                ? "Almost ready, just finishing up"
                : `About ${countdown.minutesLeft} min left`}
            </p>
            <div
              className="mt-2 h-2 overflow-hidden rounded-full bg-brand-border"
              role="progressbar"
              aria-label="Preparation progress"
              aria-valuemin={0}
              aria-valuemax={100}
              aria-valuenow={Math.round(countdown.progress * 100)}
            >
              <div
                className="h-full rounded-full bg-brand-accent transition-[width] duration-1000 ease-out"
                style={{ width: `${Math.max(4, countdown.progress * 100)}%` }}
              />
            </div>
          </div>
        )}

        {(stage === "done" || stage === "failed") && recent && recent.lines.length > 0 && (
          <button
            type="button"
            onClick={() => orderAgain(recent)}
            className="mt-4 inline-flex min-h-[46px] items-center justify-center gap-1.5 rounded-full bg-brand-accent px-6 text-sm font-semibold text-white hover:bg-brand-accent-hover"
          >
            <RotateCcw className="h-4 w-4" aria-hidden="true" />
            Order again
          </button>
        )}

        {!isTerminalNegative && currentIdx >= 0 && (
          <div className="mt-6 border-t border-brand-border pt-5">
            <OrderStepper steps={steps} currentIndex={currentIdx} labels={STEP_LABELS} />
          </div>
        )}
      </section>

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
          {order.order_type === "DELIVERY" &&
            order.delivery_address_snapshot &&
            (typeof order.delivery_address_snapshot.delivery_place === "string" ||
              typeof order.delivery_address_snapshot.zone_name === "string") && (() => {
              const snap = order.delivery_address_snapshot;
              const place =
                (typeof snap.delivery_place === "string" && snap.delivery_place.trim()) ||
                (typeof snap.zone_name === "string" && snap.zone_name.trim()) ||
                "";
              const line1 =
                typeof snap.address_line1 === "string" ? snap.address_line1.trim() : "";
              return (
                <p className="inline-flex items-center gap-1.5 rounded-full bg-emerald-50 px-2.5 py-1 text-xs font-semibold text-emerald-900">
                  Delivery Place: {place}
                  {line1 && line1.toLowerCase() !== place.toLowerCase() ? ` · ${line1}` : ""}
                </p>
              );
            })()}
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
