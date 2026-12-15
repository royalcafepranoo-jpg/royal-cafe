"""Initial PostgreSQL + PostGIS schema for all 18 core tables.

Revision ID: 0001_initial_schema
Revises:
Create Date: 2026-12-07
"""

from collections.abc import Sequence

import geoalchemy2
import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "0001_initial_schema"
down_revision: str | None = None
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.execute("CREATE EXTENSION IF NOT EXISTS postgis")
    op.execute("CREATE EXTENSION IF NOT EXISTS pgcrypto")

    op.create_table(
        "restaurants",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("slug", sa.String(80), nullable=False, unique=True),
        sa.Column("name", sa.String(160), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("logo_url", sa.String(500), nullable=True),
        sa.Column("banner_url", sa.String(500), nullable=True),
        sa.Column("phone", sa.String(20), nullable=True),
        sa.Column("email", sa.String(160), nullable=True),
        sa.Column("address_line", sa.Text(), nullable=True),
        sa.Column(
            "location",
            geoalchemy2.Geography(geometry_type="POINT", srid=4326),
            nullable=True,
        ),
        sa.Column("opening_hours", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("theme_config", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("tax_config", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("delivery_enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("takeaway_enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("dine_in_enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("cod_enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("online_payment_enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("is_accepting_orders", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_restaurants_slug", "restaurants", ["slug"])

    op.create_table(
        "users",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("full_name", sa.String(120), nullable=False),
        sa.Column("email", sa.String(160), nullable=False, unique=True),
        sa.Column("phone", sa.String(20), nullable=True),
        sa.Column("password_hash", sa.String(255), nullable=False),
        sa.Column("role", sa.String(32), nullable=False),
        sa.Column("fcm_tokens", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("password_reset_token_hash", sa.String(255), nullable=True),
        sa.Column("password_reset_expires_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("last_login_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_users_restaurant_id", "users", ["restaurant_id"])
    op.create_index("ix_users_restaurant_role", "users", ["restaurant_id", "role"])

    op.create_table(
        "customers",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("name", sa.String(120), nullable=False),
        sa.Column("phone", sa.String(20), nullable=False),
        sa.Column("email", sa.String(160), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_customers_restaurant_id", "customers", ["restaurant_id"])
    op.create_index(
        "uq_customers_restaurant_phone_active",
        "customers",
        ["restaurant_id", "phone"],
        unique=True,
        postgresql_where=sa.text("deleted_at IS NULL"),
    )

    op.create_table(
        "customer_addresses",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("customer_id", sa.Uuid(as_uuid=True), sa.ForeignKey("customers.id"), nullable=False),
        sa.Column("label", sa.String(60), nullable=True),
        sa.Column("address_line1", sa.String(255), nullable=False),
        sa.Column("address_line2", sa.String(255), nullable=True),
        sa.Column("landmark", sa.String(160), nullable=True),
        sa.Column("city", sa.String(100), nullable=True),
        sa.Column("pincode", sa.String(12), nullable=True),
        sa.Column(
            "location",
            geoalchemy2.Geography(geometry_type="POINT", srid=4326),
            nullable=False,
        ),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_customer_addresses_restaurant_id", "customer_addresses", ["restaurant_id"])
    op.create_index("ix_customer_addresses_customer_id", "customer_addresses", ["customer_id"])

    op.create_table(
        "categories",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("name", sa.String(100), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("sort_order", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_categories_restaurant_id", "categories", ["restaurant_id"])
    op.create_index("ix_categories_restaurant_sort", "categories", ["restaurant_id", "sort_order"])

    op.create_table(
        "menu_items",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("category_id", sa.Uuid(as_uuid=True), sa.ForeignKey("categories.id"), nullable=False),
        sa.Column("name", sa.String(140), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("image_url", sa.String(500), nullable=True),
        sa.Column("base_price_paise", sa.Integer(), nullable=False),
        sa.Column("dietary_type", sa.String(16), nullable=False, server_default="NONE"),
        sa.Column("is_available", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("is_featured", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("sort_order", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint("base_price_paise >= 0", name="ck_menu_items_base_price_nonneg"),
    )
    op.create_index("ix_menu_items_restaurant_id", "menu_items", ["restaurant_id"])
    op.create_index("ix_menu_items_category_id", "menu_items", ["category_id"])
    op.create_index(
        "ix_menu_items_rest_cat_avail",
        "menu_items",
        ["restaurant_id", "category_id", "is_available"],
    )
    op.create_index("ix_menu_items_rest_featured", "menu_items", ["restaurant_id", "is_featured"])

    op.create_table(
        "item_variants",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column(
            "menu_item_id",
            sa.Uuid(as_uuid=True),
            sa.ForeignKey("menu_items.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("name", sa.String(80), nullable=False),
        sa.Column("price_delta_paise", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("is_default", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("is_available", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_item_variants_restaurant_id", "item_variants", ["restaurant_id"])
    op.create_index("ix_item_variants_menu_item_id", "item_variants", ["menu_item_id"])

    op.create_table(
        "item_addons",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column(
            "menu_item_id",
            sa.Uuid(as_uuid=True),
            sa.ForeignKey("menu_items.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("name", sa.String(80), nullable=False),
        sa.Column("price_paise", sa.Integer(), nullable=False),
        sa.Column("is_available", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("price_paise >= 0", name="ck_item_addons_price_nonneg"),
    )
    op.create_index("ix_item_addons_restaurant_id", "item_addons", ["restaurant_id"])
    op.create_index("ix_item_addons_menu_item_id", "item_addons", ["menu_item_id"])

    op.create_table(
        "restaurant_tables",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("table_number", sa.String(30), nullable=False),
        sa.Column("label", sa.String(80), nullable=True),
        sa.Column("capacity", sa.Integer(), nullable=False, server_default="4"),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_restaurant_tables_restaurant_id", "restaurant_tables", ["restaurant_id"])
    op.create_index(
        "uq_tables_restaurant_number_active",
        "restaurant_tables",
        ["restaurant_id", "table_number"],
        unique=True,
        postgresql_where=sa.text("deleted_at IS NULL"),
    )

    op.create_table(
        "qr_codes",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("table_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurant_tables.id"), nullable=False),
        sa.Column("token", sa.String(64), nullable=False, unique=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("last_scanned_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_qr_codes_restaurant_id", "qr_codes", ["restaurant_id"])
    op.create_index("ix_qr_codes_table_id", "qr_codes", ["table_id"])
    op.create_index("ix_qr_codes_token", "qr_codes", ["token"])

    op.create_table(
        "delivery_zones",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("name", sa.String(100), nullable=False),
        sa.Column(
            "boundary",
            geoalchemy2.Geometry(geometry_type="POLYGON", srid=4326),
            nullable=False,
        ),
        sa.Column("delivery_fee_paise", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("min_order_paise", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("estimated_delivery_minutes", sa.Integer(), nullable=True),
        sa.Column("is_active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint("delivery_fee_paise >= 0", name="ck_delivery_zones_fee_nonneg"),
        sa.CheckConstraint("min_order_paise >= 0", name="ck_delivery_zones_min_order_nonneg"),
    )
    op.create_index("ix_delivery_zones_restaurant_id", "delivery_zones", ["restaurant_id"])

    op.create_table(
        "orders",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("order_number", sa.String(32), nullable=False, unique=True),
        sa.Column("idempotency_key", sa.String(64), nullable=False),
        sa.Column("customer_id", sa.Uuid(as_uuid=True), sa.ForeignKey("customers.id"), nullable=False),
        sa.Column("table_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurant_tables.id"), nullable=True),
        sa.Column("delivery_zone_id", sa.Uuid(as_uuid=True), sa.ForeignKey("delivery_zones.id"), nullable=True),
        sa.Column("order_type", sa.String(20), nullable=False),
        sa.Column("status", sa.String(24), nullable=False),
        sa.Column("customer_name", sa.String(120), nullable=False),
        sa.Column("customer_phone", sa.String(20), nullable=False),
        sa.Column("delivery_address_snapshot", postgresql.JSONB(astext_type=sa.Text()), nullable=True),
        sa.Column(
            "delivery_point",
            geoalchemy2.Geography(geometry_type="POINT", srid=4326),
            nullable=True,
        ),
        sa.Column("subtotal_paise", sa.Integer(), nullable=False),
        sa.Column("tax_paise", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("delivery_fee_paise", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("discount_paise", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("total_paise", sa.Integer(), nullable=False),
        sa.Column("payment_method", sa.String(20), nullable=False),
        sa.Column("payment_status", sa.String(24), nullable=False),
        sa.Column("special_instructions", sa.Text(), nullable=True),
        sa.Column("estimated_prep_minutes", sa.Integer(), nullable=True),
        sa.Column("rejection_reason", sa.Text(), nullable=True),
        sa.Column("accepted_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("ready_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_orders_restaurant_id", "orders", ["restaurant_id"])
    op.create_index("ix_orders_order_number", "orders", ["order_number"])
    op.create_index("ix_orders_customer_id", "orders", ["customer_id"])
    op.create_index(
        "uq_orders_restaurant_idempotency",
        "orders",
        ["restaurant_id", "idempotency_key"],
        unique=True,
    )
    op.create_index("ix_orders_rest_status_created", "orders", ["restaurant_id", "status", "created_at"])
    op.create_index("ix_orders_rest_created", "orders", ["restaurant_id", "created_at"])

    op.create_table(
        "order_items",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column(
            "order_id",
            sa.Uuid(as_uuid=True),
            sa.ForeignKey("orders.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("menu_item_id", sa.Uuid(as_uuid=True), sa.ForeignKey("menu_items.id"), nullable=False),
        sa.Column("item_name_snapshot", sa.String(140), nullable=False),
        sa.Column("variant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("item_variants.id"), nullable=True),
        sa.Column("variant_name_snapshot", sa.String(80), nullable=True),
        sa.Column("unit_price_paise", sa.Integer(), nullable=False),
        sa.Column("addons_snapshot", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("quantity", sa.Integer(), nullable=False),
        sa.Column("line_total_paise", sa.Integer(), nullable=False),
        sa.Column("special_instructions", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("quantity > 0", name="ck_order_items_qty_pos"),
    )
    op.create_index("ix_order_items_restaurant_id", "order_items", ["restaurant_id"])
    op.create_index("ix_order_items_order_id", "order_items", ["order_id"])

    op.create_table(
        "order_status_history",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column(
            "order_id",
            sa.Uuid(as_uuid=True),
            sa.ForeignKey("orders.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("from_status", sa.String(24), nullable=True),
        sa.Column("to_status", sa.String(24), nullable=False),
        sa.Column("changed_by_user_id", sa.Uuid(as_uuid=True), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("note", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_order_status_history_restaurant_id", "order_status_history", ["restaurant_id"])
    op.create_index("ix_order_status_history_order_id", "order_status_history", ["order_id"])

    op.create_table(
        "payments",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("order_id", sa.Uuid(as_uuid=True), sa.ForeignKey("orders.id"), nullable=False),
        sa.Column("provider", sa.String(32), nullable=False),
        sa.Column("method", sa.String(20), nullable=False),
        sa.Column("status", sa.String(24), nullable=False),
        sa.Column("amount_paise", sa.Integer(), nullable=False),
        sa.Column("currency", sa.String(8), nullable=False, server_default="INR"),
        sa.Column("provider_order_id", sa.String(120), nullable=True, unique=True),
        sa.Column("provider_payment_id", sa.String(120), nullable=True, unique=True),
        sa.Column("provider_signature", sa.String(255), nullable=True),
        sa.Column("refund_id", sa.String(120), nullable=True),
        sa.Column("refund_amount_paise", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("failure_reason", sa.Text(), nullable=True),
        sa.Column("raw_payload", postgresql.JSONB(astext_type=sa.Text()), nullable=True),
        sa.Column("collected_by_user_id", sa.Uuid(as_uuid=True), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("collected_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_payments_restaurant_id", "payments", ["restaurant_id"])
    op.create_index("ix_payments_order_id", "payments", ["order_id"])

    op.create_table(
        "delivery_assignments",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("order_id", sa.Uuid(as_uuid=True), sa.ForeignKey("orders.id"), nullable=False, unique=True),
        sa.Column("assigned_user_id", sa.Uuid(as_uuid=True), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("driver_name", sa.String(120), nullable=True),
        sa.Column("driver_phone", sa.String(20), nullable=True),
        sa.Column("status", sa.String(24), nullable=False, server_default="PENDING"),
        sa.Column("dispatched_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("delivered_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("notes", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_delivery_assignments_restaurant_id", "delivery_assignments", ["restaurant_id"])

    op.create_table(
        "notifications",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("order_id", sa.Uuid(as_uuid=True), sa.ForeignKey("orders.id"), nullable=True),
        sa.Column("recipient_user_id", sa.Uuid(as_uuid=True), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("channel", sa.String(20), nullable=False),
        sa.Column("event_type", sa.String(40), nullable=False),
        sa.Column("title", sa.String(160), nullable=False),
        sa.Column("body", sa.Text(), nullable=False),
        sa.Column("payload", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("status", sa.String(20), nullable=False, server_default="PENDING"),
        sa.Column("attempts", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("last_error", sa.Text(), nullable=True),
        sa.Column("sent_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("acknowledged_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_notifications_restaurant_id", "notifications", ["restaurant_id"])

    op.create_table(
        "audit_logs",
        sa.Column("id", sa.Uuid(as_uuid=True), primary_key=True),
        sa.Column("restaurant_id", sa.Uuid(as_uuid=True), sa.ForeignKey("restaurants.id"), nullable=False),
        sa.Column("actor_user_id", sa.Uuid(as_uuid=True), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("actor_type", sa.String(24), nullable=False),
        sa.Column("action", sa.String(80), nullable=False),
        sa.Column("entity_type", sa.String(60), nullable=False),
        sa.Column("entity_id", sa.String(64), nullable=False),
        sa.Column("metadata", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_audit_logs_restaurant_id", "audit_logs", ["restaurant_id"])
    op.create_index("ix_audit_logs_action", "audit_logs", ["action"])
    op.create_index("ix_audit_logs_created_at", "audit_logs", ["created_at"])


def downgrade() -> None:
    for table in [
        "audit_logs",
        "notifications",
        "delivery_assignments",
        "payments",
        "order_status_history",
        "order_items",
        "orders",
        "delivery_zones",
        "qr_codes",
        "restaurant_tables",
        "item_addons",
        "item_variants",
        "menu_items",
        "categories",
        "customer_addresses",
        "customers",
        "users",
        "restaurants",
    ]:
        op.drop_table(table)
