import type { CartItem, OrderType } from "@/types/api";

/**
 * Remembers returning guests on their own device (localStorage only, nothing
 * is sent anywhere): contact details to pre-fill checkout, and recent orders
 * for tracking and "Order again".
 */

const PROFILE_KEY = "restaurant_guest_profile_v1";
const RECENT_KEY = "restaurant_recent_orders_v1";
const MAX_RECENT = 5;
const DEVICE_KEY = "restaurant_guest_device_v1";

export interface GuestProfile {
  name: string;
  phone: string;
  email: string;
  addressLine1: string;
  addressLine2: string;
  landmark: string;
  city: string;
  pincode: string;
}

export interface RecentOrder {
  orderNumber: string;
  orderType: OrderType;
  placedAt: string;
  totalPaise: number;
  /** One of these proves the order is ours when tracking it. */
  phone?: string;
  token?: string;
  /** Cart lines as they were, so "Order again" can refill the cart. */
  lines: CartItem[];
}

export interface OrderAccess {
  phone?: string;
  token?: string;
}

const EMPTY_PROFILE: GuestProfile = {
  name: "",
  phone: "",
  email: "",
  addressLine1: "",
  addressLine2: "",
  landmark: "",
  city: "",
  pincode: "",
};

function readJson<T>(key: string): T | null {
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : null;
  } catch {
    return null;
  }
}

function writeJson(key: string, value: unknown) {
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // Storage full or blocked (private mode): remembering is best-effort.
  }
}

export function loadGuestProfile(): GuestProfile | null {
  const saved = readJson<Partial<GuestProfile>>(PROFILE_KEY);
  if (!saved || typeof saved !== "object") return null;
  return { ...EMPTY_PROFILE, ...saved };
}

/**
 * Merges the filled-in fields into the saved profile. Blank fields keep the
 * saved value, so a table order without a phone doesn't erase the phone
 * remembered from an earlier delivery order.
 */
export function saveGuestProfile(update: Partial<GuestProfile>) {
  const current = loadGuestProfile() ?? EMPTY_PROFILE;
  const next = { ...current };
  for (const [k, v] of Object.entries(update) as [keyof GuestProfile, string | undefined][]) {
    if (typeof v === "string" && v.trim()) next[k] = v.trim();
  }
  writeJson(PROFILE_KEY, next);
}

/**
 * Random id for this browser, sent with orders so the restaurant can see a
 * guest's repeat visits even when they don't give a phone number. It holds
 * nothing personal. Returns undefined if storage is unavailable.
 */
export function getGuestDeviceId(): string | undefined {
  try {
    const existing = localStorage.getItem(DEVICE_KEY);
    if (existing && existing.length >= 8) return existing;
    const id =
      typeof crypto !== "undefined" && "randomUUID" in crypto
        ? crypto.randomUUID()
        : `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 12)}`;
    localStorage.setItem(DEVICE_KEY, id);
    return id;
  } catch {
    return undefined;
  }
}

export function forgetGuest() {
  try {
    localStorage.removeItem(PROFILE_KEY);
    localStorage.removeItem(RECENT_KEY);
    // "Not you?" means a different person: start a fresh visit history too.
    localStorage.removeItem(DEVICE_KEY);
  } catch {
    // ignore
  }
}

export function loadRecentOrders(): RecentOrder[] {
  const list = readJson<RecentOrder[]>(RECENT_KEY);
  return Array.isArray(list) ? list.filter((o) => o && typeof o.orderNumber === "string") : [];
}

export function rememberOrder(order: RecentOrder) {
  const rest = loadRecentOrders().filter((o) => o.orderNumber !== order.orderNumber);
  writeJson(RECENT_KEY, [order, ...rest].slice(0, MAX_RECENT));
}

/** How this device can prove it owns an order, from what it remembered. */
export function findOrderAccess(orderNumber: string): OrderAccess | null {
  const hit = loadRecentOrders().find((o) => o.orderNumber === orderNumber);
  if (!hit) return null;
  if (hit.token) return { token: hit.token };
  if (hit.phone) return { phone: hit.phone };
  return null;
}

/** Query string for the tracking page link: token first, phone otherwise. */
export function accessQuery(access: OrderAccess): string {
  const qs = new URLSearchParams();
  if (access.token) qs.set("token", access.token);
  else if (access.phone) qs.set("phone", access.phone);
  return qs.toString();
}
