# API Specification (`/api/v1`)

Base URL (local): `http://localhost:8000/api/v1`
OpenAPI Docs (local): `http://localhost:8000/docs`

## 1. Conventions
- **Content-Type**: `application/json` (except image uploads using `multipart/form-data` and QR downloads returning `image/png` or `image/svg+xml`).
- **Authentication**:
  - Owner/Staff APIs require `Authorization: Bearer <access_token>` (JWT).
  - Customer endpoints are public/guest; tracking endpoints return masked/safe order details by `order_number` + short verification token or phone match.
- **Error Envelope**:
  ```json
  {
    "error": {
      "code": "DELIVERY_OUT_OF_ZONE",
      "message": "Selected location is outside our active delivery area.",
      "details": {}
    }
  }
  ```

---

## 2. Health & System
| Method | Endpoint | Auth | Purpose |
|---|---|---|---|
| `GET` | `/health` | Public | Liveness + PostgreSQL + PostGIS connectivity check |

---

## 3. Authentication (Owner / Staff)
| Method | Endpoint | Auth | Purpose |
|---|---|---|---|
| `POST` | `/auth/login` | Public | Email + password login -> `access_token`, `refresh_token`, user profile |
| `POST` | `/auth/refresh` | Public | Rotate refresh token |
| `POST` | `/auth/logout` | Bearer | Revoke/clear FCM token on device logout |
| `POST` | `/auth/password-reset/request` | Public | Request password reset token (logged/emailed in dev) |
| `POST` | `/auth/password-reset/confirm` | Public | Reset password with valid token |
| `POST` | `/auth/fcm-token` | Bearer | Register/update device FCM token |

---

## 4. Public Customer Endpoints
| Method | Endpoint | Auth | Purpose |
|---|---|---|---|
| `GET` | `/public/restaurant` | Public | Restaurant branding, info, hours, map config, enabled channels, tax config |
| `GET` | `/public/menu` | Public | Active categories, items, variants, add-ons, search/filter/veg params |
| `GET` | `/public/menu/{item_id}` | Public | Single food item details with variants & add-ons |
| `GET` | `/public/qr/{token}` | Public | Resolve unguessable QR token -> restaurant info + table identity (`table_id`, `table_number`) |
| `POST` | `/public/delivery/check` | Public | Body `{ lat, lng }` -> PostGIS polygon check (`eligible`, `zone_id`, `delivery_fee_paise`, `min_order_paise`) |
| `POST` | `/public/cart/quote` | Public | Server-side calculation of subtotal, tax, delivery fee, discount, and total |
| `POST` | `/public/orders` | Public | Requires `Idempotency-Key` header. Validates menu/QR/delivery polygon, computes prices, creates `PENDING` order, triggers notifications |
| `GET` | `/public/orders/{order_number}` | Public | Order tracking details & status timeline (requires `phone` query param or tracking token) |

---

## 5. Payments & Webhooks
| Method | Endpoint | Auth | Purpose |
|---|---|---|---|
| `POST` | `/payments/create-order` | Public | Creates gateway payment order (e.g., Razorpay order) for an existing `ONLINE` order |
| `POST` | `/payments/verify` | Public | Verifies payment signature on backend and marks payment/order paid atomically |
| `POST` | `/payments/webhooks/{provider}` | Signature | Verified gateway webhook handler (captured, failed, refunded) |

---

## 6. Owner Management Endpoints (JWT + Role Guard)

### 6.1 Restaurant Settings
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/owner/restaurant` | Fetch full configuration |
| `PATCH` | `/owner/restaurant` | Update branding, hours, contact, tax_config, channel toggles, location lat/lng |

### 6.2 Menu & Categories
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` / `POST` | `/owner/categories` | List / create categories |
| `PATCH` / `DELETE` | `/owner/categories/{id}` | Update / soft-delete category |
| `GET` / `POST` | `/owner/menu-items` | List / create menu items (with variants & add-ons) |
| `PATCH` / `DELETE` | `/owner/menu-items/{id}` | Edit item details, availability, featured flag, variants/add-ons |
| `PATCH` | `/owner/menu-items/{id}/availability` | Quick toggle availability |
| `POST` | `/owner/uploads/image` | Upload item/logo/banner image to local storage (configurable for S3 later) |

### 6.3 Tables & QR Management
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` / `POST` | `/owner/tables` | List / create tables (auto-generates secure QR token) |
| `PATCH` / `DELETE` | `/owner/tables/{id}` | Update table / enable or disable QR |
| `POST` | `/owner/tables/{id}/rotate-qr` | Revoke old token and issue new secure QR token |
| `GET` | `/owner/tables/{id}/qr-image` | Download printable PNG/SVG QR code containing customer URL |

### 6.4 Delivery Zones (PostGIS Polygons)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` / `POST` | `/owner/delivery-zones` | List / create polygon boundary (GeoJSON Polygon) + fee + min order |
| `PATCH` / `DELETE` | `/owner/delivery-zones/{id}` | Edit polygon vertices, fees, active status, or delete |

### 6.5 Order Operations
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/owner/orders` | Filter by status, order_type, date range (used on app launch/reconnect) |
| `GET` | `/owner/orders/{id}` | Full order + items + payment + status history + delivery assignment |
| `POST` | `/owner/orders/{id}/accept` | Transition `PENDING` -> `ACCEPTED` (requires `estimated_prep_minutes`) |
| `POST` | `/owner/orders/{id}/reject` | Transition `PENDING` -> `REJECTED` (requires `reason`; triggers refund if prepaid) |
| `POST` | `/owner/orders/{id}/status` | Transition `PREPARING`, `READY`, `OUT_FOR_DELIVERY`, `DELIVERED`, `COLLECTED`, `SERVED` |
| `POST` | `/owner/orders/{id}/cod-collected` | Mark COD payment collected |

### 6.6 Reports & Dashboard
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/owner/reports/dashboard` | Today's orders, sales, counts by active status |
| `GET` | `/owner/reports/sales` | Daily/monthly sales, orders by type, payment breakdown, best-selling items |

---

## 7. Real-Time WebSockets
| Channel | Purpose |
|---|---|
| `WS /api/v1/ws/owner/orders?token=<jwt>` | Live new orders, payment updates, and status sync to Owner App |
| `WS /api/v1/ws/orders/{order_number}?phone=<phone>` | Live status updates on Customer Order Tracking screen |
