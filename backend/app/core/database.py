"""SQLAlchemy engine, declarative base, and session dependency."""

from collections.abc import Generator

from sqlalchemy import create_engine
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.core.config import get_settings


class Base(DeclarativeBase):
    """Base class for all SQLAlchemy ORM models."""


settings = get_settings()

_connect_args: dict[str, object] = {}
# Transaction poolers (e.g. Neon -pooler / PgBouncer) cannot reliably share
# psycopg3 client-side prepared statements across pooled connections.
if (
    settings.database_url.startswith("postgresql+psycopg://")
    and "-pooler." in settings.database_url
):
    _connect_args["prepare_threshold"] = None

engine = create_engine(
    settings.database_url,
    connect_args=_connect_args,
    pool_pre_ping=True,
    pool_recycle=300,
    future=True,
)

SessionLocal = sessionmaker(
    bind=engine,
    autoflush=False,
    autocommit=False,
    expire_on_commit=False,
    class_=Session,
)


def get_session_factory() -> sessionmaker[Session]:
    """Return the configured SQLAlchemy sessionmaker (overridable in tests)."""
    return SessionLocal


def get_db() -> Generator[Session, None, None]:
    """Yield a database session per request and ensure cleanup."""
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
