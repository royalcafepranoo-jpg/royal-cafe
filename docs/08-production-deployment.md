# 08 — Production Configuration & Deployment Checklist

This repository ships ready for staging/production deployment behind TLS, **without deploying publicly by default**. Complete every step below before going live for a restaurant client.

---

## 1. Environment Variables & Secrets Generation

Never commit `.env`, API secrets, or Firebase JSON files to Git (`.gitignore` excludes `.env`, `*.pem`, `*.key`, `service-account*.json`, and `google-services.json`).

### Backend (`APP_ENV=production`)

Startup validation (`Settings.validate_production_security()` in `backend/app/core/config.py`) refuses to start when `APP_ENV=production` unless all checks pass:

- `DEBUG=false`
- `JWT_SECRET_KEY` — replace dev placeholder with `>= 32` random characters:
  ```bash
  python -c "import secrets; print(secrets.token_urlsafe(48))"
  ```
- `DATABASE_URL` — PostgreSQL + PostGIS DSN (`postgresql+psycopg://<user>:<strong_password>@<host>:5432/<db>`)
- `CORS_ORIGINS` — explicit HTTPS origin(s), e.g. `https://order.yourrestaurant.in` (never `*`)
- `CUSTOMER_WEB_BASE_URL` — canonical HTTPS URL embedded inside printed/exported table QR codes (e.g. `https://order.yourrestaurant.in`)
- `PAYMENT_PROVIDER=razorpay` (`mock` is blocked when `APP_ENV=production`)
- `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET`
- `FCM_CREDENTIALS_PATH` — path to Firebase Admin service account JSON for reliable background Android wake-up notifications
- `MAP_PROVIDER` — `osm`, `google`, or `mapbox` (set `MAP_PUBLIC_API_KEY` if switching from `osm`)

### Customer Website (`customer-web`)

Set build-time / runtime public variables cleanly pointing to your HTTPS domain:

```env
NEXT_PUBLIC_API_BASE_URL=https://order.yourrestaurant.in/api/v1
NEXT_PUBLIC_BACKEND_ORIGIN=https://order.yourrestaurant.in
```

---

## 2. Razorpay Live Gateway & Webhooks

1. Obtain live keys (`rzp_live_...`) from the Razorpay Dashboard and assign `RAZORPAY_KEY_ID` and `RAZORPAY_KEY_SECRET` in backend secrets.
2. Register the raw-body webhook URL in Razorpay Dashboard → Settings → Webhooks:
   - **URL:** `https://order.yourrestaurant.in/api/v1/payments/webhooks/razorpay`
   - **Events:** `payment.captured`, `payment.failed`, `refund.processed`
   - **Secret:** set matching `RAZORPAY_WEBHOOK_SECRET` on the backend.
3. Payment confirmation relies exclusively on server-side HMAC-SHA256 verification (`/api/v1/payments/verify`) and webhook verification—never trust client-only status callbacks.

---

## 3. Firebase Cloud Messaging & Signed Owner Android App

1. Create a Firebase project and download `google-services.json` for package `com.restaurant.ownerapp` into `owner-app/android/app/google-services.json`.
2. Download the Firebase Admin SDK service-account JSON and mount it privately at `FCM_CREDENTIALS_PATH`.
3. Configure release signing in `owner-app/android/key.properties` (kept outside version control) and build the signed release APK/AAB pointing to your production API:
   ```powershell
   cd owner-app
   flutter build apk --release --dart-define=API_BASE_URL=https://order.yourrestaurant.in/api/v1
   ```
4. On the owner's kitchen tablet/phone, grant `POST_NOTIFICATIONS` and disable Android Battery Optimization for `Owner Console` so high-priority FCM alerts wake the device reliably during Doze mode.

---

## 4. Database Migrations, Seed & Health Verification

Before booting the API server against a fresh PostgreSQL + PostGIS instance:

```powershell
cd backend
alembic upgrade head
# Create the initial owner account and default restaurant row, then update owner password + branding immediately
python -m app.seeds.seed_dev
```

Immediately log in with the seeded owner account and rotate the owner password and email, customize restaurant branding, configure the local tax rate (`tax_rate_bps`) and label (`tax_label`), draw real PostGIS delivery polygon boundaries, and generate physical table QR standees.

Verify container & proxy health:

- `GET /api/v1/health` returns HTTP `200` with `"database": "ok"` and non-null `postgis_version` (returns HTTP `503` if PostgreSQL is unreachable).
- OpenAPI docs (`/docs`, `/redoc`, `/openapi.json`) are automatically disabled when `APP_ENV=production`.
- Security headers (`X-Content-Type-Options: nosniff`, `X-Frame-Options`, `Referrer-Policy`) are enforced on both FastAPI and Next.js responses, and image uploads validate MIME + binary magic bytes.

---

## 5. Reference Container Deployment

See [infrastructure/docker-compose.prod.yml](../infrastructure/docker-compose.prod.yml) and [infrastructure/nginx/restaurant.conf](../infrastructure/nginx/restaurant.conf) for a complete reverse-proxied stack supporting WebSocket upgrades (`/api/v1/ws/`), uploaded media (`/uploads/`), PostGIS storage, and Next.js SSR. Place TLS termination (Certbot / Caddy / Cloudflare / AWS ALB) in front of port `80`/`443`.

---

## 6. Backups & Pre-Launch Security Checklist

- Follow [Database Backups & Operations](backups-and-ops.md) for `pg_dump -Fc` backups and staging restore verification.
- Confirm `.env` and secret files are absent from repository history.
- Run one full pre-go-live smoke order across Dine-In QR, Takeaway, Delivery Polygon In/Out, Online Payment capture & refund, COD settlement, and Sales Report export.
