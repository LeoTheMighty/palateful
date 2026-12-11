"""Add AI consent columns to users (aicns1, Apple 5.1.2(i)).

Revision ID: aiconsent01
Revises: devrequests01
Create Date: 2026-12-11

Three nullable columns, no backfill. Every existing row starts with
`ai_consent_status = NULL`, which the API reads as "not yet asked" and treats
as NO consent: there is no silent grandfathering. Users are asked once by the
app (aicns2); until they answer, AI features stay off for them.

- `ai_consent_status`  — NULL | 'granted' | 'declined' | 'withdrawn' (CHECK).
- `ai_consent_version` — the disclosure version the user answered.
- `ai_consent_decided_at` — when the current status was set.

History is not kept here: every change writes a `service='audit'`,
`error_type='AiConsentChange'` row to `error_logs`.

Downgrade drops the columns, which loses every recorded answer; past the
first real answer, fix forward instead.
"""
from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "aiconsent01"
down_revision: str | None = "devrequests01"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("users", sa.Column("ai_consent_status", sa.String(), nullable=True))
    op.add_column("users", sa.Column("ai_consent_version", sa.String(), nullable=True))
    op.add_column(
        "users",
        sa.Column("ai_consent_decided_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_check_constraint(
        "ck_users_ai_consent_status",
        "users",
        "ai_consent_status IS NULL OR ai_consent_status IN "
        "('granted', 'declined', 'withdrawn')",
    )


def downgrade() -> None:
    op.drop_constraint("ck_users_ai_consent_status", "users", type_="check")
    op.drop_column("users", "ai_consent_decided_at")
    op.drop_column("users", "ai_consent_version")
    op.drop_column("users", "ai_consent_status")
