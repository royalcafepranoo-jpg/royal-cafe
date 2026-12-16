import type {
  CartItem,
  CartQuoteResponse,
  CreatePaymentOrderResponse,
  DeliveryCheckResponse,
  MenuItem,
  OrderType,
  PaymentMethod,
  PaymentStatusResponse,
  PublicDeliveryZone,
  PublicMenuResponse,
  PublicOrder,
  PublicQRResolution,
  RestaurantConfig,
  SandboxSimulateResponse,
} from "@/types/api";
import { accessQuery, type OrderAccess } from "@/lib/guestProfile";

const API_BASE_URL =
  process.env.NEXT_PUBLIC_API_BASE_URL?.replace(/\/$/, "") ?? "http://localhost:8000/api/v1";

export class ApiError extends Error {
  code: string;
  status: number;

  constructor(code: string, message: string, status: number) {
    super(message);
    this.code = code;
    this.status = status;
  }
}

async function requestJson<T>(path: string, init?: RequestInit): Promise<T> {
  const response = await fetch(`${API_BASE_URL}${path}`, {
    ...init,
    headers: {
      "Content-Type": "application/json",
      ...(init?.headers ?? {}),
    },
    cache: "no-store",
  });

  if (!response.ok) {
    let code = "REQUEST_FAILED";
    let message = `Request failed (${response.status})`;
    try {
      const data = await response.json();
      if (data?.error?.message) {
        code = data.error.code ?? code;
        message = data.error.message;
      }
    } catch {
      // Non-JSON error body
    }
    throw new ApiError(code, message, response.status);
  }

  return (await response.json()) as T;
}

export async function fetchRestaurant(): Promise<RestaurantConfig> {
  return requestJson<RestaurantConfig>("/public/restaurant");
}

export async function fetchPublicMenu(params?: {
  categoryId?: string;
  search?: string;
  dietary?: string;
  featured?: boolean;
}): Promise<PublicMenuResponse> {
  const query = new URLSearchParams();
  if (params?.categoryId) query.set("category_id", params.categoryId);
  if (params?.search) query.set("search", params.search);
  if (params?.dietary) query.set("dietary", params.dietary);
  if (params?.featured !== undefined) query.set("featured", String(params.featured));
  const qs = query.toString();
  return requestJson<PublicMenuResponse>(`/public/menu${qs ? `?${qs}` : ""}`);
}

export async function fetchMenuItem(itemId: string): Promise<MenuItem> {
  return requestJson<MenuItem>(`/public/menu/${itemId}`);
}

export async function quoteCart(params: {
  orderType: OrderType;
  items: CartItem[];
  latitude?: number | null;
  longitude?: number | null;
}): Promise<CartQuoteResponse> {
  return requestJson<CartQuoteResponse>("/public/cart/quote", {
    method: "POST",
    body: JSON.stringify({
      order_type: params.orderType,
      latitude: params.latitude ?? null,
      longitude: params.longitude ?? null,
      items: params.items.map((item) => ({
        menu_item_id: item.menu_item_id,
        variant_id: item.variant_id,
        addon_ids: item.addons.map((a) => a.id),
        quantity: item.quantity,
        special_instructions: item.special_instructions || null,
      })),
    }),
  });
}

export interface CreateOrderPayload {
  orderType: OrderType;
  paymentMethod: PaymentMethod;
  /** Optional for table (dine-in) orders. */
  customerName: string;
  /** Optional for table (dine-in) orders. */
  customerPhone: string;
  customerEmail?: string;
  qrToken?: string | null;
  /** Anonymous id of this browser, for the owner's repeat-visit count. */
  guestDeviceId?: string;
  deliveryAddress?: {
    address_line1: string;
    address_line2?: string;
    landmark?: string;
    city?: string;
    pincode?: string;
    delivery_place?: string;
    latitude?: number | null;
    longitude?: number | null;
  } | null;
  specialInstructions?: string;
  items: CartItem[];
  idempotencyKey: string;
}

export async function createOrder(payload: CreateOrderPayload): Promise<PublicOrder> {
  return requestJson<PublicOrder>("/public/orders", {
    method: "POST",
    headers: {
      "Idempotency-Key": payload.idempotencyKey,
    },
    body: JSON.stringify({
      order_type: payload.orderType,
      payment_method: payload.paymentMethod,
      customer_name: payload.customerName || null,
      customer_phone: payload.customerPhone || null,
      customer_email: payload.customerEmail || null,
      qr_token: payload.qrToken || null,
      guest_device_id: payload.guestDeviceId || null,
      delivery_address: payload.deliveryAddress ?? null,
      special_instructions: payload.specialInstructions || null,
      items: payload.items.map((item) => ({
        menu_item_id: item.menu_item_id,
        variant_id: item.variant_id,
        addon_ids: item.addons.map((a) => a.id),
        quantity: item.quantity,
        special_instructions: item.special_instructions || null,
      })),
    }),
  });
}

export async function fetchOrderTracking(
  orderNumber: string,
  access: OrderAccess,
): Promise<PublicOrder> {
  const qs = accessQuery(access);
  return requestJson<PublicOrder>(`/public/orders/${encodeURIComponent(orderNumber)}?${qs}`);
}

export async function resolveQrToken(token: string): Promise<PublicQRResolution> {
  return requestJson<PublicQRResolution>(`/public/qr/${encodeURIComponent(token)}`);
}

export async function fetchPublicDeliveryZones(): Promise<PublicDeliveryZone[]> {
  return requestJson<PublicDeliveryZone[]>("/public/delivery/zones");
}

export async function checkDeliveryEligibility(
  latitude: number,
  longitude: number,
): Promise<DeliveryCheckResponse> {
  return requestJson<DeliveryCheckResponse>("/public/delivery/check", {
    method: "POST",
    body: JSON.stringify({ latitude, longitude }),
  });
}

export function buildOrderWebSocketUrl(orderNumber: string, access: OrderAccess): string {
  const wsBase = API_BASE_URL.replace(/^http/i, "ws");
  const qs = accessQuery(access);
  return `${wsBase}/ws/orders/${encodeURIComponent(orderNumber)}?${qs}`;
}

export async function createPaymentOrder(orderId: string): Promise<CreatePaymentOrderResponse> {
  return requestJson<CreatePaymentOrderResponse>("/payments/create-order", {
    method: "POST",
    body: JSON.stringify({ order_id: orderId }),
  });
}

export async function verifyOnlinePayment(params: {
  orderId: string;
  providerOrderId: string;
  providerPaymentId: string;
  providerSignature: string;
}): Promise<PaymentStatusResponse> {
  return requestJson<PaymentStatusResponse>("/payments/verify", {
    method: "POST",
    body: JSON.stringify({
      order_id: params.orderId,
      provider_order_id: params.providerOrderId,
      provider_payment_id: params.providerPaymentId,
      provider_signature: params.providerSignature,
    }),
  });
}

export async function simulateSandboxPayment(
  orderId: string,
  outcome: "success" | "failure",
): Promise<SandboxSimulateResponse> {
  return requestJson<SandboxSimulateResponse>("/payments/sandbox-simulate", {
    method: "POST",
    body: JSON.stringify({ order_id: orderId, outcome }),
  });
}
