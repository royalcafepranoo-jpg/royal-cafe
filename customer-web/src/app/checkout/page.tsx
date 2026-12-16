"use client";

import { ArrowLeft, CheckCircle2, Loader2, QrCode } from "lucide-react";
import dynamic from "next/dynamic";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";

import { OnlinePaymentModal } from "@/components/OnlinePaymentModal";
import { useStore } from "@/context/StoreContext";
import { ApiError, createOrder, createPaymentOrder, quoteCart } from "@/lib/api";
import { createIdempotencyKey, formatINR } from "@/lib/format";
import {
  accessQuery,
  forgetGuest,
  getGuestDeviceId,
  loadGuestProfile,
  rememberOrder,
  saveGuestProfile,
} from "@/lib/guestProfile";
import type {
  CartQuoteResponse,
  CreatePaymentOrderResponse,
  DeliveryCheckResponse,
  OrderType,
  PaymentMethod,
} from "@/types/api";

import type { SuggestedAddress } from "@/components/DeliveryMapPicker";

const DeliveryMapPicker = dynamic(() => import("@/components/DeliveryMapPicker"), {
  ssr: false,
  loading: () => <div className="h-64 animate-pulse rounded-xl bg-stone-200" />,
});

export default function CheckoutPage() {
  const router = useRouter();
  const {
    items,
    restaurant,
    orderType,
    setOrderType,
    qrToken,
    tableNumber,
    clearCart,
    subtotalPaise,
  } = useStore();

  const [customerName, setCustomerName] = useState("");
  const [customerPhone, setCustomerPhone] = useState("");
  const [customerEmail, setCustomerEmail] = useState("");

  const [addressLine1, setAddressLine1] = useState("");
  const [addressLine2, setAddressLine2] = useState("");
  const [landmark, setLandmark] = useState("");
  const [city, setCity] = useState("");
  const [pincode, setPincode] = useState("");
  const [deliveryLat, setDeliveryLat] = useState<number | null>(null);
  const [deliveryLng, setDeliveryLng] = useState<number | null>(null);
  const [deliveryCheck, setDeliveryCheck] = useState<DeliveryCheckResponse | null>(null);

  const [specialInstructions, setSpecialInstructions] = useState("");
  const [paymentMethod, setPaymentMethod] = useState<PaymentMethod>("COD");
  const [quote, setQuote] = useState<CartQuoteResponse | null>(null);

  const [submitting, setSubmitting] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [pendingPaymentOrder, setPendingPaymentOrder] =
    useState<CreatePaymentOrderResponse | null>(null);
  const [createdOrderNumber, setCreatedOrderNumber] = useState<string | null>(null);
  const [createdAccessQuery, setCreatedAccessQuery] = useState<string>("");
  const [returningName, setReturningName] = useState<string | null>(null);

  const [deliveryPlace, setDeliveryPlace] = useState<string | null>(null);
  const [addressAutoFilled, setAddressAutoFilled] = useState(true);
  const lastCheckEligibleRef = useRef<boolean>(false);
  const searchedPlaceRef = useRef<string | null>(null);

  // Table guests: the QR already says where the food goes, so no phone needed.
  const isTableOrder = orderType === "DINE_IN" && !!qrToken;

  // Returning guest: fill in what this device remembered last time.
  useEffect(() => {
    const saved = loadGuestProfile();
    if (!saved) return;
    setCustomerName((v) => v || saved.name);
    setCustomerPhone((v) => v || saved.phone);
    setCustomerEmail((v) => v || saved.email);
    if (saved.addressLine1) {
      setAddressLine1((v) => v || saved.addressLine1);
      setAddressAutoFilled(false);
    }
    setAddressLine2((v) => v || saved.addressLine2);
    setLandmark((v) => v || saved.landmark);
    setCity((v) => v || saved.city);
    setPincode((v) => v || saved.pincode);
    if (saved.name) setReturningName(saved.name);
  }, []);

  const handleForgetMe = () => {
    forgetGuest();
    setReturningName(null);
    setCustomerName("");
    setCustomerPhone("");
    setCustomerEmail("");
    setAddressLine1("");
    setAddressLine2("");
    setLandmark("");
    setCity("");
    setPincode("");
    setAddressAutoFilled(true);
  };

  const idempotencyKey = useMemo(() => createIdempotencyKey(), []);

  useEffect(() => {
    if (restaurant) {
      if (!restaurant.cod_enabled && restaurant.online_payment_enabled) {
        setPaymentMethod("ONLINE");
      } else if (restaurant.cod_enabled) {
        setPaymentMethod("COD");
      }
    }
  }, [restaurant]);

  useEffect(() => {
    if (items.length === 0) return;
    let active = true;
    quoteCart({
      orderType,
      items,
      latitude: orderType === "DELIVERY" && deliveryCheck?.eligible ? deliveryLat : null,
      longitude: orderType === "DELIVERY" && deliveryCheck?.eligible ? deliveryLng : null,
    })
      .then((res) => {
        if (active) setQuote(res);
      })
      .catch(() => {
        if (active) setQuote(null);
      });
    return () => {
      active = false;
    };
  }, [items, orderType, deliveryLat, deliveryLng, deliveryCheck]);

  const handleLocationChange = useCallback(
    (
      lat: number,
      lng: number,
      check: DeliveryCheckResponse,
      searchedPlace?: string | null,
    ) => {
      setDeliveryLat(lat);
      setDeliveryLng(lng);
      setDeliveryCheck(check);

      lastCheckEligibleRef.current = check.eligible;
      searchedPlaceRef.current = searchedPlace ?? null;

      // Only reflect the delivery place name when the pin falls inside an active corridor.
      if (check.eligible) {
        const actualPlace =
          searchedPlace?.trim() || check.delivery_place?.trim() || check.zone_name?.trim() || null;
        setDeliveryPlace(actualPlace);
        if (actualPlace && addressAutoFilled) {
          setAddressLine1(actualPlace);
        }
        if (actualPlace && addressAutoFilled) {
          setAddressLine2("");
        }
      } else {
        setDeliveryPlace(null);
        if (addressAutoFilled) {
          setAddressLine1("");
          setAddressLine2("");
        }
      }
    },
    [addressAutoFilled],
  );

  const handleAddressSuggested = useCallback(
    (suggested: SuggestedAddress) => {
      // Only suggest place details when the pin falls inside an eligible corridor.
      if (!lastCheckEligibleRef.current) return;

      const bestPlace =
        searchedPlaceRef.current || suggested.addressLine1 || deliveryPlace || undefined;
      if (bestPlace) {
        setDeliveryPlace((prev) => prev || bestPlace);
      }
      if (addressAutoFilled && bestPlace) {
        setAddressLine1(bestPlace);
      }
      if (suggested.addressLine2 && suggested.addressLine2 !== bestPlace) {
        setAddressLine2((v) => (v.trim() && !addressAutoFilled ? v : suggested.addressLine2!));
      }
      if (suggested.city) {
        setCity((v) => (v.trim() ? v : suggested.city!));
      }
      if (suggested.pincode) {
        setPincode((v) => (v.trim() ? v : suggested.pincode!));
      }
    },
    [addressAutoFilled, deliveryPlace],
  );

  if (items.length === 0) {
    return (
      <div className="mx-auto max-w-xl px-4 py-16 text-center">
        <h1 className="font-display text-2xl font-semibold text-brand-ink">
          Nothing to check out yet
        </h1>
        <p className="mt-2 text-sm text-brand-muted">
          Select dishes from the menu before proceeding to checkout.
        </p>
        <Link
          href="/menu"
          className="mt-6 inline-flex min-h-[48px] items-center rounded-full bg-brand-accent px-6 py-3 text-sm font-semibold text-white"
        >
          Go to Menu
        </Link>
      </div>
    );
  }

  const deliveryBlocked =
    orderType === "DELIVERY" &&
    (deliveryLat === null ||
      deliveryLng === null ||
      !deliveryCheck?.eligible ||
      (quote ? quote.subtotal_paise : subtotalPaise) < (deliveryCheck?.min_order_paise ?? 0));

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (submitting) return;
    setErrorMessage(null);

    if (orderType === "DINE_IN" && !qrToken) {
      setErrorMessage("Please scan a table QR code to place a dine-in order.");
      return;
    }

    if (orderType === "DELIVERY") {
      if (deliveryLat === null || deliveryLng === null) {
        setErrorMessage("Please select your delivery pin on the map.");
        return;
      }
      if (deliveryCheck && !deliveryCheck.eligible) {
        setErrorMessage(
          deliveryCheck.reason ?? "Selected location is outside our active delivery area.",
        );
        return;
      }
    }

    setSubmitting(true);
    try {
      const created = await createOrder({
        orderType,
        paymentMethod,
        customerName: customerName.trim(),
        customerPhone: isTableOrder ? "" : customerPhone.trim(),
        customerEmail: isTableOrder ? undefined : customerEmail.trim() || undefined,
        qrToken,
        guestDeviceId: getGuestDeviceId(),
        deliveryAddress:
          orderType === "DELIVERY"
            ? {
                address_line1: addressLine1.trim(),
                address_line2: addressLine2.trim() || undefined,
                landmark: landmark.trim() || undefined,
                city: city.trim() || undefined,
                pincode: pincode.trim() || undefined,
                delivery_place: deliveryPlace || undefined,
                latitude: deliveryLat,
                longitude: deliveryLng,
              }
            : null,
        specialInstructions: specialInstructions.trim() || undefined,
        items,
        idempotencyKey,
      });

      const orderPhone = isTableOrder ? "" : customerPhone.trim();
      if (orderPhone) {
        try {
          sessionStorage.setItem(`order_phone_${created.order_number}`, orderPhone);
        } catch {
          // Ignore sessionStorage error
        }
      }

      // Remember this guest and order on their device for next time.
      saveGuestProfile({
        name: customerName,
        phone: orderPhone,
        email: isTableOrder ? "" : customerEmail,
        ...(orderType === "DELIVERY"
          ? { addressLine1, addressLine2, landmark, city, pincode }
          : {}),
      });
      rememberOrder({
        orderNumber: created.order_number,
        orderType,
        placedAt: created.created_at,
        totalPaise: created.total_paise,
        phone: orderPhone || undefined,
        token: created.tracking_token ?? undefined,
        lines: items,
      });
      const trackQuery = accessQuery({
        token: created.tracking_token ?? undefined,
        phone: orderPhone || undefined,
      });
      setCreatedAccessQuery(trackQuery);

      if (paymentMethod === "ONLINE") {
        const gwOrder = await createPaymentOrder(created.id);
        setCreatedOrderNumber(created.order_number);
        setPendingPaymentOrder(gwOrder);
        setSubmitting(false);
        return;
      }

      clearCart();
      router.push(`/orders/${encodeURIComponent(created.order_number)}?${trackQuery}&placed=1`);
    } catch (err) {
      if (err instanceof ApiError) {
        setErrorMessage(err.message);
      } else {
        setErrorMessage("Unable to place order right now. Please try again.");
      }
      setSubmitting(false);
    }
  };

  const channels: Array<{ type: OrderType; label: string; enabled: boolean }> = [
    { type: "DELIVERY", label: "Home Delivery", enabled: restaurant?.delivery_enabled ?? true },
    { type: "TAKEAWAY", label: "Takeaway", enabled: restaurant?.takeaway_enabled ?? true },
  ];

  return (
    <div className="mx-auto max-w-4xl space-y-6 px-4 py-6 sm:px-6">
      <Link
        href="/cart"
        className="inline-flex min-h-[40px] items-center gap-1.5 text-sm font-medium text-brand-muted hover:text-brand-ink"
      >
        <ArrowLeft className="h-4 w-4" aria-hidden="true" />
        Back to Cart
      </Link>

      <h1 className="font-display text-2xl font-bold tracking-tight text-brand-ink sm:text-3xl">
        Guest Checkout
      </h1>

      {errorMessage && (
        <div
          role="alert"
          className="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-900"
        >
          {errorMessage}
        </div>
      )}

      <form onSubmit={handleSubmit} className="grid gap-6 lg:grid-cols-12">
        <div className="space-y-6 lg:col-span-7">
          {/* Customer Contact */}
          <section className="space-y-4 rounded-xl border border-brand-border bg-white p-5">
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <h2 className="font-display text-lg font-semibold text-brand-ink">
                {isTableOrder ? "Your Name" : "Contact Information"}
              </h2>
              {returningName && (
                <p className="text-xs text-brand-muted">
                  Welcome back, <span className="font-semibold text-brand-ink">{returningName}</span>
                  {" · "}
                  <button
                    type="button"
                    onClick={handleForgetMe}
                    className="font-semibold text-brand-accent underline-offset-2 hover:underline"
                  >
                    Not you?
                  </button>
                </p>
              )}
            </div>
            <p className="text-xs text-brand-muted">
              {isTableOrder
                ? `We'll bring your order to ${tableNumber ?? "your table"}. No phone number needed.`
                : "No account needed. We use your mobile number for live order updates."}
            </p>

            <div>
              <label htmlFor="checkout-name" className="block text-sm font-medium text-brand-ink">
                {isTableOrder ? "Name (optional)" : "Full Name *"}
              </label>
              <input
                id="checkout-name"
                type="text"
                required={!isTableOrder}
                minLength={2}
                maxLength={120}
                autoComplete="name"
                value={customerName}
                onChange={(e) => setCustomerName(e.target.value)}
                placeholder={isTableOrder ? "So staff can call out your order" : "Enter your name"}
                className="mt-1.5 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
              />
            </div>

            {!isTableOrder && (
              <div className="grid gap-4 sm:grid-cols-2">
                <div>
                  <label htmlFor="checkout-phone" className="block text-sm font-medium text-brand-ink">
                    Mobile Number (10 digits) *
                  </label>
                  <input
                    id="checkout-phone"
                    type="tel"
                    required
                    autoComplete="tel-national"
                    value={customerPhone}
                    onChange={(e) => setCustomerPhone(e.target.value)}
                    placeholder="9876543210"
                    className="mt-1.5 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
                  />
                </div>

                <div>
                  <label htmlFor="checkout-email" className="block text-sm font-medium text-brand-ink">
                    Email (optional)
                  </label>
                  <input
                    id="checkout-email"
                    type="email"
                    autoComplete="email"
                    value={customerEmail}
                    onChange={(e) => setCustomerEmail(e.target.value)}
                    placeholder="you@example.com"
                    className="mt-1.5 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
                  />
                </div>
              </div>
            )}

            {!returningName && (
              <p className="text-[11px] text-brand-muted">
                Your details are saved on this device only, so next time is quicker.
              </p>
            )}
          </section>

          {/* Order Type & Delivery Location */}
          <section className="space-y-4 rounded-xl border border-brand-border bg-white p-5">
            <h2 className="font-display text-lg font-semibold text-brand-ink">Order Type</h2>

            {qrToken && tableNumber ? (
              <div className="flex items-center gap-2.5 rounded-lg border border-emerald-200 bg-emerald-50 p-3.5 text-sm font-semibold text-emerald-950">
                <QrCode className="h-4 w-4 text-emerald-700" aria-hidden="true" />
                <span>Dine-In · Verified for {tableNumber}</span>
              </div>
            ) : (
              <div className="grid grid-cols-2 gap-3">
                {channels
                  .filter((ch) => ch.enabled)
                  .map((ch) => (
                    <button
                      key={ch.type}
                      type="button"
                      onClick={() => setOrderType(ch.type)}
                      className={`min-h-[48px] rounded-lg border px-4 py-2 text-sm font-semibold transition-colors ${
                        orderType === ch.type
                          ? "border-brand-accent bg-amber-50/70 text-brand-ink"
                          : "border-brand-border bg-white text-brand-muted hover:border-brand-muted"
                      }`}
                    >
                      {ch.label}
                    </button>
                  ))}
              </div>
            )}

            {orderType === "DELIVERY" && (
              <div className="space-y-4 border-t border-brand-border pt-4">
                <h3 className="text-sm font-semibold text-brand-ink">
                  Pin Delivery Location on Map *
                </h3>
                <DeliveryMapPicker
                  restaurant={restaurant}
                  latitude={deliveryLat}
                  longitude={deliveryLng}
                  onLocationChange={handleLocationChange}
                  onAddressSuggested={handleAddressSuggested}
                />

                <div>
                  <label htmlFor="addr-1" className="block text-xs font-medium text-brand-muted">
                    House / Flat / Street Address *
                  </label>
                  <input
                    id="addr-1"
                    type="text"
                    required
                    minLength={3}
                    value={addressLine1}
                    onChange={(e) => {
                      setAddressLine1(e.target.value);
                      setAddressAutoFilled(false);
                    }}
                    placeholder="Flat 402, Residency Block B"
                    className="mt-1 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
                  />
                </div>
                <div className="grid gap-3 sm:grid-cols-2">
                  <div>
                    <label htmlFor="addr-2" className="block text-xs font-medium text-brand-muted">
                      Area / Locality
                    </label>
                    <input
                      id="addr-2"
                      type="text"
                      value={addressLine2}
                      onChange={(e) => setAddressLine2(e.target.value)}
                      className="mt-1 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
                    />
                  </div>
                  <div>
                    <label htmlFor="landmark" className="block text-xs font-medium text-brand-muted">
                      Landmark
                    </label>
                    <input
                      id="landmark"
                      type="text"
                      value={landmark}
                      onChange={(e) => setLandmark(e.target.value)}
                      className="mt-1 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
                    />
                  </div>
                </div>
                <div className="grid gap-3 sm:grid-cols-2">
                  <div>
                    <label htmlFor="city" className="block text-xs font-medium text-brand-muted">
                      City
                    </label>
                    <input
                      id="city"
                      type="text"
                      value={city}
                      onChange={(e) => setCity(e.target.value)}
                      className="mt-1 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
                    />
                  </div>
                  <div>
                    <label htmlFor="pincode" className="block text-xs font-medium text-brand-muted">
                      PIN Code
                    </label>
                    <input
                      id="pincode"
                      type="text"
                      value={pincode}
                      onChange={(e) => setPincode(e.target.value)}
                      className="mt-1 min-h-[44px] w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
                    />
                  </div>
                </div>
              </div>
            )}

            <div>
              <label htmlFor="order-notes" className="block text-sm font-medium text-brand-ink">
                Order Instructions (optional)
              </label>
              <textarea
                id="order-notes"
                rows={2}
                maxLength={1000}
                value={specialInstructions}
                onChange={(e) => setSpecialInstructions(e.target.value)}
                placeholder="Any delivery or preparation notes..."
                className="mt-1.5 w-full rounded-lg border border-brand-border px-3 py-2 text-sm"
              />
            </div>
          </section>

          {/* Payment Method */}
          <section className="space-y-3 rounded-xl border border-brand-border bg-white p-5">
            <h2 className="font-display text-lg font-semibold text-brand-ink">Payment Method</h2>
            <div className="space-y-2">
              {(restaurant?.cod_enabled ?? true) && (
                <label className="flex min-h-[48px] cursor-pointer items-center justify-between rounded-lg border border-brand-border px-4 py-2.5 text-sm">
                  <span className="flex items-center gap-3 font-medium text-brand-ink">
                    <input
                      type="radio"
                      name="payment_method"
                      checked={paymentMethod === "COD"}
                      onChange={() => setPaymentMethod("COD")}
                      className="h-4 w-4 accent-[#B45309]"
                    />
                    {orderType === "DINE_IN"
                      ? "Pay at Table / Counter"
                      : orderType === "TAKEAWAY"
                        ? "Pay on Pickup"
                        : "Cash on Delivery"}
                  </span>
                </label>
              )}

              {(restaurant?.online_payment_enabled ?? true) && (
                <label className="flex min-h-[48px] cursor-pointer items-center justify-between rounded-lg border border-brand-border px-4 py-2.5 text-sm">
                  <span className="flex items-center gap-3 font-medium text-brand-ink">
                    <input
                      type="radio"
                      name="payment_method"
                      checked={paymentMethod === "ONLINE"}
                      onChange={() => setPaymentMethod("ONLINE")}
                      className="h-4 w-4 accent-[#B45309]"
                    />
                    Online Payment (UPI / Card — Sandbox)
                  </span>
                </label>
              )}
            </div>
          </section>
        </div>

        {/* Summary & Place Order */}
        <aside className="lg:col-span-5">
          <div className="space-y-4 rounded-xl border border-brand-border bg-white p-5">
            <h2 className="font-display text-lg font-semibold text-brand-ink">Order Summary</h2>

            <ul className="divide-y divide-brand-border text-sm">
              {items.map((item) => (
                <li key={item.key} className="flex justify-between gap-2 py-2">
                  <span className="text-brand-ink">
                    {item.quantity} × {item.item_name}
                    {item.variant_name ? ` (${item.variant_name})` : ""}
                  </span>
                  <span className="tabular-price shrink-0 font-medium">
                    {formatINR(
                      (item.unit_price_paise +
                        item.addons.reduce((s, a) => s + a.price_paise, 0)) *
                        item.quantity,
                    )}
                  </span>
                </li>
              ))}
            </ul>

            <dl className="space-y-2 border-t border-brand-border pt-3 text-sm">
              <div className="flex justify-between">
                <dt className="text-brand-muted">Subtotal</dt>
                <dd className="tabular-price font-medium">
                  {formatINR(quote ? quote.subtotal_paise : subtotalPaise)}
                </dd>
              </div>
              {quote && quote.tax_paise > 0 && (
                <div className="flex justify-between">
                  <dt className="text-brand-muted">{quote.tax_label}</dt>
                  <dd className="tabular-price font-medium">{formatINR(quote.tax_paise)}</dd>
                </div>
              )}
              {orderType === "DELIVERY" && (
                <>
                  {deliveryCheck?.eligible && (deliveryPlace || deliveryCheck.zone_name) && (
                    <div className="flex justify-between gap-2">
                      <dt className="text-brand-muted">Delivery Place</dt>
                      <dd className="font-semibold text-emerald-800">
                        {deliveryPlace || deliveryCheck.zone_name}
                      </dd>
                    </div>
                  )}
                  <div className="flex justify-between">
                    <dt className="text-brand-muted">Delivery Fee</dt>
                    <dd className="tabular-price font-medium">
                      {deliveryCheck?.eligible
                        ? formatINR(deliveryCheck.delivery_fee_paise)
                        : "Select map pin"}
                    </dd>
                  </div>
                </>
              )}
              <div className="flex justify-between border-t border-brand-border pt-3 text-base font-bold text-brand-ink">
                <dt>Total</dt>
                <dd className="tabular-price">
                  {formatINR(quote ? quote.total_paise : subtotalPaise)}
                </dd>
              </div>
            </dl>

            {orderType === "DELIVERY" &&
              deliveryCheck?.eligible &&
              (quote ? quote.subtotal_paise : subtotalPaise) < deliveryCheck.min_order_paise && (
                <p className="rounded-lg bg-amber-50 p-3 text-xs font-medium text-amber-950">
                  Minimum order for {deliveryCheck.zone_name} is{" "}
                  {formatINR(deliveryCheck.min_order_paise)}.
                </p>
              )}

            <button
              type="submit"
              disabled={
                submitting || !(restaurant?.is_accepting_orders ?? true) || deliveryBlocked
              }
              className="inline-flex min-h-[48px] w-full items-center justify-center gap-2 rounded-full bg-brand-accent px-5 py-3 text-sm font-semibold text-white transition-colors hover:bg-brand-accent-hover disabled:cursor-not-allowed disabled:bg-stone-300 disabled:text-stone-600"
            >
              {submitting ? (
                <>
                  <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                  <span>Confirming with kitchen...</span>
                </>
              ) : (
                <>
                  <CheckCircle2 className="h-4 w-4" aria-hidden="true" />
                  <span>Place Order</span>
                </>
              )}
            </button>
          </div>
        </aside>
      </form>

      <OnlinePaymentModal
        paymentOrder={pendingPaymentOrder}
        restaurantName={restaurant?.name ?? "Restaurant"}
        customerName={customerName.trim()}
        customerPhone={customerPhone.trim()}
        onComplete={() => {
          const orderNum = createdOrderNumber ?? pendingPaymentOrder?.order_number;
          setPendingPaymentOrder(null);
          clearCart();
          if (orderNum) {
            router.push(
              `/orders/${encodeURIComponent(orderNum)}?${
                createdAccessQuery ||
                accessQuery({ phone: customerPhone.trim() })
              }&placed=1`,
            );
          }
        }}
      />
    </div>
  );
}
