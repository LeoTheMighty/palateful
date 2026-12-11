"""Add deleted_identities — tombstones left by self-service account deletion.

Revision ID: deletedids01
Revises: devrequests01
Create Date: 2026-12-11

Workstream account-deletion (plan 78df0d), phase 1 (adl101); PRD FR-3.

One row per deleted Auth0 identity: the SHA-256 of its `sub` (never the raw
id) and the cutoff before which any token for it is refused. Every user-
creating auth path reads it after its user lookup, so a still-valid token
cannot re-provision a deleted account.

Additive: nothing reads the table until the guard ships with it, and it is
empty until the deletion endpoint runs. Downgrade drops it — safe, but after
the first deletion it reopens re-provisioning for any token still unexpired.
"""
from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "deletedids01"
down_revision: str | None = "devrequests01"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "deleted_identities",
        sa.Column("id", sa.UUID(), primary_key=True),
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
        sa.Column("auth0_sub_sha256", sa.String(64), nullable=False),
        sa.Column(
            "refuse_tokens_issued_before",
            sa.DateTime(timezone=True),
            nullable=False,
        ),
        sa.UniqueConstraint(
            "auth0_sub_sha256", name="deleted_identities_auth0_sub_sha256_key"
        ),
    )


def downgrade() -> None:
    op.drop_table("deleted_identities")
