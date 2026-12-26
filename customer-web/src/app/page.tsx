"use client";

import {
  ArrowRight,
  Clock,
  MapPin,
  Phone,
  QrCode,
  ShoppingBag,
  Truck,
} from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";

import { DishCard } from "@/components/DishCard";
import { ItemDetailSheet } from "@/components/ItemDetailSheet";
import { useStore } from "@/context/StoreContext";
import { fetchPublicMenu, fetchSnapshot, loadWithSnapshot } from "@/lib/api";
import { HERO_PHOTO, pickBannerImage, pickLogoImage } from "@/lib/dishImages";
import { resolveMediaUrl } from "@/lib/format";
import type { MenuItem, OrderType } from "@/types/api";

const WEEK_DAYS = [
  "monday",
  "tuesday",
  "wednesday",
  "thursday",
  "friday",
  "saturday",
  "sunday",
] as const;

export default function HomePage() {
  const router = useRouter();
  const { restaurant, restaurantLoading, restaurantError, reloadRestaurant, setOrderType } =
    useStore();

  const [featuredItems, setFeaturedItems] = useState<MenuItem[]>([]);
  const [menuLoading, setMenuLoading] = useState(true);
  const [selectedItem, setSelectedItem] = useState<MenuItem | null>(null);
  const [slowWakeup, setSlowWakeup] = useState(false);

  useEffect(() => {
    if (!restaurantLoading) {
      setSlowWakeup(false);
      return;
    }
    const timer = window.setTimeout(() => setSlowWakeup(true), 3000);
    return () => window.clearTimeout(timer);
  }, [restaurantLoading]);

  useEffect(() => {
    let active = true;
    setMenuLoading(true);
    const saved = fetchSnapshot().then(
      (snapshot) => snapshot?.menu.items.filter((item) => item.is_featured) ?? null,
    );
    const live = fetchPublicMenu({ featured: true }).then((res) => res.items);
    loadWithSnapshot(live, saved, (items) => {
      if (!active) return;
      setFeaturedItems(items);
      setMenuLoading(false);
    })
      .catch(() => {
        if (!active) return;
        setFeaturedItems([]);
      })
      .finally(() => {
        if (active) setMenuLoading(false);
      });
    return () => {
      active = false;
    };
  }, []);

  const handleSelectChannel = (type: OrderType) => {
    setOrderType(type);
    router.push("/menu");
  };

  if (restaurantLoading) {
    return (
      <div className="mx-auto max-w-6xl space-y-6 px-4 py-8 sm:px-6">
        <div className="h-72 animate-pulse rounded-3xl bg-stone-200/70" />
        <div className="grid gap-4 sm:grid-cols-3">
          <div className="h-28 animate-pulse rounded-xl bg-stone-200" />
          <div className="h-28 animate-pulse rounded-xl bg-stone-200" />
          <div className="h-28 animate-pulse rounded-xl bg-stone-200" />
        </div>
        {slowWakeup && (
          <p className="text-center text-xs text-brand-muted">
            Waking up kitchen server — this can take up to a minute…
          </p>
        )}
      </div>
    );
  }

  if (restaurantError || !restaurant) {
    return (
      <div className="mx-auto max-w-xl px-4 py-16 text-center">
        <h1 className="font-display text-2xl font-semibold text-brand-ink">
          Unable to load restaurant menu
        </h1>
        <p className="mt-2 text-sm text-brand-muted">
          {restaurantError ?? "Please check that the backend API server is running."}
        </p>
        <button
          type="button"
          onClick={reloadRestaurant}
          className="mt-6 inline-flex min-h-[44px] items-center rounded-full bg-brand-primary px-6 py-2.5 text-sm font-semibold text-white hover:bg-brand-accent"
        >
          Retry Connection
        </button>
      </div>
    );
  }

  const bannerSrc = resolveMediaUrl(pickBannerImage(restaurant.banner_url), HERO_PHOTO);
  const logoSrc = resolveMediaUrl(pickLogoImage(restaurant.logo_url), "/images/royal-logo.jpg");

  const channels = [
    {
      type: "DELIVERY" as const,
      enabled: restaurant.delivery_enabled,
      icon: Truck,
      title: "Home Delivery",
      text: "Hot and fresh to your door, within our delivery area.",
    },
    {
      type: "TAKEAWAY" as const,
      enabled: restaurant.takeaway_enabled,
      icon: ShoppingBag,
      title: "Takeaway",
      text: "Order ahead and pick up from the counter, no waiting.",
    },
    {
      type: "DINE_IN" as const,
      enabled: restaurant.dine_in_enabled,
      icon: QrCode,
      title: "Dine-In",
      text: "Scan the QR code on your table and order from your seat.",
    },
  ];

  return (
    <div className="pb-6">
      {/* Hero */}
      <section className="relative isolate overflow-hidden bg-brand-primary text-white">
        <img
          src={bannerSrc}
          alt=""
          aria-hidden="true"
          referrerPolicy="no-referrer"
          className="absolute inset-0 -z-10 h-full w-full object-cover opacity-60"
        />
        <div className="absolute inset-0 -z-10 bg-gradient-to-r from-brand-primary via-brand-primary/85 to-brand-primary/30" />
        <div className="absolute inset-x-0 bottom-0 -z-10 h-24 bg-gradient-to-t from-brand-primary/70 to-transparent" />

        <div className="mx-auto flex max-w-6xl flex-col gap-7 px-4 py-14 sm:px-6 sm:py-20 lg:py-24">
          <div className="flex items-center gap-3">
            <img
              src={logoSrc}
              alt={`${restaurant.name} logo`}
              className="h-14 w-14 rounded-full border-2 border-brand-gold/70 bg-white object-cover shadow-lg sm:h-16 sm:w-16"
            />
            <span
              className={`inline-flex items-center gap-2 rounded-full px-3 py-1 text-xs font-semibold ring-1 ${
                restaurant.is_accepting_orders
                  ? "bg-emerald-500/15 text-emerald-200 ring-emerald-300/30"
                  : "bg-red-500/15 text-red-200 ring-red-300/30"
              }`}
            >
              <span
                className={`h-1.5 w-1.5 rounded-full ${
                  restaurant.is_accepting_orders ? "bg-emerald-300" : "bg-red-300"
                }`}
              />
              {restaurant.is_accepting_orders ? "Open now · taking orders" : "Not taking orders right now"}
            </span>
          </div>

          <div className="max-w-2xl space-y-4">
            <p className="text-xs font-semibold uppercase tracking-[0.25em] text-brand-gold">
              Pizza · Pasta · Shakes · Mojitos
            </p>
            <h1 className="font-display text-4xl font-bold leading-[1.05] tracking-tight sm:text-5xl lg:text-6xl">
              {restaurant.name}
            </h1>
            {restaurant.description && (
              <p className="max-w-xl text-base leading-relaxed text-white/80 sm:text-lg">
                {restaurant.description}
              </p>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-3">
            <Link
              href="/menu"
              className="inline-flex min-h-[52px] items-center gap-2 rounded-full bg-brand-gold px-7 text-sm font-bold text-brand-primary shadow-lg transition-colors hover:bg-[#d8b360]"
            >
              <span>Order Now</span>
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </Link>
            <Link
              href="/orders"
              className="inline-flex min-h-[52px] items-center rounded-full border border-white/30 bg-white/10 px-6 text-sm font-semibold text-white backdrop-blur-sm transition-colors hover:bg-white/20"
            >
              Track Your Order
            </Link>
          </div>
        </div>
      </section>

      <div className="mx-auto max-w-6xl space-y-14 px-4 sm:px-6">
        {/* Ordering Channels */}
        <section aria-labelledby="channels-heading" className="relative z-10 -mt-8 sm:-mt-10">
          <h2 id="channels-heading" className="sr-only">
            Choose how you want to order
          </h2>
          <div className="grid gap-3 sm:grid-cols-3">
            {channels.map(({ type, enabled, icon: Icon, title, text }) => (
              <button
                key={type}
                type="button"
                disabled={!enabled}
                onClick={() => handleSelectChannel(type)}
                className="group flex min-h-[104px] items-start gap-4 rounded-2xl border border-brand-border bg-white p-5 text-left shadow-soft transition-[transform,box-shadow,border-color] hover:-translate-y-0.5 hover:border-brand-gold/60 hover:shadow-lift disabled:cursor-not-allowed disabled:opacity-55 disabled:hover:translate-y-0"
              >
                <span className="inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-brand-primary text-brand-gold transition-colors group-hover:bg-brand-accent group-hover:text-white">
                  <Icon className="h-5 w-5" aria-hidden="true" />
                </span>
                <span>
                  <span className="block font-display text-lg font-semibold text-brand-ink">
                    {title}
                  </span>
                  <span className="mt-1 block text-sm leading-relaxed text-brand-muted">
                    {enabled ? text : "Currently paused"}
                  </span>
                </span>
              </button>
            ))}
          </div>
        </section>

        {/* Bestsellers */}
        <section aria-labelledby="featured-heading" className="space-y-6">
          <div className="flex items-end justify-between gap-3">
            <div className="space-y-2">
              <h2
                id="featured-heading"
                className="font-display text-2xl font-bold tracking-tight text-brand-ink sm:text-3xl"
              >
                Royal bestsellers
              </h2>
              <div className="gold-rule" />
            </div>
            <Link
              href="/menu"
              className="inline-flex min-h-[44px] items-center gap-1 text-sm font-semibold text-brand-accent hover:text-brand-accent-hover"
            >
              <span>Full menu</span>
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </Link>
          </div>

          {menuLoading ? (
            <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
              {[0, 1, 2].map((n) => (
                <div key={n} className="h-80 animate-pulse rounded-2xl bg-stone-200/70" />
              ))}
            </div>
          ) : featuredItems.length === 0 ? (
            <div className="rounded-2xl border border-brand-border bg-white p-8 text-center shadow-soft">
              <p className="text-sm text-brand-muted">
                Browse the full menu to see everything we make fresh today.
              </p>
              <Link
                href="/menu"
                className="mt-4 inline-flex min-h-[44px] items-center rounded-full bg-brand-primary px-5 text-sm font-semibold text-white"
              >
                Explore Menu
              </Link>
            </div>
          ) : (
            <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
              {featuredItems.map((item) => (
                <DishCard key={item.id} item={item} onSelect={setSelectedItem} />
              ))}
            </div>
          )}
        </section>

      {/* Restaurant Info & Opening Hours */}
      <section
        aria-labelledby="info-heading"
        className="grid gap-8 rounded-3xl border border-brand-border bg-white p-6 shadow-soft sm:p-8 md:grid-cols-2"
      >
        <div className="space-y-4">
          <h2 id="info-heading" className="font-display text-xl font-semibold text-brand-ink">
            Visit &amp; Contact
          </h2>
          {restaurant.address_line && (
            <div className="flex items-start gap-3 text-sm text-brand-muted">
              <MapPin className="mt-0.5 h-4 w-4 shrink-0 text-brand-accent" aria-hidden="true" />
              <span>{restaurant.address_line}</span>
            </div>
          )}
          {restaurant.phone && (
            <div className="flex items-center gap-3 text-sm text-brand-muted">
              <Phone className="h-4 w-4 shrink-0 text-brand-accent" aria-hidden="true" />
              <a href={`tel:${restaurant.phone}`} className="font-medium text-brand-ink hover:underline">
                {restaurant.phone}
              </a>
            </div>
          )}
          {restaurant.email && (
            <p className="text-sm text-brand-muted">
              Email:{" "}
              <a href={`mailto:${restaurant.email}`} className="font-medium text-brand-ink hover:underline">
                {restaurant.email}
              </a>
            </p>
          )}
        </div>

        <div className="space-y-3">
          <div className="flex items-center gap-2">
            <Clock className="h-4 w-4 text-brand-accent" aria-hidden="true" />
            <h3 className="font-display text-base font-semibold text-brand-ink">Opening Hours</h3>
          </div>
          <dl className="grid grid-cols-2 gap-x-4 gap-y-1.5 text-sm">
            {WEEK_DAYS.map((day) => {
              const slot = restaurant.opening_hours?.[day];
              return (
                <div key={day} className="contents">
                  <dt className="capitalize text-brand-muted">{day}</dt>
                  <dd className="tabular-price text-right font-medium text-brand-ink">
                    {slot ? (slot.closed ? "Closed" : `${slot.open} – ${slot.close}`) : "—"}
                  </dd>
                </div>
              );
            })}
          </dl>
        </div>
      </section>

      </div>

      <ItemDetailSheet item={selectedItem} onClose={() => setSelectedItem(null)} />
    </div>
  );
}
