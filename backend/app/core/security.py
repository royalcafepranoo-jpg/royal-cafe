"""Password hashing, JWT token lifecycle, and cryptographic token utilities."""

import hashlib
import secrets
from datetime import UTC, datetime, timedelta
from typing import Any
from uuid import UUID

import jwt
from pwdlib import PasswordHash

from app.core.config import get_settings

password_hasher = PasswordHash.recommended()


def hash_password(plain_password: str) -> str:
    """Hash a plaintext password using Argon2id."""
    return password_hasher.hash(plain_password)


def verify_password(plain_password: str, password_hash: str) -> bool:
    """Verify a plaintext password against its stored Argon2id hash."""
    return password_hasher.verify(plain_password, password_hash)


def generate_qr_token() -> str:
    """Generate an unguessable URL-safe token for a table QR code."""
    return secrets.token_urlsafe(24)


def generate_reset_token() -> tuple[str, str]:
    """Generate a raw password reset token and its SHA-256 hex digest."""
    raw = secrets.token_urlsafe(32)
    digest = hashlib.sha256(raw.encode("utf-8")).hexdigest()
    return raw, digest


def hash_token(raw_token: str) -> str:
    """Return SHA-256 hex digest of an opaque token."""
    return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()


def _create_jwt(
    *,
    subject: str,
    token_type: str,
    expires_delta: timedelta,
    extra_claims: dict[str, Any] | None = None,
) -> str:
    settings = get_settings()
    now = datetime.now(UTC)
    payload: dict[str, Any] = {
        "sub": subject,
        "type": token_type,
        "iat": now,
        "exp": now + expires_delta,
    }
    if extra_claims:
        payload.update(extra_claims)
    return jwt.encode(payload, settings.jwt_secret_key, algorithm=settings.jwt_algorithm)


def create_access_token(user_id: UUID, restaurant_id: UUID, role: str) -> str:
    """Create a short-lived JWT access token for owner/staff API calls."""
    settings = get_settings()
    return _create_jwt(
        subject=str(user_id),
        token_type="access",
        expires_delta=timedelta(minutes=settings.access_token_expire_minutes),
        extra_claims={"restaurant_id": str(restaurant_id), "role": role},
    )


def create_refresh_token(user_id: UUID, restaurant_id: UUID, role: str) -> str:
    """Create a longer-lived JWT refresh token."""
    settings = get_settings()
    return _create_jwt(
        subject=str(user_id),
        token_type="refresh",
        expires_delta=timedelta(days=settings.refresh_token_expire_days),
        extra_claims={"restaurant_id": str(restaurant_id), "role": role},
    )


def decode_token(token: str) -> dict[str, Any]:
    """Decode and validate a JWT token; raises jwt.PyJWTError on failure."""
    settings = get_settings()
    return jwt.decode(
        token,
        settings.jwt_secret_key,
        algorithms=[settings.jwt_algorithm],
    )
