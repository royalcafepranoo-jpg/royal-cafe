# Database Schema Design (PostgreSQL + PostGIS)

## 1. Conventions
- **Engine**: PostgreSQL 16 with `postgis` and `pgcrypto` extensions enabled.
- **Primary Keys**: `UUID` (`gen_random_uuid()`), preventing enumeration across orders, customers, and tables.
- **Timestamps**: `TIMESTAMPTZ` (`created_at`, `updated_at`) in UTC.
- **Soft Deletes**: `deleted_at TIMESTAMPTZ NULL` on business entities (`users`, `categories`, `menu_items`, `restaurant_tables`, `delivery_zones`, `customers`) so historical orders remain referentially intact.
- **Money**: Integer paise (`BIGINT` or `INTEGER`, suffix `_paise`) to avoid floating-point errors.
- **Multi-Tenant Readiness**: `restaurant_id UUID NOT NULL REFERENCES restaurants(id)` on all domain tables.
- **Geospatial SRID**: WGS 84 (`SRID 4326`) with `GEOGRAPHY` / `GEOMETRY(Polygon, 4326)` and `GIST` spatial indexes.

---

## 2. Entity Relationship Overview

```mermaid
erDiagram
    restaurants ||--o{ users : employs
    restaurants ||--o{ categories : has
    categories ||--o{ menu_items : contains
    menu_items ||--o{ item_variants : offers
    menu_items ||--o{ item_addons : offers
    restaurants ||--o{ restaurant_tables : owns
    restaurant_tables ||--o{ qr_codes : mapped_by
    restaurants ||--o{ customers : serves
    customers ||--o{ customer_addresses : saves
    restaurants ||--o{ delivery_zones : defines
    restaurants ||--o{ orders : receives
    customers ||--o{ orders : places
    restaurant_tables ||--o{ orders : associated_with
    orders ||--|{ order_items : contains
    orders ||--o{ payments : settled_by
    orders ||--o{ delivery_assignments : dispatched_via
    orders ||--|{ order_status_history : tracks
    restaurants ||--o{ notifications : sends
    restaurants ||--o{ audit_logs : records
```

---

## 3. Table Specifications (18 Core Tables)

### 3.1 `restaurants`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `slug` | `VARCHAR(80)` | `UNIQUE NOT NULL` | e.g., `default-restaurant` |
| `name` | `VARCHAR(160)` | `NOT NULL` | Configurable client name (neutral default initially) |
| `description` | `TEXT` | | |
| `logo_url` | `VARCHAR(500)` | | |
| `banner_url` | `VARCHAR(500)` | | |
| `phone` | `VARCHAR(20)` | | Contact phone |
| `email` | `VARCHAR(160)` | | Contact email |
| `address_line` | `TEXT` | | Physical restaurant address |
| `location` | `GEOGRAPHY(Point, 4326)` | `GIST` index | Restaurant lat/lng |
| `opening_hours` | `JSONB` | `NOT NULL DEFAULT '{}'` | Day-wise open/close slots |
| `theme_config` | `JSONB` | `NOT NULL DEFAULT '{}'` | Configurable colors/branding |
| `tax_config` | `JSONB` | `NOT NULL DEFAULT '{"tax_enabled": false, "tax_rate_bps": 0, "tax_label": "GST"}'` | Configurable basis points (no hardcoded GST rate) |
| `delivery_enabled` | `BOOLEAN` | `NOT NULL DEFAULT true` | Master delivery toggle |
| `takeaway_enabled` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `dine_in_enabled` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `cod_enabled` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `online_payment_enabled` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `is_accepting_orders` | `BOOLEAN` | `NOT NULL DEFAULT true` | Emergency store pause |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### 3.2 `users`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `full_name` | `VARCHAR(120)` | `NOT NULL` | |
| `email` | `VARCHAR(160)` | `UNIQUE NOT NULL` | |
| `phone` | `VARCHAR(20)` | | |
| `password_hash` | `VARCHAR(255)` | `NOT NULL` | Argon2id hash |
| `role` | `VARCHAR(32)` | `NOT NULL` | `OWNER`, `MANAGER`, `STAFF`, `DELIVERY_PARTNER` |
| `fcm_tokens` | `JSONB` | `NOT NULL DEFAULT '[]'` | Active device FCM registration tokens |
| `is_active` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `password_reset_token_hash` | `VARCHAR(255)` | | For password recovery |
| `password_reset_expires_at` | `TIMESTAMPTZ` | | |
| `last_login_at` | `TIMESTAMPTZ` | | |
| `created_at`, `updated_at`, `deleted_at` | `TIMESTAMPTZ` | | |

