import { describe, expect, it } from "vitest";

import {
  buildCartItemKey,
  computeCartLineTotalPaise,
  computeCartSubtotalPaise,
  formatINR,
  resolveMediaUrl,
} from "@/lib/format";
import type { CartItem } from "@/types/api";

describe("format and cart calculation helpers", () => {
  it("formats paise into Indian Rupee currency cleanly", () => {
    expect(formatINR(28000)).toBe("₹280");
    expect(formatINR(12550)).toBe("₹125.50");
  });

  it("serves bundled dish photos from the website and uploads from the API", () => {
    expect(resolveMediaUrl("/menu-photos/a.jpg", "x")).toBe("/menu-photos/a.jpg");
    expect(resolveMediaUrl("/uploads/a.jpg", "x")).toMatch(/^https?:\/\/.+\/uploads\/a\.jpg$/);
  });

  it("computes line total and subtotal across variants and add-ons", () => {
    const items: CartItem[] = [
      {
        key: buildCartItemKey("item-1", "var-1", ["add-2", "add-1"], "Less spicy"),
        menu_item_id: "item-1",
        item_name: "Butter Chicken",
        image_url: null,
        dietary_type: "NON_VEG",
        variant_id: "var-1",
        variant_name: "Full",
        unit_price_paise: 45000,
        addons: [
          { id: "add-1", name: "Extra Butter", price_paise: 3500 },
          { id: "add-2", name: "Garlic Dip", price_paise: 1500 },
        ],
        quantity: 2,
        special_instructions: "Less spicy",
      },
    ];

    expect(computeCartLineTotalPaise(items[0])).toBe(100000);
    expect(computeCartSubtotalPaise(items)).toBe(100000);
  });

  it("generates order-independent addon keys for identical selections", () => {
    const keyA = buildCartItemKey("item-1", null, ["b", "a"], " mild ");
    const keyB = buildCartItemKey("item-1", null, ["a", "b"], "mild");
    expect(keyA).toBe(keyB);
  });
});
