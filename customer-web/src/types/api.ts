export type DietaryType = "VEG" | "NON_VEG" | "EGG" | "NONE";
export type OrderType = "DINE_IN" | "DELIVERY" | "TAKEAWAY";
export type PaymentMethod = "ONLINE" | "COD";

export interface OpeningHourSlot {
  open: string;
  close: string;
  closed: boolean;
}

export interface RestaurantConfig {
  id: string;
  slug: string;
  name: string;
  description: string | null;
  logo_url: string | null;
  banner_url: string | null;
  phone: string | null;
  email: string | null;
  address_line: string | null;
  latitude: number | null;
  longitude: number | null;
  opening_hours: Record<string, OpeningHourSlot>;
  theme_config: {
    primary_color?: string;
    accent_color?: string;
    surface_color?: string;
  };
  tax_config: {
    tax_enabled?: boolean;
    tax_rate_bps?: number;
    tax_label?: string;
  };
  delivery_enabled: boolean;
  takeaway_enabled: boolean;
  dine_in_enabled: boolean;
  cod_enabled: boolean;
  online_payment_enabled: boolean;
  is_accepting_orders: boolean;
  map_config: {
    provider: string;
    public_api_key: string;
  };
}

export interface Category {
  id: string;
  name: string;
  description: string | null;
  sort_order: number;
  is_active: boolean;
}

export interface ItemVariant {
  id: string;
  name: string;
  price_delta_paise: number;
  is_default: boolean;
  is_available: boolean;
}

export interface ItemAddon {
  id: string;
  name: string;
  price_paise: number;
  is_available: boolean;
}

export interface MenuItem {
  id: string;
  category_id: string;
  name: string;
  description: string | null;
  image_url: string | null;
  base_price_paise: number;
  dietary_type: DietaryType;
  is_available: boolean;
  is_featured: boolean;
  sort_order: number;
  variants: ItemVariant[];
  addons: ItemAddon[];
}

export interface PublicMenuResponse {
  categories: Category[];
  items: MenuItem[];
}

/** Last known storefront data, served by the website itself. */
export interface StorefrontSnapshot {
  restaurant: RestaurantConfig;
  menu: PublicMenuResponse;
}

export interface CartAddonSelection {
  id: string;
  name: string;
  price_paise: number;
}

export interface CartItem {
  key: string;
  menu_item_id: string;
  item_name: string;
  image_url: string | null;
  dietary_type: DietaryType;
  variant_id: string | null;
  variant_name: string | null;
  unit_price_paise: number;
  addons: CartAddonSelection[];
  quantity: number;
  special_instructions: string;
}

export interface CartQuoteResponse {
  items: Array<{
    menu_item_id: string;
    item_name: string;
    variant_id: string | null;
    variant_name: string | null;
    unit_price_paise: number;
    addons: CartAddonSelection[];
    quantity: number;
    line_total_paise: number;
    special_instructions: string | null;
  }>;
  subtotal_paise: number;
  tax_label: string;
  tax_rate_bps: number;
  tax_paise: number;
  delivery_fee_paise: number;
  discount_paise: number;
  total_paise: number;
  delivery_zone_id: string | null;
  delivery_zone_name: string | null;
}

export interface OrderItemSnapshot {
  id: string;
  menu_item_id: string;
  item_name_snapshot: string;
  variant_id: string | null;
  variant_name_snapshot: string | null;
  unit_price_paise: number;
  addons_snapshot: Array<{ id: string; name: string; price_paise: number }>;
  quantity: number;
  line_total_paise: number;
  special_instructions: string | null;
}

export interface OrderStatusStep {
  id: string;
  from_status: string | null;
  to_status: string;
  note: string | null;
  created_at: string;
}

export interface PublicOrder {
  id: string;
  order_number: string;
  order_type: OrderType;
  status: string;
  customer_name: string;
  /** Empty for table orders placed without a phone. */
  customer_phone: string;
  /** Lets this device track the order without a phone number. */
  tracking_token?: string | null;
  table_number: string | null;
  delivery_address_snapshot: Record<string, unknown> | null;
  subtotal_paise: number;
  tax_paise: number;
  delivery_fee_paise: number;
  discount_paise: number;
  total_paise: number;
  payment_method: PaymentMethod;
  payment_status: string;
  special_instructions: string | null;
  estimated_prep_minutes: number | null;
  rejection_reason: string | null;
  created_at: string;
  accepted_at: string | null;
  ready_at: string | null;
  completed_at: string | null;
  items: OrderItemSnapshot[];
  status_history: OrderStatusStep[];
}

export interface PublicQRResolution {
  restaurant: RestaurantConfig;
  table_id: string;
  table_number: string;
  table_label: string | null;
  qr_token: string;
}

export interface GeoJSONPolygon {
  type: "Polygon";
  coordinates: number[][][];
}

export interface PublicDeliveryZone {
  id: string;
  name: string;
  zone_type?: "POLYGON" | "ROAD_CORRIDOR";
  boundary: GeoJSONPolygon;
  target_latitude?: number | null;
  target_longitude?: number | null;
  corridor_radius_meters?: number | null;
  road_distance_meters?: number | null;
  route_coordinates?: number[][] | null;
  road_available?: boolean;
  delivery_fee_paise: number;
  min_order_paise: number;
  estimated_delivery_minutes: number | null;
  is_active: boolean;
}

export interface DeliveryCheckResponse {
  eligible: boolean;
  zone_id: string | null;
  zone_name: string | null;
  delivery_place?: string | null;
  delivery_fee_paise: number;
  min_order_paise: number;
  estimated_delivery_minutes: number | null;
  road_verified?: boolean | null;
  road_distance_meters?: number | null;
  reason: string | null;
}

export interface CreatePaymentOrderResponse {
  order_id: string;
  order_number: string;
  provider: string;
  key_id: string;
  provider_order_id: string;
  amount_paise: number;
  currency: string;
  mock_sandbox: boolean;
}

export interface PaymentStatusResponse {
  order_id: string;
  order_number: string;
  payment_method: string;
  order_payment_status: string;
  transaction_status: string;
  provider: string;
  provider_order_id: string | null;
  provider_payment_id: string | null;
}

export interface SandboxSimulateResponse {
  order_id: string;
  provider_order_id: string;
  provider_payment_id: string | null;
  provider_signature: string | null;
  outcome: string;
  details: Record<string, unknown>;
}
