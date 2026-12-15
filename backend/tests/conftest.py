"""Pytest fixtures for Phase 1 FastAPI unit & API foundation tests.

Note: PostGIS spatial queries (ST_Contains) require PostgreSQL + PostGIS.
For local unit testing without a running Postgres container, this fixture
uses an in-memory SQLite engine with GeoAlchemy2 DDL compatibility hooks.
"""

from collections.abc import Generator

import pytest
from fastapi.testclient import TestClient
from geoalchemy2 import Geography, Geometry
from shapely import wkt as shapely_wkt
from sqlalchemy import create_engine, event
from sqlalchemy.ext.compiler import compiles
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config import get_settings
from app.core.database import Base, get_db, get_session_factory
from app.core.security import hash_password
from app.main import create_app
from app.models import *  # noqa: F401, F403
from app.models.enums import UserRole
from app.models.restaurant import Restaurant
from app.models.user import User


@compiles(Geography, "sqlite")
def _compile_geography_sqlite(_element, _compiler, **_kw) -> str:
    return "TEXT"


@compiles(Geometry, "sqlite")
def _compile_geometry_sqlite(_element, _compiler, **_kw) -> str:
    return "TEXT"


@pytest.fixture(autouse=True)
def _force_mock_fcm_in_tests(monkeypatch: pytest.MonkeyPatch) -> Generator[None, None, None]:
    monkeypatch.setenv("FCM_CREDENTIALS_PATH", "")
    get_settings.cache_clear()
    yield
    get_settings.cache_clear()


@pytest.fixture(scope="function")
def db_session() -> Generator[Session, None, None]:
    engine = create_engine(
        "sqlite:///:memory:",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
        future=True,
    )

    @event.listens_for(engine, "connect")
    def _register_sqlite_spatial_stubs(dbapi_connection, _connection_record):
        dbapi_connection.create_function("RecoverGeometryColumn", -1, lambda *args: 1)
        dbapi_connection.create_function("DiscardGeometryColumn", -1, lambda *args: 1)
        dbapi_connection.create_function("CreateSpatialIndex", -1, lambda *args: 1)
        dbapi_connection.create_function("DisableSpatialIndex", -1, lambda *args: 1)
        dbapi_connection.create_function("ST_GeogFromText", -1, lambda val: val)
        dbapi_connection.create_function("ST_GeomFromText", -1, lambda val, *_args: val)
        dbapi_connection.create_function(
            "GeomFromEWKT",
            -1,
            lambda val: val.split(";", 1)[-1] if isinstance(val, str) and ";" in val else val,
        )
        dbapi_connection.create_function(
            "ST_GeomFromEWKT",
            -1,
            lambda val: val.split(";", 1)[-1] if isinstance(val, str) and ";" in val else val,
        )

        def _to_wkb(val):
            if isinstance(val, str):
                clean = val.split(";", 1)[-1] if ";" in val else val
                return shapely_wkt.loads(clean).wkb
            return val

        dbapi_connection.create_function("ST_AsEWKB", -1, _to_wkb)
        dbapi_connection.create_function("AsEWKB", -1, _to_wkb)
        dbapi_connection.create_function("ST_AsBinary", -1, _to_wkb)
        dbapi_connection.create_function("AsBinary", -1, _to_wkb)

    # Disable GeoAlchemy2 spatial index DDL statements on SQLite
    for table in Base.metadata.tables.values():
        for idx in list(table.indexes):
            if any(isinstance(col.type, Geography | Geometry) for col in idx.columns):
                table.indexes.remove(idx)

    Base.metadata.create_all(bind=engine)
    TestingSessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)
    session = TestingSessionLocal()
    try:
        yield session
    finally:
        session.close()
        engine.dispose()


@pytest.fixture(autouse=True)
def _force_mock_fcm_in_tests(monkeypatch: pytest.MonkeyPatch) -> Generator[None, None, None]:
    monkeypatch.setenv("FCM_CREDENTIALS_PATH", "")
    get_settings.cache_clear()
    yield
    get_settings.cache_clear()


@pytest.fixture(scope="function")
def client(db_session: Session) -> Generator[TestClient, None, None]:
    app = create_app()

    def _override_get_db() -> Generator[Session, None, None]:
        yield db_session

    testing_factory = sessionmaker(bind=db_session.get_bind(), autoflush=False, autocommit=False)
    app.dependency_overrides[get_db] = _override_get_db
    app.dependency_overrides[get_session_factory] = lambda: testing_factory
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture()
def seeded_owner(db_session: Session) -> tuple[Restaurant, User]:
    restaurant = Restaurant(
        slug="default-restaurant",
        name="Test Restaurant",
    )
    db_session.add(restaurant)
    db_session.flush()

    owner = User(
        restaurant_id=restaurant.id,
        full_name="Owner User",
        email="owner@example.com",
        password_hash=hash_password("StrongPass123!"),
        role=UserRole.OWNER,
    )
    db_session.add(owner)
    db_session.commit()
    db_session.refresh(restaurant)
    db_session.refresh(owner)
    return restaurant, owner
