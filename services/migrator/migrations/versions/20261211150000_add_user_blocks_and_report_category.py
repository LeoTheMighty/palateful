"""Add user_blocks, and a 'report' category on user_feedbacks.

Revision ID: userblocks01
Revises: devrequests01
Create Date: 2026-12-11

Story ugcrb1 (Apple guideline 1.2: block and report).

`user_blocks` — one row per block. Unblock archives the row instead of
deleting it, so `uq_user_blocks_active_pair` is a *partial* unique index
(at most one active block per ordered pair) and the per-day rate limit can
count block/unblock cycles. Both FKs cascade: deleting either account
removes its blocks.

`user_feedbacks.category` gains 'report'. Reports reuse the feedback inbox
(same table, same admin push fan-out, same `fetch_feedback.py`); the report
target and reason live in the existing `context` JSONB.

Downgrade drops `user_blocks` and restores the four-value category CHECK.
The CHECK restore fails while any 'report' row exists — deliberately: a
downgrade must not silently delete user reports. Archive or export them
first, or fix forward.
"""
from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "userblocks01"
down_revision: str | None = "devrequests01"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

_CATEGORY_CHECK = "ck_user_feedbacks_category"
_CATEGORIES_WITH_REPORT = "'bug', 'idea', 'praise', 'other', 'report'"
_CATEGORIES_WITHOUT_REPORT = "'bug', 'idea', 'praise', 'other'"


def upgrade() -> None:
    op.create_table(
        "user_blocks",
        sa.Column(
            "id",
            sa.UUID(),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.Column("archived_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "blocker_id",
            sa.UUID(),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "blocked_id",
            sa.UUID(),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.CheckConstraint(
            "blocker_id <> blocked_id",
            name="ck_user_blocks_not_self",
        ),
    )
    op.create_index(
        "uq_user_blocks_active_pair",
        "user_blocks",
        ["blocker_id", "blocked_id"],
        unique=True,
        postgresql_where=sa.text("archived_at IS NULL"),
    )
    op.create_index(
        "ix_user_blocks_blocked_active",
        "user_blocks",
        ["blocked_id"],
        postgresql_where=sa.text("archived_at IS NULL"),
    )
    op.create_index(
        "ix_user_blocks_blocker_created",
        "user_blocks",
        ["blocker_id", "created_at"],
    )

    op.drop_constraint(_CATEGORY_CHECK, "user_feedbacks", type_="check")
    op.create_check_constraint(
        _CATEGORY_CHECK,
        "user_feedbacks",
        f"category IS NULL OR category IN ({_CATEGORIES_WITH_REPORT})",
    )


def downgrade() -> None:
    op.drop_constraint(_CATEGORY_CHECK, "user_feedbacks", type_="check")
    op.create_check_constraint(
        _CATEGORY_CHECK,
        "user_feedbacks",
        f"category IS NULL OR category IN ({_CATEGORIES_WITHOUT_REPORT})",
    )

    op.drop_index("ix_user_blocks_blocker_created", table_name="user_blocks")
    op.drop_index("ix_user_blocks_blocked_active", table_name="user_blocks")
    op.drop_index("uq_user_blocks_active_pair", table_name="user_blocks")
    op.drop_table("user_blocks")
