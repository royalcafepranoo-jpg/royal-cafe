import { beforeEach, describe, expect, it } from "vitest";

import {
  accessQuery,
  findOrderAccess,
  forgetGuest,
  getGuestDeviceId,
  loadGuestProfile,
  loadRecentOrders,
  rememberOrder,
  saveGuestProfile,
} from "@/lib/guestProfile";

class MemoryStorage {
  private data = new Map<string, string>();
  getItem(k: string) {
    return this.data.has(k) ? this.data.get(k)! : null;
  }
  setItem(k: string, v: string) {
    this.data.set(k, String(v));
  }
  removeItem(k: string) {
    this.data.delete(k);
  }
}

beforeEach(() => {
  (globalThis as unknown as { localStorage: MemoryStorage }).localStorage = new MemoryStorage();
});

const order = (n: string, extra: object = {}) => ({
  orderNumber: n,
  orderType: "DINE_IN" as const,
  placedAt: "2026-12-15T12:00:00Z",
  totalPaise: 30000,
  lines: [],
  ...extra,
});

describe("guest profile", () => {
  it("remembers details and keeps a saved phone when a table order leaves it blank", () => {
    saveGuestProfile({ name: "Riya", phone: "9876543210", addressLine1: "Flat 4" });
    saveGuestProfile({ name: "Riya S", phone: "" });
    const p = loadGuestProfile();
    expect(p?.name).toBe("Riya S");
    expect(p?.phone).toBe("9876543210");
    expect(p?.addressLine1).toBe("Flat 4");
  });

  it("forgets everything on request", () => {
    saveGuestProfile({ name: "Riya" });
    rememberOrder(order("A"));
    forgetGuest();
    expect(loadGuestProfile()).toBeNull();
    expect(loadRecentOrders()).toEqual([]);
  });
});

describe("recent orders", () => {
  it("keeps the newest five, newest first, without duplicates", () => {
    for (const n of ["A", "B", "C", "D", "E", "F"]) rememberOrder(order(n));
    rememberOrder(order("D"));
    expect(loadRecentOrders().map((o) => o.orderNumber)).toEqual(["D", "F", "E", "C", "B"]);
  });

  it("prefers the tracking token over the phone", () => {
    rememberOrder(order("T", { token: "tok_1234567890abcdef", phone: "9876543210" }));
    rememberOrder(order("P", { phone: "9876543210" }));
    expect(findOrderAccess("T")).toEqual({ token: "tok_1234567890abcdef" });
    expect(findOrderAccess("P")).toEqual({ phone: "9876543210" });
    expect(findOrderAccess("missing")).toBeNull();
    expect(accessQuery({ token: "abc", phone: "1" })).toBe("token=abc");
  });
});

describe("guest device id", () => {
  it("stays the same on this device until the guest says Not you?", () => {
    const first = getGuestDeviceId();
    expect(first && first.length).toBeGreaterThanOrEqual(8);
    expect(getGuestDeviceId()).toBe(first);
    forgetGuest();
    expect(getGuestDeviceId()).not.toBe(first);
  });
});
