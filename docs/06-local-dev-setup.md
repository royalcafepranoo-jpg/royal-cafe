# Local Development Setup Plan (Windows)

## 1. Environment Inspection Findings (`c:\Flutter\resturant`)
Checked on this machine during Phase 1 initialization:
- **OS**: Windows 11 (26H2)
- **Python**: `3.11.9` + `pip 26.3` (installed)
- **Node.js**: `v24.22.1` + `npm.cmd 11.19.1` (installed; note Windows PowerShell execution policy blocks `npm.ps1`, so use `npm.cmd` or run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`)
- **Flutter**: `3.44.8` + Dart `3.12.2` + Android SDK `36.0.0` (installed; `flutter doctor` indicates `flutter doctor --android-licenses` needs acceptance before Android builds)
- **Git**: `2.55.0` (installed; repo not yet initialized)
- **Docker / Local PostgreSQL**: Neither Docker Desktop (`docker`) nor native Windows PostgreSQL (`psql`) is currently installed on PATH. WSL2 (`Ubuntu`) is present.

---

## 2. Database Setup (PostgreSQL 16 + PostGIS 3.4)
Because the system uses PostGIS (`ST_Contains`, `GEOGRAPHY`, `GEOMETRY`) for delivery polygon validation:
1. **Recommended (Docker Compose)**:
   - Install **Docker Desktop for Windows** (with WSL2 backend): `winget install Docker.DockerDesktop` (or download from Docker).
   - Start Docker Desktop, then from `c:\Flutter\resturant`:
     ```powershell
     Copy-Item .env.example .env
     docker compose up -d postgres
     ```
   - Verify PostGIS is running:
     ```powershell
     docker compose exec postgres psql -U restaurant_app -d restaurant_db -c "SELECT PostGIS_Full_Version();"
     ```
2. **Alternative (Native PostgreSQL + PostGIS on Windows)**:
   - Install PostgreSQL 16 + PostGIS extension via Stack Builder, create database `restaurant_db` and user `restaurant_app`, run `infrastructure/postgres/init-postgis.sql`, and point `DATABASE_URL` in `backend/.env` to `localhost:5432`.

---

## 3. Backend Startup Commands (`localhost:8000`)
```powershell
cd c:\Flutter\resturant\backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env
alembic upgrade head
python -m app.seeds.seed_dev
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```
- Swagger / OpenAPI docs: `http://localhost:8000/docs`
- Health check: `http://localhost:8000/api/v1/health`

---

## 4. Customer Website Startup Commands (`localhost:3000`) *(Phase 2)*
```powershell
cd c:\Flutter\resturant\customer-web
Copy-Item .env.example .env.local
npm.cmd install
npm.cmd run dev
```

---

## 5. Owner Android App Startup Commands *(Phase 4)*
```powershell
flutter doctor --android-licenses
cd c:\Flutter\resturant\owner-app
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```
*(Android emulator uses `10.0.2.2` to reach host `localhost:8000`.)*

---

## 6. Stopping Services
- Stop backend/web terminals with `Ctrl+C` (or run `infrastructure/scripts/stop-local.ps1`).
- Stop database container without losing data:
  ```powershell
  docker compose stop
  ```
- Reset database volume completely (destructive):
  ```powershell
  docker compose down -v
  ```