### 3.3 `customers`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `name` | `VARCHAR(120)` | `NOT NULL` | Guest checkout name |
| `phone` | `VARCHAR(20)` | `NOT NULL` | Normalized E.164 / Indian mobile |
| `email` | `VARCHAR(160)` | `NULL` | Optional |
| `created_at`, `updated_at`, `deleted_at` | `TIMESTAMPTZ` | | |
- **Unique Index**: `(restaurant_id, phone) WHERE deleted_at IS NULL`

### 3.4 `customer_addresses`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `customer_id` | `UUID` | FK → `customers(id)`, `NOT NULL` | |
| `label` | `VARCHAR(60)` | | e.g., Home, Work |
| `address_line1` | `VARCHAR(255)` | `NOT NULL` | |
| `address_line2` | `VARCHAR(255)` | | |
| `landmark` | `VARCHAR(160)` | | |
| `city` | `VARCHAR(100)` | | |
| `pincode` | `VARCHAR(12)` | | |
| `location` | `GEOGRAPHY(Point, 4326)` | `NOT NULL`, `GIST` index | Exact delivery pin |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### 3.5 `categories`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `name` | `VARCHAR(100)` | `NOT NULL` | |
| `description` | `TEXT` | | |
| `sort_order` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `is_active` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `created_at`, `updated_at`, `deleted_at` | `TIMESTAMPTZ` | | |
- **Index**: `(restaurant_id, sort_order)`

### 3.6 `menu_items`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `category_id` | `UUID` | FK → `categories(id)`, `NOT NULL` | |
| `name` | `VARCHAR(140)` | `NOT NULL` | |
| `description` | `TEXT` | | |
| `image_url` | `VARCHAR(500)` | | |
| `base_price_paise` | `INTEGER` | `NOT NULL CHECK (base_price_paise >= 0)` | Base price in paise |
| `dietary_type` | `VARCHAR(16)` | `NOT NULL DEFAULT 'NONE'` | `VEG`, `NON_VEG`, `EGG`, `NONE` |
| `is_available` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `is_featured` | `BOOLEAN` | `NOT NULL DEFAULT false` | Homepage featured/popular |
| `sort_order` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `created_at`, `updated_at`, `deleted_at` | `TIMESTAMPTZ` | | |
- **Indexes**: `(restaurant_id, category_id, is_available)`, `(restaurant_id, is_featured)`

### 3.7 `item_variants`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `menu_item_id` | `UUID` | FK → `menu_items(id)`, `NOT NULL` | |
| `name` | `VARCHAR(80)` | `NOT NULL` | e.g., Half, Full, Regular, Large |
| `price_delta_paise` | `INTEGER` | `NOT NULL DEFAULT 0` | Added to `base_price_paise` |
| `is_default` | `BOOLEAN` | `NOT NULL DEFAULT false` | |
| `is_available` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### 3.8 `item_addons`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `menu_item_id` | `UUID` | FK → `menu_items(id)`, `NOT NULL` | |
| `name` | `VARCHAR(80)` | `NOT NULL` | e.g., Extra Cheese |
| `price_paise` | `INTEGER` | `NOT NULL CHECK (price_paise >= 0)` | |
| `is_available` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### 3.9 `restaurant_tables`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `table_number` | `VARCHAR(30)` | `NOT NULL` | e.g., `Table 1`, `T-02` |
| `label` | `VARCHAR(80)` | | Optional zone/floor note |
| `capacity` | `INTEGER` | `NOT NULL DEFAULT 4` | |
| `is_active` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `created_at`, `updated_at`, `deleted_at` | `TIMESTAMPTZ` | | |
- **Unique Index**: `(restaurant_id, table_number) WHERE deleted_at IS NULL`

### 3.10 `qr_codes`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `table_id` | `UUID` | FK → `restaurant_tables(id)`, `NOT NULL` | |
| `token` | `VARCHAR(64)` | `UNIQUE NOT NULL` | Cryptographically random URL-safe token |
| `is_active` | `BOOLEAN` | `NOT NULL DEFAULT true` | Can revoke/rotate per table |
| `last_scanned_at` | `TIMESTAMPTZ` | | |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### 3.11 `delivery_zones`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `name` | `VARCHAR(100)` | `NOT NULL` | e.g., Primary Zone |
| `boundary` | `GEOMETRY(Polygon, 4326)` | `NOT NULL`, `GIST` index | Owner-drawn polygon |
| `delivery_fee_paise` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK (delivery_fee_paise >= 0)` | |
| `min_order_paise` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK (min_order_paise >= 0)` | |
| `estimated_delivery_minutes` | `INTEGER` | | |
| `is_active` | `BOOLEAN` | `NOT NULL DEFAULT true` | |
| `created_at`, `updated_at`, `deleted_at` | `TIMESTAMPTZ` | | |

