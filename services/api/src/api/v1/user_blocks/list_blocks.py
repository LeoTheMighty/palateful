"""GET /v1/users/me/blocks — the users the caller has blocked (ugcrb1).

Only the caller's own blocks: nobody can list who has blocked them.
Newest first.
"""

from __future__ import annotations

from datetime import datetime

from api.v1.user_blocks import guard
from api.v1.user_blocks.block_user import BlockedUserInfo
from pydantic import BaseModel
from sqlalchemy import select
from utils.api.endpoint import AsyncEndpoint, success
from utils.models.user import User
from utils.models.user_block import UserBlock


class ListBlocks(AsyncEndpoint):
    """List the caller's active blocks."""

    async def execute(self):
        user: User = self.user

        rows = (
            await self.db.execute(
                select(UserBlock, User)
                .join(User, UserBlock.blocked_id == User.id)
                .where(
                    UserBlock.blocker_id == guard.as_uuid(user.id),
                    UserBlock.archived_at.is_(None),
                )
                .order_by(UserBlock.created_at.desc())
            )
        ).all()

        blocks = [
            ListBlocks.Entry(user=BlockedUserInfo.of(blocked), blocked_at=block.created_at)
            for block, blocked in rows
        ]
        return success(data=ListBlocks.Response(blocks=blocks, count=len(blocks)))

    class Entry(BaseModel):
        user: BlockedUserInfo
        blocked_at: datetime

    class Response(BaseModel):
        blocks: list[ListBlocks.Entry]
        count: int
