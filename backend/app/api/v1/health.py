"""Health and readiness endpoints verifying DB and PostGIS availability."""

from fastapi import APIRouter, Depends, status
from fastapi.responses import JSONResponse
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.database import get_db
from app.schemas.common import HealthResponse

router = APIRouter(tags=["System"])


@router.get("/health", response_model=HealthResponse)
def health_check(db: Session = Depends(get_db)) -> HealthResponse | JSONResponse:
    """Verify service liveness, database connectivity, and PostGIS availability."""
    settings = get_settings()
    db_status = "ok"
    postgis_version: str | None = None

    try:
        db.execute(text("SELECT 1"))
        if db.bind and db.bind.dialect.name == "postgresql":
            postgis_version = db.execute(text("SELECT PostGIS_Version()")).scalar_one_or_none()
    except SQLAlchemyError:
        db_status = "unavailable"

    payload = HealthResponse(
        status="ok" if db_status == "ok" else "degraded",
        database=db_status,
        postgis_version=postgis_version,
        environment=settings.app_env,
    )
    if db_status != "ok":
        return JSONResponse(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            content=payload.model_dump(),
        )
    return payload
