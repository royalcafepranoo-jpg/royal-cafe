"""Add road-corridor delivery metadata to delivery_zones for hilly terrain.

Revision ID: 0003_road_corridor_delivery_zones
Revises: 0002_order_tracking_token
Create Date: 2026-12-16
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0003_road_corridor_zones"
down_revision: str | None = "0002_order_tracking_token"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "delivery_zones",
        sa.Column("zone_type", sa.String(length=24), server_default="POLYGON", nullable=False),
    )
    op.add_column("delivery_zones", sa.Column("target_latitude", sa.Float(), nullable=True))
    op.add_column("delivery_zones", sa.Column("target_longitude", sa.Float(), nullable=True))
    op.add_column(
        "delivery_zones", sa.Column("corridor_radius_meters", sa.Integer(), nullable=True)
    )
    op.add_column(
        "delivery_zones", sa.Column("road_distance_meters", sa.Integer(), nullable=True)
    )
    op.add_column("delivery_zones", sa.Column("route_coordinates", sa.JSON(), nullable=True))
    op.add_column(
        "delivery_zones",
        sa.Column("road_available", sa.Boolean(), server_default=sa.true(), nullable=False),
    )


def downgrade() -> None:
    op.drop_column("delivery_zones", "road_available")
    op.drop_column("delivery_zones", "route_coordinates")
    op.drop_column("delivery_zones", "road_distance_meters")
    op.drop_column("delivery_zones", "corridor_radius_meters")
    op.drop_column("delivery_zones", "target_longitude")
    op.drop_column("delivery_zones", "target_latitude")
    op.drop_column("delivery_zones", "zone_type")
