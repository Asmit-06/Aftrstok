"""Initial schema with all 10 tables, CHECK constraints, and partial indexes.

Revision ID: 0001_initial
Revises:
Create Date: 2026-12-11 00:00:00.000000
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision: str = "0001_initial"
down_revision: Union[str, None] = None
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # 1. kitchens
    op.create_table(
        "kitchens",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("slug", sa.String(length=60), nullable=False),
        sa.Column("name", sa.String(length=120), nullable=False),
        sa.Column("area", sa.String(length=80), nullable=False),
        sa.Column("lat", sa.Double(), nullable=False),
        sa.Column("lng", sa.Double(), nullable=False),
        sa.Column(
            "pos_provider",
            sa.String(length=60),
            server_default="Petpooja (simulated)",
            nullable=False,
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.CheckConstraint("lat BETWEEN -90 AND 90", name="ck_kitchens_lat"),
        sa.CheckConstraint("lng BETWEEN -180 AND 180", name="ck_kitchens_lng"),
        sa.PrimaryKeyConstraint("id", name="pk_kitchens"),
        sa.UniqueConstraint("slug", name="uq_kitchens_slug"),
    )

    # 2. buyers
    op.create_table(
        "buyers",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("slug", sa.String(length=60), nullable=False),
        sa.Column("company_name", sa.String(length=120), nullable=False),
        sa.Column(
            "industry",
            sa.Enum(
                "COSMETICS",
                "BIODIESEL",
                "MUSHROOM_FARM",
                name="buyerindustry",
                native_enum=False,
            ),
            nullable=False,
        ),
        sa.Column("area", sa.String(length=80), nullable=False),
        sa.Column("lat", sa.Double(), nullable=False),
        sa.Column("lng", sa.Double(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.CheckConstraint("lat BETWEEN -90 AND 90", name="ck_buyers_lat"),
        sa.CheckConstraint("lng BETWEEN -180 AND 180", name="ck_buyers_lng"),
        sa.PrimaryKeyConstraint("id", name="pk_buyers"),
        sa.UniqueConstraint("slug", name="uq_buyers_slug"),
    )

    # 3. orders (created before bins because bins.order_id references orders.id)
    op.create_table(
        "orders",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("buyer_id", sa.Uuid(), nullable=False),
        sa.Column(
            "category",
            sa.Enum(
                "CITRUS_PEEL",
                "COFFEE_GROUNDS",
                "USED_OIL",
                name="bincategory",
                native_enum=False,
            ),
            nullable=False,
        ),
        sa.Column("required_kg", sa.Numeric(precision=10, scale=2), nullable=False),
        sa.Column("pooled_kg", sa.Numeric(precision=10, scale=2), nullable=False),
        sa.Column("bin_count", sa.Integer(), nullable=False),
        sa.Column(
            "status",
            sa.Enum(
                "POOLED",
                "ROUTED",
                "IN_TRANSIT",
                "COMPLETED",
                name="orderstatus",
                native_enum=False,
            ),
            nullable=False,
        ),
        sa.Column("buyer_price_per_kg", sa.Numeric(precision=8, scale=2), nullable=False),
        sa.Column("kitchen_payout_per_kg", sa.Numeric(precision=8, scale=2), nullable=False),
        sa.Column("disposal_fee_per_kg", sa.Numeric(precision=8, scale=2), nullable=False),
        sa.Column("buyer_total_inr", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("kitchen_payout_total_inr", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column(
            "telemetry",
            postgresql.JSONB(astext_type=sa.Text()),
            server_default=sa.text("'{}'::jsonb"),
            nullable=False,
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("routed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint("required_kg > 0", name="ck_orders_required_positive"),
        sa.CheckConstraint("pooled_kg >= required_kg", name="ck_orders_pooled_covers_required"),
        sa.CheckConstraint("bin_count >= 1", name="ck_orders_bins_positive"),
        sa.ForeignKeyConstraint(
            ["buyer_id"],
            ["buyers.id"],
            name="fk_orders_buyer_id_buyers",
            ondelete="RESTRICT",
        ),
        sa.PrimaryKeyConstraint("id", name="pk_orders"),
    )
    op.create_index(
        "ix_orders_buyer_created",
        "orders",
        ["buyer_id", sa.text("created_at DESC")],
        unique=False,
    )
    op.create_index("ix_orders_status", "orders", ["status"], unique=False)

    # 4. bins
    op.create_table(
        "bins",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("kitchen_id", sa.Uuid(), nullable=False),
        sa.Column(
            "category",
            sa.Enum(
                "CITRUS_PEEL",
                "COFFEE_GROUNDS",
                "USED_OIL",
                name="bincategory",
                native_enum=False,
            ),
            nullable=False,
        ),
        sa.Column("label", sa.String(length=40), nullable=False),
        sa.Column(
            "state",
            sa.Enum(
                "EMPTY_SANITIZED",
                "FILLING",
                "QC_PENDING",
                "VERIFIED_PURE",
                "CONTAMINATED_LOCKED",
                "LOCKED_IN_POOL",
                "IN_TRANSIT",
                name="binstate",
                native_enum=False,
            ),
            server_default="EMPTY_SANITIZED",
            nullable=False,
        ),
        sa.Column("weight_kg", sa.Numeric(precision=10, scale=2), server_default="0", nullable=False),
        sa.Column("purity_score", sa.Numeric(precision=5, scale=2), nullable=True),
        sa.Column(
            "contaminants",
            postgresql.JSONB(astext_type=sa.Text()),
            server_default=sa.text("'[]'::jsonb"),
            nullable=False,
        ),
        sa.Column("grade", sa.String(length=40), nullable=True),
        sa.Column("fix_hint", sa.Text(), nullable=True),
        sa.Column(
            "verdict_source",
            sa.Enum(
                "LIVE",
                "FALLBACK_CACHE",
                name="verdictsource",
                native_enum=False,
            ),
            nullable=True,
        ),
        sa.Column("last_image_hash", sa.CHAR(length=64), nullable=True),
        sa.Column("last_verified_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("qc_started_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "qc_prev_state",
            sa.Enum(
                "EMPTY_SANITIZED",
                "FILLING",
                "QC_PENDING",
                "VERIFIED_PURE",
                "CONTAMINATED_LOCKED",
                "LOCKED_IN_POOL",
                "IN_TRANSIT",
                name="qc_prev_state",
                native_enum=False,
            ),
            nullable=True,
        ),
        sa.Column("order_id", sa.Uuid(), nullable=True),
        sa.Column("locked_weight_kg", sa.Numeric(precision=10, scale=2), nullable=True),
        sa.Column("version", sa.Integer(), server_default="1", nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.CheckConstraint("weight_kg >= 0", name="ck_bins_weight_nonneg"),
        sa.CheckConstraint(
            "state <> 'EMPTY_SANITIZED' OR weight_kg = 0",
            name="ck_bins_empty_has_no_weight",
        ),
        sa.CheckConstraint(
            "(state IN ('LOCKED_IN_POOL', 'IN_TRANSIT')) = (order_id IS NOT NULL)",
            name="ck_bins_order_iff_locked",
        ),
        sa.CheckConstraint(
            "state NOT IN ('LOCKED_IN_POOL', 'IN_TRANSIT') OR locked_weight_kg IS NOT NULL",
            name="ck_bins_locked_has_locked_weight",
        ),
        sa.CheckConstraint(
            "state NOT IN ('VERIFIED_PURE', 'LOCKED_IN_POOL', 'IN_TRANSIT') OR purity_score IS NOT NULL",
            name="ck_bins_sellable_has_purity",
        ),
        sa.CheckConstraint(
            "state <> 'QC_PENDING' OR (qc_started_at IS NOT NULL AND qc_prev_state IS NOT NULL)",
            name="ck_bins_qc_has_timer",
        ),
        sa.ForeignKeyConstraint(
            ["kitchen_id"],
            ["kitchens.id"],
            name="fk_bins_kitchen_id_kitchens",
            ondelete="RESTRICT",
        ),
        sa.ForeignKeyConstraint(
            ["order_id"],
            ["orders.id"],
            name="fk_bins_order_id_orders",
            ondelete="RESTRICT",
        ),
        sa.PrimaryKeyConstraint("id", name="pk_bins"),
        sa.UniqueConstraint("kitchen_id", "category", name="uq_bins_kitchen_category"),
    )
    op.create_index("ix_bins_state_category", "bins", ["state", "category"], unique=False)
    op.create_index(
        "ix_bins_pool",
        "bins",
        ["category", "kitchen_id"],
        unique=False,
        postgresql_where=sa.text("state = 'VERIFIED_PURE'"),
    )
    op.create_index(
        "ix_bins_qc_sweep",
        "bins",
        ["qc_started_at"],
        unique=False,
        postgresql_where=sa.text("state = 'QC_PENDING'"),
    )
    op.create_index(
        "ix_bins_order",
        "bins",
        ["order_id"],
        unique=False,
        postgresql_where=sa.text("order_id IS NOT NULL"),
    )

    # 5. order_stops
    op.create_table(
        "order_stops",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("order_id", sa.Uuid(), nullable=False),
        sa.Column("bin_id", sa.Uuid(), nullable=False),
        sa.Column("kitchen_id", sa.Uuid(), nullable=False),
        sa.Column("weight_kg", sa.Numeric(precision=10, scale=2), nullable=False),
        sa.Column("sequence_no", sa.Integer(), nullable=True),
        sa.Column("picked_up_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "out_of_sequence",
            sa.Boolean(),
            server_default=sa.text("false"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["bin_id"],
            ["bins.id"],
            name="fk_order_stops_bin_id_bins",
            ondelete="RESTRICT",
        ),
        sa.ForeignKeyConstraint(
            ["kitchen_id"],
            ["kitchens.id"],
            name="fk_order_stops_kitchen_id_kitchens",
            ondelete="RESTRICT",
        ),
        sa.ForeignKeyConstraint(
            ["order_id"],
            ["orders.id"],
            name="fk_order_stops_order_id_orders",
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id", name="pk_order_stops"),
        sa.UniqueConstraint("order_id", "bin_id", name="uq_order_stops_order_bin"),
        sa.UniqueConstraint("order_id", "sequence_no", name="uq_order_stops_order_seq"),
    )
    op.create_index("ix_order_stops_bin", "order_stops", ["bin_id"], unique=False)

    # 6. order_routes
    op.create_table(
        "order_routes",
        sa.Column("order_id", sa.Uuid(), nullable=False),
        sa.Column(
            "source",
            sa.Enum(
                "OSRM",
                "LOCAL_FALLBACK",
                name="routesource",
                native_enum=False,
            ),
            nullable=False,
        ),
        sa.Column("distance_km", sa.Numeric(precision=8, scale=2), nullable=False),
        sa.Column("duration_min", sa.Numeric(precision=8, scale=1), nullable=False),
        sa.Column("geometry", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("diversion_co2_kg", sa.Numeric(precision=10, scale=2), nullable=False),
        sa.Column("transport_co2_kg", sa.Numeric(precision=10, scale=2), nullable=False),
        sa.Column("co2_saved_kg_estimated", sa.Numeric(precision=10, scale=2), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["order_id"],
            ["orders.id"],
            name="fk_order_routes_order_id_orders",
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("order_id", name="pk_order_routes"),
    )

    # 7. audit_log
    op.create_table(
        "audit_log",
        sa.Column("id", sa.BigInteger(), sa.Identity(always=False), nullable=False),
        sa.Column("bin_id", sa.Uuid(), nullable=False),
        sa.Column("seq", sa.Integer(), nullable=False),
        sa.Column(
            "from_state",
            sa.Enum(
                "EMPTY_SANITIZED",
                "FILLING",
                "QC_PENDING",
                "VERIFIED_PURE",
                "CONTAMINATED_LOCKED",
                "LOCKED_IN_POOL",
                "IN_TRANSIT",
                name="from_state",
                native_enum=False,
            ),
            nullable=True,
        ),
        sa.Column(
            "to_state",
            sa.Enum(
                "EMPTY_SANITIZED",
                "FILLING",
                "QC_PENDING",
                "VERIFIED_PURE",
                "CONTAMINATED_LOCKED",
                "LOCKED_IN_POOL",
                "IN_TRANSIT",
                name="to_state",
                native_enum=False,
            ),
            nullable=False,
        ),
        sa.Column(
            "actor",
            sa.Enum(
                "POS_WEBHOOK",
                "KITCHEN_SCAN",
                "AI_GATEKEEPER",
                "BUYER_ORDER",
                "DRIVER_SCAN",
                "SYSTEM",
                name="actor",
                native_enum=False,
            ),
            nullable=False,
        ),
        sa.Column(
            "meta",
            postgresql.JSONB(astext_type=sa.Text()),
            server_default=sa.text("'{}'::jsonb"),
            nullable=False,
        ),
        sa.Column("prev_hash", sa.CHAR(length=64), nullable=False),
        sa.Column("hash", sa.CHAR(length=64), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["bin_id"],
            ["bins.id"],
            name="fk_audit_log_bin_id_bins",
            ondelete="RESTRICT",
        ),
        sa.PrimaryKeyConstraint("id", name="pk_audit_log"),
        sa.UniqueConstraint("bin_id", "seq", name="uq_audit_bin_seq"),
    )

    # 8. wallet_transactions
    op.create_table(
        "wallet_transactions",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("kitchen_id", sa.Uuid(), nullable=False),
        sa.Column("order_id", sa.Uuid(), nullable=True),
        sa.Column("bin_id", sa.Uuid(), nullable=True),
        sa.Column(
            "type",
            sa.Enum(
                "PAYOUT",
                "DISPOSAL_SAVING",
                name="wallettxntype",
                native_enum=False,
            ),
            nullable=False,
        ),
        sa.Column("amount_inr", sa.Numeric(precision=12, scale=2), nullable=False),
        sa.Column("kg", sa.Numeric(precision=10, scale=2), nullable=False),
        sa.Column("note", sa.String(length=120), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.CheckConstraint("amount_inr >= 0", name="ck_wallet_amount_nonneg"),
        sa.ForeignKeyConstraint(
            ["bin_id"],
            ["bins.id"],
            name="fk_wallet_transactions_bin_id_bins",
            ondelete="RESTRICT",
        ),
        sa.ForeignKeyConstraint(
            ["kitchen_id"],
            ["kitchens.id"],
            name="fk_wallet_transactions_kitchen_id_kitchens",
            ondelete="RESTRICT",
        ),
        sa.ForeignKeyConstraint(
            ["order_id"],
            ["orders.id"],
            name="fk_wallet_transactions_order_id_orders",
            ondelete="RESTRICT",
        ),
        sa.PrimaryKeyConstraint("id", name="pk_wallet_transactions"),
        sa.UniqueConstraint("order_id", "bin_id", "type", name="uq_wallet_order_bin_type"),
    )
    op.create_index(
        "ix_wallet_kitchen_created",
        "wallet_transactions",
        ["kitchen_id", sa.text("created_at DESC")],
        unique=False,
    )

    # 9. idempotency_keys
    op.create_table(
        "idempotency_keys",
        sa.Column("key", sa.String(length=128), nullable=False),
        sa.Column("endpoint", sa.String(length=64), nullable=False),
        sa.Column("request_hash", sa.CHAR(length=64), nullable=False),
        sa.Column("status_code", sa.SmallInteger(), nullable=False),
        sa.Column("response_json", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("key", "endpoint", name="pk_idempotency_keys"),
    )

    # 10. ai_verdict_cache
    op.create_table(
        "ai_verdict_cache",
        sa.Column("image_hash", sa.CHAR(length=64), nullable=False),
        sa.Column("detected_category", sa.String(length=20), nullable=False),
        sa.Column("purity_score", sa.Numeric(precision=5, scale=2), nullable=False),
        sa.Column(
            "contaminants",
            postgresql.JSONB(astext_type=sa.Text()),
            server_default=sa.text("'[]'::jsonb"),
            nullable=False,
        ),
        sa.Column("grade", sa.String(length=40), nullable=True),
        sa.Column("fix_hint", sa.Text(), nullable=True),
        sa.Column("model", sa.String(length=60), nullable=False),
        sa.Column("latency_ms", sa.Integer(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("image_hash", name="pk_ai_verdict_cache"),
    )


def downgrade() -> None:
    op.drop_table("ai_verdict_cache")
    op.drop_table("idempotency_keys")
    op.drop_index("ix_wallet_kitchen_created", table_name="wallet_transactions")
    op.drop_table("wallet_transactions")
    op.drop_table("audit_log")
    op.drop_table("order_routes")
    op.drop_index("ix_order_stops_bin", table_name="order_stops")
    op.drop_table("order_stops")
    op.drop_index("ix_bins_order", table_name="bins")
    op.drop_index("ix_bins_qc_sweep", table_name="bins")
    op.drop_index("ix_bins_pool", table_name="bins")
    op.drop_index("ix_bins_state_category", table_name="bins")
    op.drop_table("bins")
    op.drop_index("ix_orders_status", table_name="orders")
    op.drop_index("ix_orders_buyer_created", table_name="orders")
    op.drop_table("orders")
    op.drop_table("buyers")
    op.drop_table("kitchens")