### 3.12 `orders`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `order_number` | `VARCHAR(32)` | `UNIQUE NOT NULL` | Human-readable e.g. `ORD-20261207-0001` |
| `idempotency_key` | `VARCHAR(64)` | `NOT NULL` | Duplicate submission guard |
| `customer_id` | `UUID` | FK → `customers(id)`, `NOT NULL` | |
| `table_id` | `UUID` | FK → `restaurant_tables(id)`, `NULL` | Required if `DINE_IN` |
| `delivery_zone_id` | `UUID` | FK → `delivery_zones(id)`, `NULL` | Required if `DELIVERY` |
| `order_type` | `VARCHAR(20)` | `NOT NULL` | `DINE_IN`, `DELIVERY`, `TAKEAWAY` |
| `status` | `VARCHAR(24)` | `NOT NULL` | `PENDING`, `ACCEPTED`, `PREPARING`, `READY`, `OUT_FOR_DELIVERY`, `DELIVERED`, `COLLECTED`, `SERVED`, `REJECTED`, `CANCELLED` |
| `customer_name` | `VARCHAR(120)` | `NOT NULL` | Snapshot at order time |
| `customer_phone` | `VARCHAR(20)` | `NOT NULL` | Snapshot at order time |
| `delivery_address_snapshot` | `JSONB` | `NULL` | Address text + lat/lng snapshot |
| `delivery_point` | `GEOGRAPHY(Point, 4326)` | `NULL` | Verified coordinate |
| `subtotal_paise` | `INTEGER` | `NOT NULL` | Server calculated |
| `tax_paise` | `INTEGER` | `NOT NULL DEFAULT 0` | Server calculated |
| `delivery_fee_paise` | `INTEGER` | `NOT NULL DEFAULT 0` | Server calculated |
| `discount_paise` | `INTEGER` | `NOT NULL DEFAULT 0` | Server calculated |
| `total_paise` | `INTEGER` | `NOT NULL` | Server calculated |
| `payment_method` | `VARCHAR(20)` | `NOT NULL` | `ONLINE`, `COD` |
| `payment_status` | `VARCHAR(24)` | `NOT NULL` | `PENDING`, `PAID`, `FAILED`, `COD_PENDING`, `COD_COLLECTED`, `REFUND_PENDING`, `REFUNDED` |
| `special_instructions` | `TEXT` | | |
| `estimated_prep_minutes` | `INTEGER` | | Set by owner on accept |
| `rejection_reason` | `TEXT` | | Set by owner on reject |
| `accepted_at`, `ready_at`, `completed_at` | `TIMESTAMPTZ` | | |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | |
- **Unique Index**: `(restaurant_id, idempotency_key)`
- **Indexes**: `(restaurant_id, status, created_at DESC)`, `(restaurant_id, created_at DESC)`

