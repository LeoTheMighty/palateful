"""POST /v1/users/{user_id}/block — block another user (ugcrb1).

What a block does, in this transaction:

- records the block (one row, blocker → blocked);
- removes any friendship between the two (both rows) — not restored by
  unblocking;
- declines pending friend requests between them, either direction;
- revokes pending invitations between them, either direction, including an
  email invitation addressed to the other user's email.

What it deliberately does not do: change any shared space (recipe book,
shopping list, pantry, calendar, meal event) both already belong to. Both
keep their access; the blocker can leave, or remove the other as owner, with
the existing endpoints. Removing either side automatically would let a
block evict an owner from their own book, or cost the blocker theirs.

The blocked user is not notified. From then on every send path refuses
both of them with 403 `USER_BLOCKED` (`guard.ensure_not_blocked`), and
user search hides each from the other.

Idempotent: blocking an already-blocked user returns 200 with
`already_blocked: true` and changes nothing. Rate limit: the friend-request
endpoint's (`MAX_REQUESTS_PER_DAY` per rolling 24h, counting block rows
created, so block/unblock cycles count).
"""

from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta

from api.v1.friends.send_request import MAX_REQUESTS_PER_DAY
from api.v1.user_blocks import guard
from pydantic import BaseModel
from sqlalchemy import and_, delete, func, literal, or_, select, update
from sqlalchemy.dialects.postgresql import insert as pg_insert
from utils.api.endpoint import APIException, AsyncEndpoint, success
from utils.classes.error_code import ErrorCode
from utils.models.friend_request import FriendRequest
from utils.models.friendship import Friendship
from utils.models.invitation import Invitation
from utils.models.user import User
from utils.models.user_block import UserBlock


class BlockedUserInfo(BaseModel):
    id: str
    username: str | None = None
    name: str | None = None
    picture: str | None = None

    @classmethod
    def of(cls, user: User) -> BlockedUserInfo:
        return cls(
            id=str(user.id),
            username=user.username,
            name=user.name,
            picture=user.picture,
        )


def _between(col_a, col_b, a: uuid.UUID, b: uuid.UUID):
    """`(col_a, col_b)` is `(a, b)` or `(b, a)`."""
    return or_(
        and_(col_a == a, col_b == b),
        and_(col_a == b, col_b == a),
    )


def _invited(sender: User, recipient: User):
    """A pending invitation from `sender` that reaches `recipient`, by id or
    by email. A NULL email compares as NULL, so it never matches."""
    return and_(
        Invitation.from_user_id == sender.id,
        or_(
            Invitation.to_user_id == recipient.id,
            func.lower(Invitation.to_email) == func.lower(literal(recipient.email)),
        ),
    )


class BlockUser(AsyncEndpoint):
    """Block a user."""

    async def execute(self, user_id: uuid.UUID):
        user: User = self.user
        me = guard.as_uuid(user.id)

        if user_id == me:
            raise APIException(
                status_code=400,
                detail="You cannot block yourself",
                code=ErrorCode.CANNOT_BLOCK_SELF,
            )

        target = (
            await self.db.execute(select(User).where(User.id == user_id))
        ).scalar_one_or_none()
        if target is None:
            raise APIException(
                status_code=404,
                detail="User not found",
                code=ErrorCode.USER_NOT_FOUND,
            )

        if await guard.find_own_block(self.db, me, target.id) is not None:
            return self._respond(target, already_blocked=True)

        day_ago = datetime.now(UTC) - timedelta(days=1)
        blocks_today = (
            await self.db.execute(
                select(func.count(UserBlock.id)).where(
                    UserBlock.blocker_id == me,
                    UserBlock.created_at >= day_ago,
                )
            )
        ).scalar()
        if blocks_today >= MAX_REQUESTS_PER_DAY:
            raise APIException(
                status_code=429,
                detail=f"You can only block {MAX_REQUESTS_PER_DAY} users per day",
                code=ErrorCode.RATE_LIMITED,
            )

        inserted = await self.db.execute(
            pg_insert(UserBlock)
            .values(id=uuid.uuid4(), blocker_id=me, blocked_id=target.id)
            .on_conflict_do_nothing(
                index_elements=[UserBlock.blocker_id, UserBlock.blocked_id],
                index_where=UserBlock.archived_at.is_(None),
            )
            .returning(UserBlock.id)
        )
        if inserted.scalar_one_or_none() is None:
            # A concurrent request blocked first and did the severing. No
            # rollback: nothing was written, and a rollback would expire
            # `target` before the response reads it.
            return self._respond(target, already_blocked=True)

        await self._sever(user, target)
        await self.db.commit()
        return self._respond(target, already_blocked=False)

    async def _sever(self, user: User, target: User) -> None:
        me = guard.as_uuid(user.id)
        await self.db.execute(
            delete(Friendship).where(
                _between(Friendship.user_id, Friendship.friend_id, me, target.id)
            )
        )
        await self.db.execute(
            update(FriendRequest)
            .where(
                FriendRequest.status == "pending",
                _between(
                    FriendRequest.from_user_id,
                    FriendRequest.to_user_id,
                    me,
                    target.id,
                ),
            )
            .values(status="declined")
        )
        await self.db.execute(
            update(Invitation)
            .where(
                Invitation.status == "pending",
                Invitation.archived_at.is_(None),
                or_(_invited(user, target), _invited(target, user)),
            )
            .values(status="revoked")
        )

    @staticmethod
    def _respond(target: User, *, already_blocked: bool):
        return success(
            data=BlockUser.Response(
                blocked_user=BlockedUserInfo.of(target),
                already_blocked=already_blocked,
            ),
            status=200 if already_blocked else 201,
        )

    class Response(BaseModel):
        blocked_user: BlockedUserInfo
        already_blocked: bool
