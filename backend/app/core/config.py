"""Application configuration loaded from environment variables."""

from functools import lru_cache
from typing import Literal

from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

_INSECURE_DEV_SECRETS = {
    "dev-only-insecure-secret-change-in-env-min-32-chars",
    "replace_with_a_long_random_local_dev_secret_key_at_least_32_chars",
}


class Settings(BaseSettings):
    """Typed application settings backed by `.env` and OS environment variables."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    app_name: str = "Restaurant Ordering System API"
    app_env: Literal["development", "test", "staging", "production"] = "development"
    debug: bool = False
    api_v1_prefix: str = "/api/v1"

    database_url: str = (
        "postgresql+psycopg://restaurant_app:change_me_local_only@localhost:5432/restaurant_db"
    )
    database_url_unpooled: str = ""

    jwt_secret_key: str = "dev-only-insecure-secret-change-in-env-min-32-chars"
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 30
    refresh_token_expire_days: int = 14

    cors_origins: str = "http://localhost:3000,http://127.0.0.1:3000"
    default_restaurant_slug: str = "default-restaurant"
    customer_web_base_url: str = "http://localhost:3000"

    map_provider: Literal["osm", "google", "mapbox"] = "osm"
    map_public_api_key: str = ""
    osrm_base_url: str = "https://router.project-osrm.org"
    osrm_fallback_url: str = "https://routing.openstreetmap.de/routed-car"
    road_corridor_default_radius_meters: int = 200
    road_snap_max_distance_meters: int = 250

    payment_provider: Literal["mock", "razorpay"] = "mock"
    razorpay_key_id: str = ""
    razorpay_key_secret: str = ""
    razorpay_webhook_secret: str = ""

    fcm_credentials_path: str = ""
    fcm_credentials_json: str = ""

    upload_dir: str = "uploads"
    max_upload_bytes: int = 5 * 1024 * 1024

    @field_validator("database_url", "database_url_unpooled")
    @classmethod
    def _normalize_postgres_driver(cls, v: str) -> str:
        """Normalize standard Postgres URIs (e.g. from Neon) to use the installed psycopg driver."""
        cleaned = v.strip()
        if cleaned.startswith("postgres://"):
            return "postgresql+psycopg://" + cleaned[len("postgres://") :]
        if cleaned.startswith("postgresql://"):
            return "postgresql+psycopg://" + cleaned[len("postgresql://") :]
        return cleaned

    @field_validator("cors_origins")
    @classmethod
    def _strip_cors(cls, v: str) -> str:
        return v.strip()

    @property
    def cors_origin_list(self) -> list[str]:
        """Parse comma-separated CORS origins into a clean list."""
        return [origin.strip() for origin in self.cors_origins.split(",") if origin.strip()]

    def validate_production_security(self) -> None:
        """Fail fast if unsafe defaults or missing gateway secrets are used in production."""
        if self.app_env != "production":
            return

        errors: list[str] = []
        if self.debug:
            errors.append("DEBUG must be false when APP_ENV=production.")
        if self.jwt_secret_key in _INSECURE_DEV_SECRETS or len(self.jwt_secret_key.strip()) < 32:
            errors.append("JWT_SECRET_KEY must be replaced with a random secret (>= 32 chars).")
        if not self.cors_origin_list or "*" in self.cors_origin_list:
            errors.append("CORS_ORIGINS must explicitly list allowed origins (no '*').")
        if self.payment_provider == "mock":
            errors.append("PAYMENT_PROVIDER cannot be 'mock' when APP_ENV=production.")
        if self.payment_provider == "razorpay" and not (
            self.razorpay_key_id.strip()
            and self.razorpay_key_secret.strip()
            and self.razorpay_webhook_secret.strip()
        ):
            errors.append(
                "RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET, and RAZORPAY_WEBHOOK_SECRET are required."
            )

        if errors:
            raise ValueError("Invalid production configuration: " + " ".join(errors))


@lru_cache
def get_settings() -> Settings:
    """Return cached Settings instance."""
    return Settings()
