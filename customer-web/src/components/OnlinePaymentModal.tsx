"use client";

import { CheckCircle2, CreditCard, Loader2, ShieldCheck, XCircle } from "lucide-react";
import { useEffect, useState } from "react";

import { simulateSandboxPayment, verifyOnlinePayment } from "@/lib/api";
import { formatINR } from "@/lib/format";
import type { CreatePaymentOrderResponse } from "@/types/api";

interface OnlinePaymentModalProps {
  paymentOrder: CreatePaymentOrderResponse | null;
  restaurantName: string;
  customerName: string;
  customerPhone: string;
  onComplete: () => void;
}

declare global {
  interface Window {
    Razorpay?: new (options: Record<string, unknown>) => { open: () => void };
  }
}

export function OnlinePaymentModal({
  paymentOrder,
  restaurantName,
  customerName,
  customerPhone,
  onComplete,
}: OnlinePaymentModalProps) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!paymentOrder || paymentOrder.mock_sandbox) return;
    if (document.getElementById("razorpay-checkout-js")) return;

    const script = document.createElement("script");
    script.id = "razorpay-checkout-js";
    script.src = "https://checkout.razorpay.com/v1/checkout.js";
    script.async = true;
    document.body.appendChild(script);
  }, [paymentOrder]);

  if (!paymentOrder) return null;

  const handleSandboxSuccess = async () => {
    setBusy(true);
    setError(null);
    try {
      const sim = await simulateSandboxPayment(paymentOrder.order_id, "success");
      if (!sim.provider_payment_id || !sim.provider_signature) {
        throw new Error("Missing sandbox signature details.");
      }
      await verifyOnlinePayment({
        orderId: paymentOrder.order_id,
        providerOrderId: sim.provider_order_id,
        providerPaymentId: sim.provider_payment_id,
        providerSignature: sim.provider_signature,
      });
      onComplete();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Payment verification failed.");
      setBusy(false);
    }
  };

  const handleSandboxFailure = async () => {
    setBusy(true);
    setError(null);
    try {
      await simulateSandboxPayment(paymentOrder.order_id, "failure");
      onComplete();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Failed to record payment failure.");
      setBusy(false);
    }
  };

  const handleOpenRazorpay = () => {
    if (!window.Razorpay) {
      setError("Razorpay checkout script is still loading. Please try again in a moment.");
      return;
    }
    setError(null);
    const rzp = new window.Razorpay({
      key: paymentOrder.key_id,
      amount: paymentOrder.amount_paise,
      currency: paymentOrder.currency,
      name: restaurantName,
      description: `Order ${paymentOrder.order_number}`,
      order_id: paymentOrder.provider_order_id,
      prefill: {
        name: customerName,
        contact: customerPhone,
      },
      handler: async (response: {
        razorpay_order_id: string;
        razorpay_payment_id: string;
        razorpay_signature: string;
      }) => {
        setBusy(true);
        try {
          await verifyOnlinePayment({
            orderId: paymentOrder.order_id,
            providerOrderId: response.razorpay_order_id,
            providerPaymentId: response.razorpay_payment_id,
            providerSignature: response.razorpay_signature,
          });
          onComplete();
        } catch (err) {
          setError(err instanceof Error ? err.message : "Payment signature verification failed.");
          setBusy(false);
        }
      },
      modal: {
        ondismiss: () => {
          setError("Payment window closed before completion. You can retry below.");
        },
      },
    });
    rzp.open();
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/55 p-4"
      role="dialog"
      aria-modal="true"
      aria-labelledby="payment-modal-title"
    >
      <div className="w-full max-w-md space-y-5 rounded-2xl border border-brand-border bg-white p-6 shadow-xl">
        <div className="flex items-start justify-between gap-3">
          <div>
            <h2 id="payment-modal-title" className="font-display text-xl font-bold text-brand-ink">
              Complete Payment
            </h2>
            <p className="mt-1 text-xs text-brand-muted">
              Order {paymentOrder.order_number} · {paymentOrder.provider}
            </p>
          </div>
          <span className="tabular-price rounded-lg bg-amber-50 px-3 py-1.5 text-base font-bold text-brand-ink">
            {formatINR(paymentOrder.amount_paise)}
          </span>
        </div>

        <div className="flex items-center gap-2 rounded-lg bg-stone-50 p-3 text-xs text-brand-muted">
          <ShieldCheck className="h-4 w-4 shrink-0 text-emerald-700" aria-hidden="true" />
          <span>
            Payment signature is verified cryptographically on the server before marking your order
            paid.
          </span>
        </div>

        {error && (
          <div className="rounded-lg border border-red-200 bg-red-50 p-3 text-xs text-red-900">
            {error}
          </div>
        )}

        {paymentOrder.mock_sandbox ? (
          <div className="space-y-2.5">
            <button
              type="button"
              disabled={busy}
              onClick={handleSandboxSuccess}
              className="inline-flex min-h-[48px] w-full items-center justify-center gap-2 rounded-lg bg-emerald-700 px-4 py-3 text-sm font-semibold text-white hover:bg-emerald-800 disabled:opacity-60"
            >
              {busy ? (
                <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
              ) : (
                <CheckCircle2 className="h-4 w-4" aria-hidden="true" />
              )}
              <span>Simulate Paid (Sandbox)</span>
            </button>

            <button
              type="button"
              disabled={busy}
              onClick={handleSandboxFailure}
              className="inline-flex min-h-[44px] w-full items-center justify-center gap-2 rounded-lg border border-red-200 bg-white px-4 py-2.5 text-sm font-semibold text-red-800 hover:bg-red-50 disabled:opacity-60"
            >
              <XCircle className="h-4 w-4" aria-hidden="true" />
              <span>Simulate Failed Payment</span>
            </button>
          </div>
        ) : (
          <div className="space-y-2.5">
            <button
              type="button"
              disabled={busy}
              onClick={handleOpenRazorpay}
              className="inline-flex min-h-[48px] w-full items-center justify-center gap-2 rounded-full bg-brand-accent px-4 py-3 text-sm font-semibold text-white hover:bg-brand-accent-hover disabled:opacity-60"
            >
              <CreditCard className="h-4 w-4" aria-hidden="true" />
              <span>Pay {formatINR(paymentOrder.amount_paise)} via Razorpay</span>
            </button>

            <button
              type="button"
              disabled={busy}
              onClick={onComplete}
              className="min-h-[42px] w-full rounded-lg border border-brand-border text-xs font-semibold text-brand-muted hover:text-brand-ink"
            >
              Continue to Order Status
            </button>
          </div>
        )}
      </div>
    </div>
  );
}
