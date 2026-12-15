"""Add orders.tracking_token and orders.guest_device_id.

tracking_token lets table guests track orders without a phone; guest_device_id
lets the owner app count repeat visits for guests who gave no phone.

Revision ID: 0002_order_tracking_token
Revises: 0001_initial_schema
Create Date: 2026-12-15
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0002_order_tracking_token"
down_revision: str | None = "0001_initial_schema"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("orders", sa.Column("tracking_token", sa.String(length=64), nullable=True))
    op.create_index("ix_orders_tracking_token", "orders", ["tracking_token"])
    op.add_column("orders", sa.Column("guest_device_id", sa.String(length=64), nullable=True))
    op.create_index("ix_orders_guest_device_id", "orders", ["guest_device_id"])


def downgrade() -> None:
    op.drop_index("ix_orders_guest_device_id", table_name="orders")
    op.drop_column("orders", "guest_device_id")
    op.drop_index("ix_orders_tracking_token", table_name="orders")
    op.drop_column("orders", "tracking_token")
