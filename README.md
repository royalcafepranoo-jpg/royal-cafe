# Restaurant Ordering & Management System

Commercial-grade, mobile-first restaurant ordering website (Next.js), Python FastAPI backend with PostgreSQL + PostGIS, and Flutter Android owner application.

## Repository Layout
- `backend/` — Python 3.11 + FastAPI REST & WebSocket API, SQLAlchemy + PostGIS models, Alembic migrations
- `customer-web/` — Mobile-first Next.js + React customer ordering website *(Phase 2+)*
- `owner-app/` — Flutter Android application for the restaurant owner *(Phase 4+)*
- `infrastructure/` — Database initialization & local helper scripts
- `docs/` — Architecture, DB schema, API specification, UI inventory, and local dev guides

## Documentation
- [01 - Technical Architecture](docs/01-architecture.md)
- [02 - Project Folder Structure](docs/02-project-structure.md)
- [03 - Database Schema](docs/03-database-schema.md)
- [04 - API Specification](docs/04-api-specification.md)
- [05 - UI Screen Inventory](docs/05-ui-screen-inventory.md)
- [06 - Local Development Setup](docs/06-local-dev-setup.md)
- [07 - Phase 1 Checklist](docs/07-phase-1-checklist.md)
- [08 - Production Configuration & Deployment](docs/08-production-deployment.md)
- [Database Backups & Operations](docs/backups-and-ops.md)

## Quick Local Commands (Phase 1: Database & Backend)

### Start PostgreSQL + PostGIS
```powershell
Copy-Item .env.example .env
docker compose up -d postgres
```

### Start FastAPI Backend
```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env
alembic upgrade head
python -m app.seeds.seed_dev
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

### Load the Royal Cafe menu into an existing database
A fresh `seed_dev` already loads it. For a database seeded earlier with the sample menu:
```powershell
cd backend
.\.venv\Scripts\python.exe -m app.seeds.royal_menu          # skips if already loaded
.\.venv\Scripts\python.exe -m app.seeds.royal_menu --force  # reload from scratch
```
Old dishes are soft-deleted, so past orders keep working. Menu photos are saved into
`backend/app/static/dishes` by `powershell -ExecutionPolicy Bypass -File tools\download-dish-photos.ps1`
(run this before `royal_menu`; `launch-royal-website.bat` does both). Menu data lives in
`backend/app/seeds/royal_menu.py`; photo credits are in `docs/image-credits.md`.

### Run Backend Tests
```powershell
cd backend
.\.venv\Scripts\python.exe -m pytest
```

### Stop Services
```powershell
docker compose stop
```
