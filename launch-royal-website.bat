@echo off
title Royal Cafe - Launcher
cd /d "%~dp0"
if not exist logs mkdir logs
set LOG=%~dp0logs\launcher.log
echo Royal Cafe launcher started %date% %time% > "%LOG%"
echo.
echo  ===== Royal Cafe and Restaurant: starting website =====
echo  (everything is also saved in the "logs" folder)
echo.

echo [1/6] Checking Docker...
docker info >nul 2>&1
if errorlevel 1 (
  echo DOCKER NOT RUNNING >> "%LOG%"
  echo.
  echo  Docker is not running. Open Docker Desktop, wait until it says
  echo  "Engine running", then double-click this file again.
  pause
  exit /b 1
)
docker compose up -d postgres >> "%LOG%" 2>&1
if errorlevel 1 goto fail

echo [2/6] Waiting for database to be ready...
set /a tries=0
:waitdb
docker exec restaurant_postgres pg_isready -U restaurant_app -d restaurant_db >nul 2>&1
if not errorlevel 1 goto dbready
set /a tries+=1
if %tries% geq 60 (
  echo DATABASE NOT READY >> "%LOG%"
  echo  Database did not become ready in time.
  pause
  exit /b 1
)
timeout /t 2 /nobreak >nul
goto waitdb
:dbready
echo DATABASE READY >> "%LOG%"

echo [3/6] Saving menu photos into the project (first run only)...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\download-dish-photos.ps1" >> "%LOG%" 2>&1
if errorlevel 1 echo  Some photos could not be saved; those dishes will load them from the internet.

echo [4/6] Updating database and loading the Royal menu...
cd backend
.\.venv\Scripts\alembic.exe upgrade head >> "%LOG%" 2>&1 || goto fail
.\.venv\Scripts\python.exe -m app.seeds.seed_dev >> "%LOG%" 2>&1 || goto fail
.\.venv\Scripts\python.exe -m app.seeds.royal_menu >> "%LOG%" 2>&1 || goto fail
cd ..
echo SETUP DONE >> "%LOG%"

echo [5/6] Starting backend API (new window)...
start "Royal Cafe - Backend API" powershell -NoExit -NoProfile -ExecutionPolicy Bypass -Command "Set-Location '%~dp0backend'; .\.venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000 2>&1 | Tee-Object -FilePath '%~dp0logs\backend.log'"

echo [6/6] Starting website (new window)...
start "Royal Cafe - Website" powershell -NoExit -NoProfile -ExecutionPolicy Bypass -Command "Set-Location '%~dp0customer-web'; npm run dev 2>&1 | Tee-Object -FilePath '%~dp0logs\website.log'"

echo.
echo Waiting for the website to come up (first start can take 1-2 minutes)...
set /a tries=0
:waitweb
powershell -NoProfile -Command "try { (Invoke-WebRequest -UseBasicParsing -TimeoutSec 10 http://localhost:3000) | Out-Null; exit 0 } catch { exit 1 }" >nul 2>&1
if not errorlevel 1 goto webready
set /a tries+=1
if %tries% geq 60 goto webfail
timeout /t 3 /nobreak >nul
goto waitweb

:webready
echo WEBSITE UP >> "%LOG%"
start "" http://localhost:3000
echo.
echo  Website: http://localhost:3000
echo  To stop: close the "Backend API" and "Website" windows.
echo.
timeout /t 8
exit /b 0

:webfail
echo WEBSITE DID NOT START >> "%LOG%"
echo.
echo  The website did not start. Look at the "Royal Cafe - Website" window,
echo  or tell Claude: the details are in logs\website.log
pause
exit /b 1

:fail
echo SETUP STEP FAILED >> "%LOG%"
echo.
echo  A setup step failed. Details are in logs\launcher.log
echo  (tell Claude, it can read that file).
type "%LOG%"
pause
exit /b 1
