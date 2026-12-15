# Technical Architecture Document

## 1. System Overview

This system is a production-grade, single-restaurant-first ordering and operations platform designed for an Indian restaurant client, engineered so additional restaurants can be onboarded later via `restaurant_id` scoping without re-architecting the database, APIs, or applications.

### Core Channels & Clients
1. **Customer Web Application (`customer-web/`)**: Mobile-first Next.js (App Router) + React + TypeScript application. Requires no app installation. Supports:
   - **Dine-In (Table QR)**: Unguessable signed/opaque table tokens resolved server-side.
   - **Home Delivery**: Map-based pin drop with backend PostGIS polygon eligibility validation.
   - **Takeaway**: Self-pickup scheduling/ordering.
   - **Guest Checkout**: Name + Indian mobile number (`+91` / 10-digit validation) without mandatory account registration.
2. **Owner Android Application (`owner-app/`)**: Flutter Android application connected to the same `/api/v1/` backend APIs, WebSockets, and Firebase Cloud Messaging (FCM) for real-time order alerts, kitchen workflow transitions, menu/table/QR/delivery-zone management, and sales reporting.
3. **Backend API (`backend/`)**: Modular Python 3.11 FastAPI service with SQLAlchemy 2.0 ORM, Alembic migrations, Pydantic v2 validation, structured JSON logging, rate limiting, and WebSocket order broadcasting.
4. **Database (`PostgreSQL 16 + PostGIS 3.4`)**: Source of truth for transactional data, spatial delivery zones, audit logs, and outbox/notification delivery tracking.

---

## 2. High-Level Component Architecture

```mermaid
flowchart LR
    CW["Customer Website (Next.js / React)"] -->|"REST /api/v1 + WS"| API["FastAPI Backend"]
    OA["Owner Android App (Flutter)"] -->|"REST /api/v1 + WS"| API
    API -->|"SQLAlchemy + GeoAlchemy2"| DB[("PostgreSQL + PostGIS")]
    API -->|"Push Alerts"| FCM["Firebase Cloud Messaging"]
    FCM -->|"Notification + Sound/Vibration"| OA
    API -->|"Payment Orders / Verify / Refunds"| PG["Payment Gateway Abstraction (Razorpay Sandbox/Live)"]
    PG -->|"Signed Webhooks"| API
```

---

## 3. Architectural Principles & Decisions

### 3.1 Single Restaurant Today, Multi-Tenant Ready Tomorrow
- Every domain table (`users`, `categories`, `menu_items`, `restaurant_tables`, `orders`, `delivery_zones`, `payments`, `audit_logs`, etc.) carries `restaurant_id`.
- Public customer endpoints resolve the restaurant via configurable default slug/ID (or `X-Restaurant-Slug` / path parameter `/r/{slug}` in future), keeping URLs simple for a single client while preserving strict tenant boundaries in service queries.
- Branding (`name`, `logo_url`, `banner_url`, `theme_config`, `contact`, `opening_hours`, `tax_config`) is stored in `restaurants` and loaded dynamically—never hardcoded in UI components.

### 3.2 Server-Side Authority (Zero Client Trust)
- **Pricing & Taxes**: The client submits only item IDs, variant IDs, add-on IDs, quantities, and coupon/discount codes. The backend loads current DB prices, tax configuration (configurable CGST/SGST or flat tax percentage—never hardcoded), and active delivery zone fees, and computes every rupee/paise total server-side inside a DB transaction.
- **Currency Representation**: Monetary amounts are stored as integer **paise** (`BIGINT` / `INTEGER`, e.g., ₹249.00 = `24900`) or exact `NUMERIC(12, 2)`. We standardize on **integer paise (`*_paise`)** in the database and API (with formatted display helpers in clients) to eliminate floating-point rounding bugs and match Razorpay's paise-native API.
- **Delivery Polygon Validation**: Browser map checks are purely UX hints. The backend executes `ST_Contains(zone.boundary, ST_SetSRID(ST_MakePoint(lng, lat), 4326))` in PostGIS before accepting delivery checkout or calculating delivery charges.
- **QR Table Binding**: QR codes encode an unguessable cryptographic token (`qr_codes.token`, e.g., 22+ URL-safe random bytes) mapped server-side to `restaurant_tables`. Customers cannot edit or spoof a table number in the URL or payload.
- **Payment Verification**: Orders are never marked `PAID` on browser callback alone. Payment status updates only after backend HMAC-SHA256 signature verification or verified gateway webhook processing.

### 3.3 Order Lifecycle & State Machine
Strict server-enforced state transitions:
- `PENDING` → `ACCEPTED` | `REJECTED` | `CANCELLED`
- `ACCEPTED` → `PREPARING` | `CANCELLED`
- `PREPARING` → `READY` | `CANCELLED`
- `READY` → `OUT_FOR_DELIVERY` (Delivery only) | `COLLECTED` (Takeaway only) | `SERVED` (Dine-in only)
- `OUT_FOR_DELIVERY` → `DELIVERED`
- Terminal states: `DELIVERED`, `COLLECTED`, `SERVED`, `REJECTED`, `CANCELLED` (and logical completion mapping for dashboard reporting).
- **No auto-accept**: Orders remain `PENDING` until the owner explicitly accepts or rejects (with reason).
- **Idempotency**: Checkout requires an `Idempotency-Key` header (UUID generated per checkout attempt) stored with a unique constraint `(restaurant_id, idempotency_key)` to prevent duplicate orders on double-tap or network retry.
- **Auditability**: Every status change writes an immutable row in `order_status_history` and `audit_logs`.

### 3.4 Notification & Offline Reliability (Owner App)
Relying solely on FCM is unsafe for a busy restaurant kitchen. We use a **three-layer notification architecture**:
1. **FCM High-Priority Push**: Triggered asynchronously with retry/backoff and persisted in `notifications` table (`PENDING`, `SENT`, `FAILED`, `ACKNOWLEDGED`). Uses a dedicated Android notification channel with custom alert sound and vibration.
2. **Real-Time WebSocket Channel (`/api/v1/ws/owner/orders`)**: While the owner app is foregrounded/active, new orders and status changes stream immediately over an authenticated WebSocket with heartbeat pings.
3. **Pull-on-Resume & Periodic Reconciliation**: Whenever the Flutter app launches, resumes from background, or reconnects to the network, it queries `GET /api/v1/owner/orders?status=PENDING` to guarantee zero missed orders even after offline periods.

### 3.5 Payment Gateway Abstraction
- An abstract `PaymentProvider` interface in `backend/app/services/payments/base.py` defines:
  - `create_order(amount_paise, currency, receipt, notes)`
  - `verify_payment_signature(payload)`
  - `parse_and_verify_webhook(raw_body, signature)`
  - `initiate_refund(provider_payment_id, amount_paise, reason)`
- Initial implementations:
  - `MockSandboxProvider` (for deterministic local testing without external credentials)
  - `RazorpayProvider` (for Razorpay Test Mode & Production via env vars `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET`)
- Cash on Delivery (`COD`) records a `payments` row with `method='COD'`, `status='PENDING_COLLECTION'`, transitioning to `COLLECTED` when confirmed by the owner.

### 3.6 Map Provider Abstraction
- Both `customer-web` and `owner-app` consume map tile/geocoding configuration from environment variables and `GET /api/v1/public/restaurant` (provider key/type without exposing server secrets).
- Default local configuration uses **OpenStreetMap / MapLibre** (zero API key required for local testing) with an abstraction layer supporting Google Maps or Mapbox when client keys are provided.
