"""QR code URL building and printable PNG/SVG rendering."""

import io

import qrcode
import qrcode.image.svg
from PIL import Image, ImageDraw, ImageFont

from app.core.config import get_settings


def build_customer_qr_url(token: str) -> str:
    """Build the customer-facing QR landing URL using configured base URL."""
    base_url = get_settings().customer_web_base_url.rstrip("/")
    return f"{base_url}/t/{token}"


def render_qr_svg(url: str) -> bytes:
    """Render a crisp vector SVG QR code."""
    factory = qrcode.image.svg.SvgPathImage
    img = qrcode.make(url, image_factory=factory, box_size=12, border=3)
    buf = io.BytesIO()
    img.save(buf)
    return buf.getvalue()


def render_printable_qr_png(url: str, restaurant_name: str, table_number: str) -> bytes:
    """Render a printable PNG QR card containing restaurant name and table label."""
    qr = qrcode.QRCode(
        version=None,
        error_correction=qrcode.constants.ERROR_CORRECT_M,
        box_size=10,
        border=3,
    )
    qr.add_data(url)
    qr.make(fit=True)
    qr_img = qr.make_image(fill_color="#1A1715", back_color="#FFFFFF").convert("RGB")

    qr_w, qr_h = qr_img.size
    header_h = 72
    footer_h = 56
    canvas_w = max(qr_w + 48, 360)
    canvas_h = qr_h + header_h + footer_h

    canvas = Image.new("RGB", (canvas_w, canvas_h), "#FAF8F5")
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.load_default()

    # Header band
    draw.rectangle([(0, 0), (canvas_w, header_h)], fill="#1A1715")
    draw.text((24, 18), restaurant_name[:34], fill="#FAF8F5", font=font)
    draw.text((24, 40), f"Dine-In · {table_number}", fill="#F59E0B", font=font)

    # Paste centered QR image
    paste_x = (canvas_w - qr_w) // 2
    canvas.paste(qr_img, (paste_x, header_h + 8))

    # Footer prompt
    draw.text(
        (24, canvas_h - 36),
        "Scan with your phone camera to order",
        fill="#5C534A",
        font=font,
    )

    output = io.BytesIO()
    canvas.save(output, format="PNG")
    return output.getvalue()
