# Project Folder Structure

Root directory: `c:\Flutter\resturant\`

```text
c:\Flutter\resturant\
├── README.md                           # Local setup, start/stop commands, troubleshooting
├── docker-compose.yml                  # PostgreSQL + PostGIS (+ optional Redis/pgAdmin profile)
├── .env.example                        # Root environment template for Docker Compose
├── .gitignore
│
├── docs/                               # Architecture, schema, API specs, runbooks
│   ├── 01-architecture.md
│   ├── 02-project-structure.md
│   ├── 03-database-schema.md
│   ├── 04-api-specification.md
│   ├── 05-ui-screen-inventory.md
│   ├── 06-local-dev-setup.md
│   └── 07-phase-1-checklist.md
│
├── infrastructure/                     # Local scripts, DB init SQL, Nginx/prod templates (Phase 6)
│   ├── postgres/
│   │   └── init-postgis.sql            # Enables postgis & pgcrypto extensions on first boot
│   └── scripts/
│       ├── start-local.ps1             # Helper script to start DB + backend + web locally
│       └── stop-local.ps1              # Helper script to stop local services cleanly
│
├── backend/                            # Python 3.11 + FastAPI backend
│   ├── .env.example
│   ├── pyproject.toml                  # Dependencies, pytest & ruff configuration
│   ├── requirements.txt                # Pinned runtime & test dependencies
│   ├── alembic.ini
│   ├── alembic/
│   │   ├── env.py
│   │   ├── script.py.mako
│   │   └── versions/                   # Database migrations
│   ├── app/
│   │   ├── __init__.py
│   │   ├── main.py                     # FastAPI app factory, CORS, exception handlers, lifespan
│   │   ├── core/
│   │   │   ├── config.py               # Pydantic Settings from env vars
│   │   │   ├── database.py             # SQLAlchemy async/sync engine & session dependency
│   │   │   ├── logging.py              # Structured logging configuration
│   │   │   ├── security.py             # Password hashing (Argon2/bcrypt), JWT, QR token helpers
│   │   │   ├── rate_limit.py           # Rate limiting middleware / dependencies
│   │   │   └── exceptions.py           # Domain exceptions & uniform error JSON format
│   │   ├── models/                     # SQLAlchemy ORM models (18 tables)
│   │   │   ├── __init__.py
│   │   │   ├── mixins.py               # TimestampMixin, SoftDeleteMixin, UUIDMixin
│   │   │   ├── restaurant.py           # Restaurant
│   │   │   ├── user.py                 # User (Owner/Staff/Driver)
│   │   │   ├── customer.py             # Customer, CustomerAddress
│   │   │   ├── menu.py                 # Category, MenuItem, ItemVariant, ItemAddon
│   │   │   ├── table.py                # RestaurantTable, QRCode
│   │   │   ├── order.py                # Order, OrderItem, OrderStatusHistory
│   │   │   ├── payment.py              # Payment
│   │   │   ├── delivery.py             # DeliveryZone, DeliveryAssignment
│   │   │   └── audit.py                # Notification, AuditLog
│   │   ├── schemas/                    # Pydantic v2 request/response DTOs
│   │   │   ├── common.py
│   │   │   ├── auth.py
│   │   │   ├── restaurant.py
│   │   │   ├── menu.py
│   │   │   ├── table.py
│   │   │   ├── delivery.py
│   │   │   ├── order.py
│   │   │   ├── payment.py
│   │   │   └── report.py
│   │   ├── api/
│   │   │   └── v1/
│   │   │       ├── router.py           # Mounts all v1 endpoints under /api/v1
│   │   │       ├── health.py           # DB + PostGIS readiness checks
│   │   │       ├── auth.py             # Owner login, refresh, password reset
│   │   │       ├── public_restaurant.py# Public restaurant info, menu, QR resolve, delivery check
│   │   │       ├── public_orders.py    # Guest order placement, tracking
│   │   │       ├── payments.py         # Payment order creation, verification, webhooks
│   │   │       ├── owner_restaurant.py # Restaurant settings & branding
│   │   │       ├── owner_menu.py       # Categories, items, variants, addons, image upload
│   │   │       ├── owner_tables.py     # Tables, QR generation, printable PNG/SVG download
│   │   │       ├── owner_delivery.py   # Polygon zones CRUD & delivery settings
│   │   │       ├── owner_orders.py     # Incoming orders, accept/reject/transition, COD confirm
│   │   │       ├── owner_reports.py    # Daily/monthly sales, breakdown, top items
│   │   │       └── ws.py               # WebSockets for owner & customer live tracking
│   │   ├── services/                   # Business logic layer
│   │   │   ├── pricing.py              # Server-side price, tax, delivery fee calculation
│   │   │   ├── order_lifecycle.py      # State machine validation & status history recording
│   │   │   ├── geospatial.py           # PostGIS polygon validation
│   │   │   ├── qr_service.py           # Secure token & QR image generation
│   │   │   ├── notification_service.py # FCM push + retry + WebSocket broadcast
│   │   │   └── payments/               # Gateway abstraction (base, mock, razorpay)
│   │   └── seeds/
│   │       └── seed_dev.py             # Idempotent local sample data seeder
│   └── tests/
│       ├── conftest.py
│       ├── test_health.py
│       └── ...                         # Unit & integration test suites
│
├── customer-web/                       # Next.js (App Router) + React + TypeScript (Phase 2+)
│   ├── .env.example
│   ├── package.json
│   └── src/
│       ├── app/                        # /, /menu, /cart, /checkout, /orders/[orderNumber], /t/[token]
│       ├── components/                 # Mobile-first UI components & map selector
│       ├── lib/                        # API client, cart store, formatting helpers
│       └── types/
│
└── owner-app/                          # Flutter Android Application (Phase 4+)
    ├── pubspec.yaml
    ├── android/
    ├── lib/
    │   ├── main.dart
    │   ├── core/                       # API client, auth storage, WebSocket, FCM, theme
    │   └── features/                   # login, dashboard, orders, menu, tables_qr, delivery_map, reports
    └── test/
```
