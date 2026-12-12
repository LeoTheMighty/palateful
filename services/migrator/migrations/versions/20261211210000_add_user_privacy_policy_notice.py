"""Add privacy-policy notice columns to users (pvnote1, policy §9).

Revision ID: pvnotice01
Revises: userblocks01
Create Date: 2026-12-11

Two nullable columns, no backfill. Every existing row starts NULL, which the
API reads as "never told": those users see the in-app notice once, on the
first open after the release that carries it, and the app records the version
here. New rows are stamped with the current version at creation by the model's
Python-side defaults (`utils/models/user.py`), so a new account is never shown
the notice.

- `privacy_policy_version_notified` — the `Version X.Y` the user was told about.
- `privacy_policy_notified_at`      — when.

History is not kept here: every change writes a `service='audit'`,
`error_type='PrivacyPolicyNotice'` row to `error_logs`.

Downgrade drops the columns, which loses the record of notice given; past the
first real acknowledgement, fix forward instead.
"""
from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "pvnotice01"
down_revision: str | None = "userblocks01"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column("privacy_policy_version_notified", sa.String(), nullable=True),
    )
    op.add_column(
        "users",
        sa.Column("privacy_policy_notified_at", sa.DateTime(timezone=True), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("users", "privacy_policy_notified_at")
    op.drop_column("users", "privacy_policy_version_notified")
