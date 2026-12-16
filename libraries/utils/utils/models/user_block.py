"""UserBlock model — one user blocking another (Apple guideline 1.2).

A row is created by the blocker and is one-directional on disk; its *effect*
is symmetric: neither user can send the other a friend request, invitation or
membership, and neither finds the other in user search. The single predicate
every send path uses lives in `services/api/src/api/v1/user_blocks/guard.py`.

Unblock archives the row (`archived_at`) rather than deleting it, so the
per-day rate limit counts block/unblock cycles and the history survives for
moderation. At most one *active* row per (blocker, blocked) pair, enforced by
a partial unique index.

Both foreign keys `ON DELETE CASCADE`: deleting either account removes its
blocks, and a cascading FK is not a blocking one for account deletion's
schema guard (`feat/account-deletion`, E-5).
"""

import uuid
from typing import TYPE_CHECKING

from sqlalchemy import UUID, CheckConstraint, ForeignKey, Index, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from utils.models.base import Base

if TYPE_CHECKING:
    from utils.models.user import User


class UserBlock(Base):
    """`blocker` has blocked `blocked` (active while `archived_at` is NULL)."""

    __tablename__ = "user_blocks"

    blocker_id: Mapped[uuid.UUID] = mapped_column(
        UUID,
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )
    blocked_id: Mapped[uuid.UUID] = mapped_column(
        UUID,
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )

    blocker: Mapped["User"] = relationship(foreign_keys=[blocker_id])
    blocked: Mapped["User"] = relationship(foreign_keys=[blocked_id])

    __table_args__ = (
        CheckConstraint(
            "blocker_id <> blocked_id",
            name="ck_user_blocks_not_self",
        ),
        Index(
            "uq_user_blocks_active_pair",
            "blocker_id",
            "blocked_id",
            unique=True,
            postgresql_where=text("archived_at IS NULL"),
        ),
        Index(
            "ix_user_blocks_blocked_active",
            "blocked_id",
            postgresql_where=text("archived_at IS NULL"),
        ),
        Index(
            "ix_user_blocks_blocker_created",
            "blocker_id",
            "created_at",
        ),
    )

    def __repr__(self) -> str:
        return self.get_repr(["id", "blocker_id", "blocked_id", "archived_at"])
