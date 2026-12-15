"""Phase 1 authentication, security, and RBAC tests."""

from fastapi.testclient import TestClient
from sqlalchemy.orm import Session

from app.core.security import generate_qr_token, hash_password, verify_password
from app.models.enums import UserRole
from app.models.restaurant import Restaurant
from app.models.user import User


def test_password_hashing_and_qr_token_uniqueness() -> None:
    hashed = hash_password("Secret123!")
    assert hashed != "Secret123!"
    assert verify_password("Secret123!", hashed) is True
    assert verify_password("WrongPass!", hashed) is False

    tokens = {generate_qr_token() for _ in range(50)}
    assert len(tokens) == 50
    assert all(len(t) >= 24 for t in tokens)


def test_owner_login_me_refresh_and_fcm(
    client: TestClient, seeded_owner: tuple[Restaurant, User]
) -> None:
    _, owner = seeded_owner

    login_res = client.post(
        "/api/v1/auth/login",
        json={"email": owner.email, "password": "StrongPass123!"},
    )
    assert login_res.status_code == 200
    tokens = login_res.json()
    assert tokens["token_type"] == "bearer"
    assert tokens["user"]["email"] == owner.email
    assert tokens["user"]["role"] == UserRole.OWNER

    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    me_res = client.get("/api/v1/auth/me", headers=headers)
    assert me_res.status_code == 200
    assert me_res.json()["id"] == str(owner.id)

    fcm_res = client.post(
        "/api/v1/auth/fcm-token",
        headers=headers,
        json={"fcm_token": "sample_fcm_device_token_123456"},
    )
    assert fcm_res.status_code == 200

    refresh_res = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": tokens["refresh_token"]},
    )
    assert refresh_res.status_code == 200
    assert "access_token" in refresh_res.json()


def test_login_rejects_wrong_password_and_inactive_user(
    client: TestClient, db_session: Session, seeded_owner: tuple[Restaurant, User]
) -> None:
    _, owner = seeded_owner

    bad_res = client.post(
        "/api/v1/auth/login",
        json={"email": owner.email, "password": "WrongPassword!"},
    )
    assert bad_res.status_code == 401
    assert bad_res.json()["error"]["code"] == "INVALID_CREDENTIALS"

    owner.is_active = False
    db_session.commit()

    disabled_res = client.post(
        "/api/v1/auth/login",
        json={"email": owner.email, "password": "StrongPass123!"},
    )
    assert disabled_res.status_code == 403
    assert disabled_res.json()["error"]["code"] == "ACCOUNT_DISABLED"


def test_me_requires_authentication(client: TestClient) -> None:
    res = client.get("/api/v1/auth/me")
    assert res.status_code == 401
    assert res.json()["error"]["code"] == "UNAUTHORIZED"
