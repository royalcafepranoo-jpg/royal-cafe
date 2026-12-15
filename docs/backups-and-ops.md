# Database Backups & Operations Guide

## 1. Local Docker PostgreSQL + PostGIS Backup
```powershell
# Create timestamped compressed custom-format dump (preserves PostGIS geometries)
$ts = Get-Date -Format "yyyyMMdd_HHmmss"
New-Item -ItemType Directory -Force -Path .\backups | Out-Null
docker exec -t restaurant_postgres pg_dump -U restaurant_app -d restaurant_db -Fc > ".\backups\restaurant_$ts.dump"
```

## 2. Restore from Backup
```powershell
# Restore into an existing database with PostGIS enabled
cat .\backups\restaurant_YYYYMMDD_HHMMSS.dump | docker exec -i restaurant_postgres pg_restore -U restaurant_app -d restaurant_db --clean --if-exists --no-owner
```

## 3. Production Backup Recommendations (Pre-Deployment Checklist)
- Schedule daily automated `pg_dump -Fc` backups encrypted at rest and pushed to off-server object storage with 30-day retention.
- Enable PostgreSQL WAL archiving / Point-in-Time Recovery (PITR) for commercial order/payment continuity.
- Regularly test restore drills against a staging PostGIS database before deploying schema migrations.