### 3.13 `order_items`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `order_id` | `UUID` | FK → `orders(id) ON DELETE CASCADE`, `NOT NULL` | |
| `menu_item_id` | `UUID` | FK → `menu_items(id)`, `NOT NULL` | |
| `item_name_snapshot` | `VARCHAR(140)` | `NOT NULL` | Immutable historical snapshot |
| `variant_id` | `UUID` | FK → `item_variants(id)`, `NULL` | |
| `variant_name_snapshot` | `VARCHAR(80)` | `NULL` | |
| `unit_price_paise` | `INTEGER` | `NOT NULL` | Base + variant snapshot |
| `addons_snapshot` | `JSONB` | `NOT NULL DEFAULT '[]'` | `[{id, name, price_paise}]` |
| `quantity` | `INTEGER` | `NOT NULL CHECK (quantity > 0)` | |
| `line_total_paise` | `INTEGER` | `NOT NULL` | `(unit + addons) * quantity` |
| `special_instructions` | `TEXT` | | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### 3.14 `payments`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `order_id` | `UUID` | FK → `orders(id)`, `NOT NULL` | |
| `provider` | `VARCHAR(32)` | `NOT NULL` | `RAZORPAY`, `MOCK`, `COD` |
| `method` | `VARCHAR(20)` | `NOT NULL` | `ONLINE`, `COD` |
| `status` | `VARCHAR(24)` | `NOT NULL` | `CREATED`, `AUTHORIZED`, `CAPTURED`, `FAILED`, `COD_PENDING`, `COD_COLLECTED`, `REFUND_INITIATED`, `REFUNDED` |
| `amount_paise` | `INTEGER` | `NOT NULL` | |
| `currency` | `VARCHAR(8)` | `NOT NULL DEFAULT 'INR'` | |
| `provider_order_id` | `VARCHAR(120)` | `UNIQUE` | e.g., Razorpay `order_...` |
| `provider_payment_id` | `VARCHAR(120)` | `UNIQUE` | e.g., Razorpay `pay_...` |
| `provider_signature` | `VARCHAR(255)` | | Verified HMAC signature |
| `refund_id` | `VARCHAR(120)` | | |
| `refund_amount_paise` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `failure_reason` | `TEXT` | | |
| `raw_payload` | `JSONB` | | Sanitized gateway payload |
| `collected_by_user_id` | `UUID` | FK → `users(id)`, `NULL` | For COD collection |
| `collected_at` | `TIMESTAMPTZ` | | |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### 3.15 `delivery_assignments`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `order_id` | `UUID` | FK → `orders(id)`, `UNIQUE NOT NULL` | |
| `assigned_user_id` | `UUID` | FK → `users(id)`, `NULL` | Optional internal rider |
| `driver_name` | `VARCHAR(120)` | | External/ad-hoc rider name |
| `driver_phone` | `VARCHAR(20)` | | |
| `status` | `VARCHAR(24)` | `NOT NULL DEFAULT 'PENDING'` | `PENDING`, `ASSIGNED`, `OUT_FOR_DELIVERY`, `DELIVERED`, `FAILED` |
| `dispatched_at`, `delivered_at` | `TIMESTAMPTZ` | | |
| `notes` | `TEXT` | | |
| `created_at`, `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### 3.16 `order_status_history`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `order_id` | `UUID` | FK → `orders(id) ON DELETE CASCADE`, `NOT NULL` | |
| `from_status` | `VARCHAR(24)` | `NULL` | Null on initial creation |
| `to_status` | `VARCHAR(24)` | `NOT NULL` | |
| `changed_by_user_id` | `UUID` | FK → `users(id)`, `NULL` | Null for system/customer |
| `note` | `TEXT` | | Prep time / rejection reason |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL` | Immutable log |

### 3.17 `notifications`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `order_id` | `UUID` | FK → `orders(id)`, `NULL` | |
| `recipient_user_id` | `UUID` | FK → `users(id)`, `NULL` | |
| `channel` | `VARCHAR(20)` | `NOT NULL` | `FCM`, `WEBSOCKET` |
| `event_type` | `VARCHAR(40)` | `NOT NULL` | e.g., `NEW_ORDER`, `PAYMENT_FAILED` |
| `title` | `VARCHAR(160)` | `NOT NULL` | |
| `body` | `TEXT` | `NOT NULL` | |
| `payload` | `JSONB` | `NOT NULL DEFAULT '{}'` | |
| `status` | `VARCHAR(20)` | `NOT NULL DEFAULT 'PENDING'` | `PENDING`, `SENT`, `FAILED`, `ACKED` |
| `attempts` | `INTEGER` | `NOT NULL DEFAULT 0` | Retry tracking |
| `last_error` | `TEXT` | | |
| `sent_at`, `acknowledged_at`, `created_at` | `TIMESTAMPTZ` | | |

### 3.18 `audit_logs`
| Column | Type | Constraints | Notes |
|---|---|---|---|
| `id` | `UUID` | PK | |
| `restaurant_id` | `UUID` | FK → `restaurants(id)`, `NOT NULL` | |
| `actor_user_id` | `UUID` | FK → `users(id)`, `NULL` | |
| `actor_type` | `VARCHAR(24)` | `NOT NULL` | `OWNER`, `CUSTOMER`, `SYSTEM`, `WEBHOOK` |
| `action` | `VARCHAR(80)` | `NOT NULL` | e.g., `MENU_ITEM_UPDATED`, `ORDER_REJECTED` |
| `entity_type` | `VARCHAR(60)` | `NOT NULL` | |
| `entity_id` | `VARCHAR(64)` | `NOT NULL` | |
| `metadata` | `JSONB` | `NOT NULL DEFAULT '{}'` | Diff / IP / context |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL` | Immutable |
