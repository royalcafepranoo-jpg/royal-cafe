# UI Screen Inventory & Design System Plan

## 1. Visual & Brand Strategy
- **Neutral Configurable Branding**: No hardcoded restaurant name, logo, or fixed colors. Both clients read branding tokens (`primary_color`, `accent_color`, `logo_url`, `banner_url`, `name`) from `restaurants`, falling back to a clean neutral editorial palette (warm off-white `#FAF9F6`, deep charcoal `#1C1917`, muted terracotta/amber accent `#B45309`, crisp semantic veg `#15803D` / non-veg `#B91C1C` badges).
- **Mobile-First Craft**: 44px+ touch targets, clear typography (`Plus Jakarta Sans` / `Inter` + tabular numbers for `₹` prices), generous whitespace, subtle hairline borders, zero cluttered gradients.

---

## 2. Customer Website (`customer-web/` — Next.js + React)

| Screen / Route | Key Elements & Behavior |
|---|---|
| **Homepage (`/`)** | Configurable logo & banner, restaurant status (open/closed), opening hours, phone/address, prominent **Order Now**, channel selector cards (**Dine-in**, **Delivery**, **Takeaway**), Featured & Popular dishes carousel/grid. |
| **Table QR Landing (`/t/[token]`)** | Resolves QR token via API; displays verified restaurant identity + locked badge (`Ordering for Table X`); enters Dine-In mode directly into menu browsing. Invalid/disabled QR shows clear friendly message. |
| **Menu (`/menu`)** | Sticky category tabs, search input, Veg/Non-Veg filter toggle, availability badges (`Sold Out` disabled state), crisp dish cards with image, description, `₹` price, quick `+ Add` or variant modal trigger, sticky bottom cart summary bar. |
| **Food Item Detail Drawer/Page** | High-res food photo, full description, dietary badge, quantity stepper, required/optional **Variations** (radio), **Add-ons** (checkboxes), **Special Instructions** input, live price preview, Add to Cart CTA. |
| **Shopping Cart (`/cart` or Drawer)** | Line items with chosen variants/add-ons, quantity `+`/`-`, remove button, itemized breakdown: Subtotal, Configurable Taxes, Delivery Charge (if delivery), Discounts (if enabled), Final Total. |
| **Checkout (`/checkout`)** | Guest checkout: Customer Name, Mobile Number, Order Type switcher (locked for QR Dine-in), Delivery Address form + **Interactive Map Pin Selector** with live backend polygon validation & clear out-of-zone message, Payment Method (`Online` / `Cash on Delivery`), Place Order CTA with duplicate-click lock. |
| **Order Tracking (`/orders/[orderNumber]`)** | Unique order number, live WebSocket + polling status stepper (`Pending Confirmation` → `Accepted` → `Preparing` → `Ready` → `Out for Delivery` / `Delivered` / `Collected` / `Served`, or `Rejected/Cancelled` with reason), ETA, itemized summary, payment status. |

---

## 3. Restaurant Owner Android App (`owner-app/` — Flutter)

| Screen | Key Elements & Behavior |
|---|---|
| **Login & Password Recovery** | Secure email/password sign-in, token persistence (`flutter_secure_storage`), password reset request & confirmation flow. |
| **Dashboard** | Today's Orders count, Today's Sales (`₹`), live status cards (New / Preparing / Ready / Completed), store open/pause quick toggle, connection health indicator (WS + sync timestamp). |
| **Incoming Orders & Order Detail** | Tabbed queue (`New`, `Preparing`, `Ready`, `Completed/History`). Displays order number, order type badge, table number or delivery address, customer name + tap-to-call phone, items + variants + add-ons + notes, total amount, payment method & status, order timestamp. Actions: **Accept** (with prep time selector), **Reject** (required reason), **Mark Preparing / Ready / Out for Delivery / Delivered / Collected / Served**, **Confirm COD Collected**. |
| **Menu Management** | Category list/create/reorder/delete, Food item list/create/edit, image picker & upload, price/dietary type/featured config, variant & add-on builders, instant availability toggle switch. |
| **Table & QR Management** | Create tables, preview QR code, toggle table/QR active/disabled, rotate QR token, download/share printable QR image. |
| **Delivery Management** | Interactive map showing restaurant pin + polygon drawing/editing tool (tap to add/move/remove vertices), save/delete polygon, delivery fee, minimum order value, master delivery toggle, delivery orders view. |
| **Reports** | Daily & monthly sales charts/totals, orders by channel (Dine-in / Delivery / Takeaway), payment breakdown (Online vs COD), top best-selling items. |
