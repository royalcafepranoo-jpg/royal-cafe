# Phase 1 Implementation Checklist & Roadmap

## Phase 1 Checklist (Current Phase)
- [x] Inspect local development environment (Windows, Python, Node, Flutter, Docker/PostgreSQL availability)
- [x] Restructure workspace into clean monorepo (`backend/`, `customer-web/`, `owner-app/`, `infrastructure/`, `docs/`)
- [x] Produce Architecture Document (`docs/01-architecture.md`)
- [x] Produce Project Folder Structure (`docs/02-project-structure.md`)
- [x] Produce Database Schema (`docs/03-database-schema.md`)
- [x] Produce API Specification (`docs/04-api-specification.md`)
- [x] Produce UI Screen Inventory (`docs/05-ui-screen-inventory.md`)
- [x] Produce Local Development Setup Plan (`docs/06-local-dev-setup.md`)
- [x] Configure Docker Compose (`docker-compose.yml`), `.env.example` files, PostGIS init SQL, and root `README.md`
- [x] Create FastAPI backend foundation (`config`, `database`, `logging`, `security`, `exceptions`, `/api/v1/health`)
- [x] Implement all 18 SQLAlchemy ORM models + Alembic initial migration
- [x] Implement core auth foundation (`/api/v1/auth/login`, `/refresh`, password hashing, JWT dependencies)
- [x] Create idempotent seed script for initial neutral restaurant + owner account + sample data
- [x] Write and run Phase 1 automated pytest suite

---

## Remaining Phases (Executed Only After Explicit Approval)
- **Phase 2**: Restaurant configuration APIs, Menu & Category management APIs, Customer Website (Next.js/React), Homepage, Menu, Item Detail, Cart, Guest Checkout, Order Creation (`PENDING`).
- **Phase 3**: QR Code table management & printable QR downloads, Map-based PostGIS delivery polygon drawing & validation, Takeaway & Delivery checkout flows, Real-time Order Tracking page + WebSockets.
- **Phase 4**: Owner Android Flutter application (Login, Dashboard, Incoming Orders, Accept/Reject/Prep/Ready/Delivery workflows, FCM push notifications + sound/vibration + WebSocket + pull-on-resume sync).
- **Phase 5**: Payment Gateway abstraction (Mock + Razorpay Sandbox), signature verification & webhooks, refund recording on prepaid reject, COD collection, Owner Menu/Tables/Delivery/Reports screens, security & integration testing.
- **Phase 6**: End-to-end testing across Mobile Web & Android Emulator/Device, bug fixes, backup & deployment runbooks, production config templates (without deploying).
