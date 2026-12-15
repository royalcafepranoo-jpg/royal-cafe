"""Phase 6 tests for production configuration guards, security headers, and upload checks."""

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings, get_settings
from app.core.security import create_access_token
from app.models.restaurant import Restaurant
from app.models.user import User
from app.services.notification_service import (
    FirebaseHTTPv1FCMTransport,
    LoggingMockFCMTransport,
    get_fcm_transport,
)


def test_production_settings_reject_insecure_defaults_and_mock_payments() -> None:
    insecure = Settings(
        app_env="production",
        debug=True,
        jwt_secret_key="dev-only-insecure-secret-change-in-env-min-32-chars",
        cors_origins="*",
        payment_provider="mock",
    )
    with pytest.raises(ValueError) as exc_info:
        insecure.validate_production_security()

    msg = str(exc_info.value)
    assert "DEBUG" in msg
    assert "JWT_SECRET_KEY" in msg
    assert "CORS_ORIGINS" in msg
    assert "PAYMENT_PROVIDER" in msg

    missing_rzp = Settings(
        app_env="production",
        debug=False,
        jwt_secret_key="A" * 48,
        cors_origins="https://order.example.com",
        payment_provider="razorpay",
        razorpay_key_id="",
        razorpay_key_secret="",
        razorpay_webhook_secret="",
    )
    with pytest.raises(ValueError, match="RAZORPAY_KEY_ID"):
        missing_rzp.validate_production_security()

    valid = Settings(
        app_env="production",
        debug=False,
        jwt_secret_key="R" * 48,
        cors_origins="https://order.example.com,https://admin.example.com",
        payment_provider="razorpay",
        razorpay_key_id="rzp_live_123",
        razorpay_key_secret="rzp_secret_123",
        razorpay_webhook_secret="rzp_whsec_123",
    )
    valid.validate_production_security()


def test_security_headers_and_spoofed_image_upload_rejected(
    client: TestClient, seeded_owner: tuple[Restaurant, User]
) -> None:
    health_res = client.get("/api/v1/health")
    assert health_res.status_code == 200
    assert health_res.headers.get("x-content-type-options") == "nosniff"
    assert health_res.headers.get("x-frame-options") == "DENY"
    assert health_res.headers.get("referrer-policy") == "strict-origin-when-cross-origin"

    restaurant, owner = seeded_owner
    token = create_access_token(owner.id, restaurant.id, owner.role)
    spoofed = client.post(
        "/api/v1/owner/uploads/image",
        headers={"Authorization": f"Bearer {token}"},
        files={"file": ("evil.png", b"<script>alert(1)</script>", "image/png")},
    )
    assert spoofed.status_code == 400
    assert spoofed.json()["error"]["code"] == "INVALID_IMAGE_CONTENT"


def test_fcm_http_v1_transport_selection_and_google_auth_available(tmp_path, monkeypatch) -> None:
    from google.auth.transport.requests import Request as GoogleAuthRequest
    from google.oauth2 import service_account

    assert GoogleAuthRequest is not None
    assert service_account is not None
    assert isinstance(get_fcm_transport(), LoggingMockFCMTransport)

    fake_creds = tmp_path / "service-account-test.json"
    fake_creds.write_text('{"project_id": "test-project"}', encoding="utf-8")
    monkeypatch.setenv("FCM_CREDENTIALS_PATH", str(fake_creds))
    get_settings.cache_clear()
    try:
        transport = get_fcm_transport()
        assert isinstance(transport, FirebaseHTTPv1FCMTransport)
    finally:
        get_settings.cache_clear()

    monkeypatch.setenv("FCM_CREDENTIALS_JSON", '{"project_id": "json-project"}')
    get_settings.cache_clear()
    try:
        transport = get_fcm_transport()
        assert isinstance(transport, FirebaseHTTPv1FCMTransport)
        assert transport._load_credentials_info()["project_id"] == "json-project"
    finally:
        get_settings.cache_clear()
