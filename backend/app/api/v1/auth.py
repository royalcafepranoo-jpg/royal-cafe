"""Owner and staff authentication endpoints."""

from datetime import UTC, datetime, timedelta
from uuid import UUID

import jwt
from fastapi import APIRouter, Depends, Request, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.core.database import get_db
from app.core.exceptions import AppError
from app.core.rate_limit import limiter
from app.core.security import (
    create_access_token,
    create_refresh_token,
    decode_token,
    generate_reset_token,
    hash_password,
    hash_token,
    verify_password,
)
from app.models.audit import AuditLog
from app.models.user import User
from app.schemas.auth import (
    FCMTokenRequest,
    LoginRequest,
    PasswordResetConfirmRequest,
    PasswordResetRequest,
    RefreshRequest,
    TokenPairResponse,
    UserProfile,
)
from app.schemas.common import MessageResponse

router = APIRouter(prefix="/auth", tags=["Authentication"])


@router.post("/login", response_model=TokenPairResponse)
@limiter.limit("10/minute")
def login(
    request: Request,
    payload: LoginRequest,
    db: Session = Depends(get_db),
) -> TokenPairResponse:
    """Authenticate owner/staff user and return access + refresh JWT pair."""
    user = db.scalar(
        select(User).where(
            User.email == payload.email.lower(),
            User.deleted_at.is_(None),
        )
    )
    if user is None or not verify_password(payload.password, user.password_hash):
        raise AppError(
            code="INVALID_CREDENTIALS",
            message="Invalid email or password.",
            status_code=status.HTTP_401_UNAUTHORIZED,
        )
    if not user.is_active:
        raise AppError(
            code="ACCOUNT_DISABLED",
            message="This user account has been disabled.",
            status_code=status.HTTP_403_FORBIDDEN,
        )

    user.last_login_at = datetime.now(UTC)
    db.add(
        AuditLog(
            restaurant_id=user.restaurant_id,
            actor_user_id=user.id,
            actor_type=user.role,
            action="USER_LOGIN",
            entity_type="user",
            entity_id=str(user.id),
            metadata_json={"ip": request.client.host if request.client else None},
        )
    )
    db.commit()
    db.refresh(user)

    return TokenPairResponse(
        access_token=create_access_token(user.id, user.restaurant_id, user.role),
        refresh_token=create_refresh_token(user.id, user.restaurant_id, user.role),
        user=UserProfile.model_validate(user),
    )


@router.post("/refresh", response_model=TokenPairResponse)
def refresh_tokens(payload: RefreshRequest, db: Session = Depends(get_db)) -> TokenPairResponse:
    """Issue a new access + refresh token pair using a valid refresh token."""
    try:
        claims = decode_token(payload.refresh_token)
    except jwt.PyJWTError as exc:
        raise AppError(
            code="INVALID_REFRESH_TOKEN",
            message="Refresh token is invalid or expired.",
            status_code=status.HTTP_401_UNAUTHORIZED,
        ) from exc

    if claims.get("type") != "refresh" or not claims.get("sub"):
        raise AppError(
            code="INVALID_REFRESH_TOKEN",
            message="Invalid token type.",
            status_code=status.HTTP_401_UNAUTHORIZED,
        )

    user = db.scalar(
        select(User).where(
            User.id == UUID(claims["sub"]),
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

    return TokenPairResponse(
        access_token=create_access_token(user.id, user.restaurant_id, user.role),
        refresh_token=create_refresh_token(user.id, user.restaurant_id, user.role),
        user=UserProfile.model_validate(user),
    )


@router.get("/me", response_model=UserProfile)
def get_me(current_user: User = Depends(get_current_user)) -> UserProfile:
    """Return the authenticated user's profile."""
    return UserProfile.model_validate(current_user)


@router.post("/fcm-token", response_model=MessageResponse)
def register_fcm_token(
    payload: FCMTokenRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> MessageResponse:
    """Register a Firebase Cloud Messaging device token for push notifications."""
    tokens = list(current_user.fcm_tokens or [])
    if payload.fcm_token not in tokens:
        tokens.append(payload.fcm_token)
        current_user.fcm_tokens = tokens[-10:]
        db.commit()
    return MessageResponse(message="FCM token registered.")


@router.post("/logout", response_model=MessageResponse)
def logout(
    payload: FCMTokenRequest | None = None,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> MessageResponse:
    """Detach the current device's FCM token on owner/staff logout."""
    if payload and payload.fcm_token:
        tokens = [t for t in (current_user.fcm_tokens or []) if t != payload.fcm_token]
        current_user.fcm_tokens = tokens
        db.commit()
    return MessageResponse(message="Logged out successfully.")


@router.post("/password-reset/request", response_model=MessageResponse)
@limiter.limit("5/minute")
def request_password_reset(
    request: Request,
    payload: PasswordResetRequest,
    db: Session = Depends(get_db),
) -> MessageResponse:
    """Generate a time-limited password reset token without leaking email existence."""
    user = db.scalar(
        select(User).where(
            User.email == payload.email.lower(),
            User.deleted_at.is_(None),
            User.is_active.is_(True),
        )
    )
    if user is not None:
        _raw_token, digest = generate_reset_token()
        user.password_reset_token_hash = digest
        user.password_reset_expires_at = datetime.now(UTC) + timedelta(minutes=30)
        db.add(
            AuditLog(
                restaurant_id=user.restaurant_id,
                actor_user_id=user.id,
                actor_type=user.role,
                action="PASSWORD_RESET_REQUESTED",
                entity_type="user",
                entity_id=str(user.id),
                metadata_json={"ip": request.client.host if request.client else None},
            )
        )
        db.commit()
    return MessageResponse(
        message="If an account matches that email, password reset instructions have been issued."
    )


@router.post("/password-reset/confirm", response_model=MessageResponse)
def confirm_password_reset(
    payload: PasswordResetConfirmRequest,
    db: Session = Depends(get_db),
) -> MessageResponse:
    """Verify reset token and update user password."""
    digest = hash_token(payload.token)
    now = datetime.now(UTC)
    user = db.scalar(
        select(User).where(
            User.password_reset_token_hash == digest,
            User.password_reset_expires_at.is_not(None),
            User.deleted_at.is_(None),
        )
    )
    if user is None or user.password_reset_expires_at is None:
        raise AppError(
            code="INVALID_RESET_TOKEN",
            message="Password reset token is invalid or expired.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    expires_at = user.password_reset_expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=UTC)
    if expires_at < now:
        raise AppError(
            code="INVALID_RESET_TOKEN",
            message="Password reset token is invalid or expired.",
            status_code=status.HTTP_400_BAD_REQUEST,
        )

    user.password_hash = hash_password(payload.new_password)
    user.password_reset_token_hash = None
    user.password_reset_expires_at = None
    db.add(
        AuditLog(
            restaurant_id=user.restaurant_id,
            actor_user_id=user.id,
            actor_type=user.role,
            action="PASSWORD_RESET_COMPLETED",
            entity_type="user",
            entity_id=str(user.id),
            metadata_json={},
        )
    )
    db.commit()
    return MessageResponse(message="Password updated successfully.")
