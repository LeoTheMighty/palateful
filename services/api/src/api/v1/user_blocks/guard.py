"""The one block predicate (ugcrb1).

Every path by which one user can reach another — a friend request, an
invitation, a direct membership add, an invite link or share code, user
search — consults this module and nothing else. A block is created by one
user but its effect is symmetric: neither side can reach the other.

- `find_block(db, a, b)` — the active block between two users, either
  direction, or None. The only query a send path makes.
- `ensure_not_blocked(db, actor_id, other_id)` — the guard a send path
  calls; raises 403 `USER_BLOCKED`.
- `blocked_user_ids(viewer_id)` / `BLOCKED_USER_IDS_SQL` — the ids a viewer
  must not be shown, for search filters (ORM and raw-SQL forms of the same
  statement, so the two cannot drift).

Mock-database endpoint tests script `db.execute` results positionally, so
the `mock_async_db` fixture stubs `find_block` (tests/conftest.py). The real
query is exercised against Postgres in tests/test_user_blocks.py.
"""

from __future__ import annotations

import uuid

from sqlalchemy import Uuid, and_, bindparam, column, or_, select, text
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.sql.selectable import TextualSelect
from utils.api.endpoint import APIException
from utils.classes.error_code import ErrorCode
from utils.models.user_block import UserBlock

# Ids of every user in an active block with :block_viewer_id, either
# direction. Used verbatim by the raw-SQL search tier and, through
# `blocked_user_ids`, by every ORM filter.
BLOCKED_USER_IDS_SQL = (
    "SELECT CASE WHEN ub.blocker_id = :block_viewer_id "
    "THEN ub.blocked_id ELSE ub.blocker_id END AS user_id "
    "FROM user_blocks ub "
    "WHERE ub.archived_at IS NULL "
    "AND (ub.blocker_id = :block_viewer_id OR ub.blocked_id = :block_viewer_id)"
)

BLOCKER_DETAIL = "You've blocked this user. Unblock them to continue."
BLOCKED_DETAIL = "You can't interact with this user."


def as_uuid(value: uuid.UUID | str) -> uuid.UUID:
    return value if isinstance(value, uuid.UUID) else uuid.UUID(str(value))


def blocked_user_ids(viewer_id: uuid.UUID) -> TextualSelect:
    """A one-column select of the user ids hidden from `viewer_id`.

    Usable as `User.id.notin_(blocked_user_ids(viewer.id))`. The column is
    NOT NULL, so NOT IN never meets a NULL and never empties a result.
    """
    return (
        text(BLOCKED_USER_IDS_SQL)
        .bindparams(bindparam("block_viewer_id", value=viewer_id, type_=Uuid))
        .columns(column("user_id", Uuid))
    )


async def find_block(
    db: AsyncSession,
    user_a: uuid.UUID | str,
    user_b: uuid.UUID | str,
) -> UserBlock | None:
    """The active block between two users in either direction, or None.

    When both have blocked each other, `user_a`'s own block wins, so the
    guard tells a blocker they are the one who blocked.
    """
    a, b = as_uuid(user_a), as_uuid(user_b)
    result = await db.execute(
        select(UserBlock)
        .where(
            UserBlock.archived_at.is_(None),
            or_(
                and_(UserBlock.blocker_id == a, UserBlock.blocked_id == b),
                and_(UserBlock.blocker_id == b, UserBlock.blocked_id == a),
            ),
        )
        .order_by((UserBlock.blocker_id == a).desc())
        .limit(1)
    )
    return result.scalars().first()


async def find_own_block(
    db: AsyncSession,
    blocker_id: uuid.UUID | str,
    blocked_id: uuid.UUID | str,
) -> UserBlock | None:
    """The active block `blocker_id` holds on `blocked_id` (one direction)."""
    result = await db.execute(
        select(UserBlock).where(
            UserBlock.blocker_id == as_uuid(blocker_id),
            UserBlock.blocked_id == as_uuid(blocked_id),
            UserBlock.archived_at.is_(None),
        )
    )
    return result.scalars().first()


async def ensure_not_blocked(
    db: AsyncSession,
    actor_id: uuid.UUID | str,
    other_id: uuid.UUID | str,
) -> None:
    """Raise 403 `USER_BLOCKED` if either user has blocked the other.

    Both directions get the same code; only the wording differs, and it
    tells the blocked user nothing they could not infer from being refused.
    """
    block = await find_block(db, actor_id, other_id)
    if block is None:
        return
    detail = (
        BLOCKER_DETAIL
        if block.blocker_id == as_uuid(actor_id)
        else BLOCKED_DETAIL
    )
    raise APIException(
        status_code=403,
        detail=detail,
        code=ErrorCode.USER_BLOCKED,
    )
