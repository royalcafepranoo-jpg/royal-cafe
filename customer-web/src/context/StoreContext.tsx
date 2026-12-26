"use client";

import React, { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";

import { fetchRestaurant, fetchSnapshot, loadWithSnapshot } from "@/lib/api";
import { buildCartItemKey, computeCartSubtotalPaise } from "@/lib/format";
import type {
  CartAddonSelection,
  CartItem,
  MenuItem,
  OrderType,
  RestaurantConfig,
} from "@/types/api";

const CART_STORAGE_KEY = "restaurant_customer_cart_v1";
const ORDER_TYPE_STORAGE_KEY = "restaurant_customer_order_type_v1";
const QR_SESSION_STORAGE_KEY = "restaurant_customer_qr_session_v1";

interface StoreContextValue {
  restaurant: RestaurantConfig | null;
  restaurantLoading: boolean;
  restaurantError: string | null;
  reloadRestaurant: () => Promise<void>;
  items: CartItem[];
  orderType: OrderType;
  setOrderType: (type: OrderType) => void;
  qrToken: string | null;
  tableNumber: string | null;
  setQrSession: (token: string, tableNumber: string, resolvedRestaurant?: RestaurantConfig) => void;
  clearQrSession: () => void;
  addToCart: (params: {
    item: MenuItem;
    variantId?: string | null;
    variantName?: string | null;
    unitPricePaise: number;
    addons: CartAddonSelection[];
    quantity: number;
    specialInstructions?: string;
  }) => void;
  updateQuantity: (key: string, quantity: number) => void;
  removeItem: (key: string) => void;
  clearCart: () => void;
  /** Puts saved cart lines back in the cart ("Order again"), merging repeats. */
  addCartLines: (lines: CartItem[]) => void;
  itemCount: number;
  subtotalPaise: number;
}

const StoreContext = createContext<StoreContextValue | undefined>(undefined);

/** "#946512" or "#963" -> "148 101 18" (the channel format globals.css uses). */
function hexToRgbChannels(hex: string): string | null {
  const clean = hex.trim().replace(/^#/, "");
  const full = clean.length === 3 ? clean.replace(/./g, (c) => c + c) : clean;
  if (!/^[0-9a-f]{6}$/i.test(full)) return null;
  const n = parseInt(full, 16);
  return `${(n >> 16) & 255} ${(n >> 8) & 255} ${n & 255}`;
}

function applyRestaurantTheme(cfg: RestaurantConfig) {
  const root = document.documentElement;
  const overrides: Array<[string, string | undefined]> = [
    ["--brand-primary", cfg.theme_config?.primary_color],
    ["--brand-accent", cfg.theme_config?.accent_color],
    ["--brand-surface", cfg.theme_config?.surface_color],
  ];
  for (const [cssVar, hex] of overrides) {
    const channels = hex ? hexToRgbChannels(hex) : null;
    if (channels) root.style.setProperty(cssVar, channels);
  }
}

export function StoreProvider({ children }: { children: React.ReactNode }) {
  const [restaurant, setRestaurant] = useState<RestaurantConfig | null>(null);
  const [restaurantLoading, setRestaurantLoading] = useState(true);
  const [restaurantError, setRestaurantError] = useState<string | null>(null);
  const [items, setItems] = useState<CartItem[]>([]);
  const [orderType, setOrderTypeState] = useState<OrderType>("DELIVERY");
  const [qrToken, setQrToken] = useState<string | null>(null);
  const [tableNumber, setTableNumber] = useState<string | null>(null);
  const [hydrated, setHydrated] = useState(false);

  const loadRestaurant = useCallback(async () => {
    setRestaurantLoading(true);
    setRestaurantError(null);
    try {
      const saved = fetchSnapshot().then((snapshot) => snapshot?.restaurant ?? null);
      await loadWithSnapshot(fetchRestaurant(), saved, (cfg) => {
        setRestaurant(cfg);
        applyRestaurantTheme(cfg);
        setOrderTypeState((prev) => {
          if (prev === "DINE_IN") return prev;
          if (prev === "DELIVERY" && !cfg.delivery_enabled) {
            return cfg.takeaway_enabled ? "TAKEAWAY" : "DINE_IN";
          }
          if (prev === "TAKEAWAY" && !cfg.takeaway_enabled) {
            return cfg.delivery_enabled ? "DELIVERY" : "DINE_IN";
          }
          return prev;
        });
        setRestaurantLoading(false);
      });
    } catch (err) {
      setRestaurantError(
        err instanceof Error ? err.message : "Unable to connect to restaurant server.",
      );
    } finally {
      setRestaurantLoading(false);
    }
  }, []);

  useEffect(() => {
    loadRestaurant();
    try {
      const rawCart = localStorage.getItem(CART_STORAGE_KEY);
      if (rawCart) {
        const parsed = JSON.parse(rawCart);
        if (Array.isArray(parsed)) setItems(parsed);
      }
      const rawQr = sessionStorage.getItem(QR_SESSION_STORAGE_KEY);
      if (rawQr) {
        const parsedQr = JSON.parse(rawQr) as { token?: string; tableNumber?: string };
        if (parsedQr?.token && parsedQr?.tableNumber) {
          setQrToken(parsedQr.token);
          setTableNumber(parsedQr.tableNumber);
          setOrderTypeState("DINE_IN");
          setHydrated(true);
          return;
        }
      }
      const savedType = localStorage.getItem(ORDER_TYPE_STORAGE_KEY) as OrderType | null;
      if (savedType === "DELIVERY" || savedType === "TAKEAWAY") {
        setOrderTypeState(savedType);
      }
    } catch {
      // Ignore storage read errors
    }
    setHydrated(true);
  }, [loadRestaurant]);

  useEffect(() => {
    if (!hydrated) return;
    try {
      localStorage.setItem(CART_STORAGE_KEY, JSON.stringify(items));
    } catch {
      // Ignore storage quota issues
    }
  }, [items, hydrated]);

  const setOrderType = useCallback((type: OrderType) => {
    setOrderTypeState(type);
    try {
      localStorage.setItem(ORDER_TYPE_STORAGE_KEY, type);
    } catch {
      // Ignore
    }
  }, []);

  const setQrSession = useCallback(
    (token: string, resolvedTableNumber: string, resolvedRestaurant?: RestaurantConfig) => {
      setQrToken(token);
      setTableNumber(resolvedTableNumber);
      setOrderTypeState("DINE_IN");
      if (resolvedRestaurant) {
        setRestaurant(resolvedRestaurant);
        applyRestaurantTheme(resolvedRestaurant);
      }
      try {
        sessionStorage.setItem(
          QR_SESSION_STORAGE_KEY,
          JSON.stringify({ token, tableNumber: resolvedTableNumber }),
        );
      } catch {
        // Ignore
      }
    },
    [],
  );

  const clearQrSession = useCallback(() => {
    setQrToken(null);
    setTableNumber(null);
    setOrderTypeState(restaurant?.delivery_enabled ? "DELIVERY" : "TAKEAWAY");
    try {
      sessionStorage.removeItem(QR_SESSION_STORAGE_KEY);
    } catch {
      // Ignore
    }
  }, [restaurant]);

  const addToCart = useCallback<StoreContextValue["addToCart"]>(
    ({
      item,
      variantId = null,
      variantName = null,
      unitPricePaise,
      addons,
      quantity,
      specialInstructions = "",
    }) => {
      const key = buildCartItemKey(
        item.id,
        variantId,
        addons.map((a) => a.id),
        specialInstructions,
      );

      setItems((prev) => {
        const existingIndex = prev.findIndex((row) => row.key === key);
        if (existingIndex >= 0) {
          const updated = [...prev];
          updated[existingIndex] = {
            ...updated[existingIndex],
            quantity: Math.min(50, updated[existingIndex].quantity + quantity),
          };
          return updated;
        }
        return [
          ...prev,
          {
            key,
            menu_item_id: item.id,
            item_name: item.name,
            image_url: item.image_url,
            dietary_type: item.dietary_type,
            variant_id: variantId,
            variant_name: variantName,
            unit_price_paise: unitPricePaise,
            addons,
            quantity,
            special_instructions: specialInstructions.trim(),
          },
        ];
      });
    },
    [],
  );

  const updateQuantity = useCallback((key: string, quantity: number) => {
    setItems((prev) =>
      quantity <= 0
        ? prev.filter((item) => item.key !== key)
        : prev.map((item) =>
            item.key === key ? { ...item, quantity: Math.min(50, quantity) } : item,
          ),
    );
  }, []);

  const removeItem = useCallback((key: string) => {
    setItems((prev) => prev.filter((item) => item.key !== key));
  }, []);

  const clearCart = useCallback(() => {
    setItems([]);
  }, []);

  const addCartLines = useCallback((lines: CartItem[]) => {
    setItems((prev) => {
      const next = [...prev];
      for (const line of lines) {
        const existing = next.findIndex((i) => i.key === line.key);
        if (existing >= 0) {
          next[existing] = {
            ...next[existing],
            quantity: Math.min(50, next[existing].quantity + line.quantity),
          };
        } else {
          next.push({ ...line });
        }
      }
      return next;
    });
  }, []);

  const itemCount = useMemo(
    () => items.reduce((total, item) => total + item.quantity, 0),
    [items],
  );
  const subtotalPaise = useMemo(() => computeCartSubtotalPaise(items), [items]);

  const value = useMemo<StoreContextValue>(
    () => ({
      restaurant,
      restaurantLoading,
      restaurantError,
      reloadRestaurant: loadRestaurant,
      items,
      orderType,
      setOrderType,
      qrToken,
      tableNumber,
      setQrSession,
      clearQrSession,
      addToCart,
      updateQuantity,
      removeItem,
      clearCart,
      addCartLines,
      itemCount,
      subtotalPaise,
    }),
    [
      restaurant,
      restaurantLoading,
      restaurantError,
      loadRestaurant,
      items,
      orderType,
      setOrderType,
      qrToken,
      tableNumber,
      setQrSession,
      clearQrSession,
      addToCart,
      updateQuantity,
      removeItem,
      clearCart,
      addCartLines,
      itemCount,
      subtotalPaise,
    ],
  );

  return <StoreContext.Provider value={value}>{children}</StoreContext.Provider>;
}

export function useStore(): StoreContextValue {
  const ctx = useContext(StoreContext);
  if (!ctx) {
    throw new Error("useStore must be used inside StoreProvider");
  }
  return ctx;
}
