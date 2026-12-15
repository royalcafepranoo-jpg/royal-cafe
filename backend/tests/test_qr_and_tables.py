"""Phase 3 tests for table management, unguessable QR tokens, and printable QR images."""

from fastapi.testclient import TestClient

from app.core.security import create_access_token
from app.models.restaurant import Restaurant
from app.models.user import User


def _auth_header(user: User) -> dict[str, str]:
    token = create_access_token(user.id, user.restaurant_id, user.role)
    return {"Authorization": f"Bearer {token}"}


def test_table_creation_qr_resolution_rotation_and_image_download(
    client: TestClient, seeded_owner: tuple[Restaurant, User]
) -> None:
    _, owner = seeded_owner
    headers = _auth_header(owner)

    create_res = client.post(
        "/api/v1/owner/tables",
        headers=headers,
        json={"table_number": "Table 7", "label": "Window", "capacity": 4},
    )
    assert create_res.status_code == 201
    table = create_res.json()
    table_id = table["id"]
    token_v1 = table["active_qr"]["token"]
    assert len(token_v1) >= 24
    assert table["customer_qr_url"].endswith(f"/t/{token_v1}")

    # Public QR resolution returns restaurant & table identity
    resolve_res = client.get(f"/api/v1/public/qr/{token_v1}")
    assert resolve_res.status_code == 200
    resolved = resolve_res.json()
    assert resolved["table_number"] == "Table 7"
    assert resolved["table_label"] == "Window"
    assert resolved["qr_token"] == token_v1

    # Printable PNG & SVG downloads
    png_res = client.get(f"/api/v1/owner/tables/{table_id}/qr-image?format=png", headers=headers)
    assert png_res.status_code == 200
    assert png_res.headers["content-type"] == "image/png"
    assert png_res.content.startswith(b"\x89PNG")

    svg_res = client.get(f"/api/v1/owner/tables/{table_id}/qr-image?format=svg", headers=headers)
    assert svg_res.status_code == 200
    assert "image/svg+xml" in svg_res.headers["content-type"]
    assert b"<svg" in svg_res.content

    # Rotate QR invalidates old token
    rotate_res = client.post(f"/api/v1/owner/tables/{table_id}/rotate-qr", headers=headers)
    assert rotate_res.status_code == 200
    token_v2 = rotate_res.json()["active_qr"]["token"]
    assert token_v2 != token_v1

    old_resolve = client.get(f"/api/v1/public/qr/{token_v1}")
    assert old_resolve.status_code == 404

    new_resolve = client.get(f"/api/v1/public/qr/{token_v2}")
    assert new_resolve.status_code == 200

    # Disabling QR blocks customer resolution
    disable_res = client.patch(
        f"/api/v1/owner/tables/{table_id}",
        headers=headers,
        json={"qr_active": False},
    )
    assert disable_res.status_code == 200
    assert client.get(f"/api/v1/public/qr/{token_v2}").status_code == 404
