"""DELETE /v1/users/{user_id}/block — lift a block the caller holds (ugcrb1).

Archives the row rather than deleting it (the rate limit and moderation
history both read it). Restores nothing: a friendship the block removed, or
a request or invitation it declined or revoked, stays gone. Only the caller's
own block is lifted; if the other user also blocked the caller, that block
still applies.
"""

from __future__ import annotations

import uuid
from datetime import UTC, datetime

from api.v1.user_blocks import guard
from pydantic import BaseModel
from utils.api.endpoint import APIException, AsyncEndpoint, success
from utils.classes.error_code import ErrorCode
from utils.models.user import User


class UnblockUser(AsyncEndpoint):
    """Unblock a user."""

    async def execute(self, user_id: uuid.UUID):
        user: User = self.user

        block = await guard.find_own_block(self.db, user.id, user_id)
        if block is None:
            raise APIException(
                status_code=404,
                detail="You have not blocked this user",
                code=ErrorCode.BLOCK_NOT_FOUND,
            )

        block.archived_at = datetime.now(UTC)
        await self.db.commit()

        return success(data=UnblockUser.Response(unblocked=True))

    class Response(BaseModel):
        unblocked: bool
