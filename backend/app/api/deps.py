"""FastAPI dependencies for authentication, authorization, and tenant scoping."""

from collections.abc import Callable
from uuid import UUID

import jwt
from fastapi import Depends, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.database import get_db
from app.core.exceptions import AppError
from app.core.security import decode_token
from app.models.enums import UserRole
from app.models.restaurant import Restaurant
from app.models.user import User

bearer_scheme = HTTPBearer(auto_error=False)


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    db: Session = Depends(get_db),
) -> User:
    """Validate Bearer JWT access token and load active non-deleted user."""
    if credentials is None:
        raise AppError(
            code="UNAUTHORIZED",
            message="Authentication credentials were not provided.",
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    try:
        payload = decode_token(credentials.credentials)
    except jwt.PyJWTError as exc:
        raise AppError(
            code="INVALID_TOKEN",
            message="Invalid or expired authentication token.",
            status_code=status.HTTP_401_UNAUTHORIZED,
        ) from exc

    if payload.get("type") != "access" or not payload.get("sub"):
        raise AppError(
            code="INVALID_TOKEN",
            message="Invalid token type.",
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    try:
        user_id = UUID(payload["sub"])
    except ValueError as exc:
        raise AppError(
            code="INVALID_TOKEN",
            message="Malformed subject in token.",
            status_code=status.HTTP_401_UNAUTHORIZED,
        ) from exc

    user = db.scalar(
        select(User).where(
            User.id == user_id,
            User.deleted_at.is_(None),
            User.is_active.is_(True),
        )
    )
    if user is None:
        raise AppError(
            code="UNAUTHORIZED",
            message="User account not found or inactive.",
            status_code=status.HTTP_401_UNAUTHORIZED,
        )
    return user


def require_roles(*allowed_roles: UserRole) -> Callable[[User], User]:
    """Dependency factory enforcing role-based access control."""

    allowed_values = {role.value for role in allowed_roles}

    def _guard(current_user: User = Depends(get_current_user)) -> User:
        if current_user.role not in allowed_values:
            raise AppError(
                code="FORBIDDEN",
                message="You do not have permission to perform this action.",
                status_code=status.HTTP_403_FORBIDDEN,
            )
        return current_user

    return _guard


def get_active_restaurant(
    db: Session = Depends(get_db),
    restaurant_slug: str | None = None,
) -> Restaurant:
    """Resolve active restaurant by optional slug or configured default slug."""
    slug = (restaurant_slug or get_settings().default_restaurant_slug).strip().lower()
    restaurant = db.scalar(select(Restaurant).where(Restaurant.slug == slug))
    if restaurant is None:
        raise AppError(
            code="RESTAURANT_NOT_FOUND",
            message="Configured restaurant profile was not found.",
            status_code=status.HTTP_404_NOT_FOUND,
        )
    return restaurant
