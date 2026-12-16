"""POST /v1/reports — report a user, recipe or recipe book (ugcrb1).

Apple guideline 1.2. A report is a `user_feedbacks` row with
`category = 'report'`, written by the same `store_feedback` as
`POST /v1/users/me/feedback`, so it reaches Leo by the existing channels:
the admin push fan-out (`notify_admins_new_feedback`), the in-app admin
inbox (`GET /v1/admin/feedback`), and
`services/api/scripts/fetch_feedback.py --category report`.

The target and reason live in `context` (JSONB), with a snapshot of the
target's label and owner taken at report time, so the report still reads
after the content is renamed or deleted:

    {"target_type": "recipe", "target_id": "...", "reason": "spam",
     "target_label": "Pad Thai", "reported_user_id": "...",
     "recipe_book_id": "..."}

`reported_user_id` is the user for a user report and the book's owner for
content. Reporting does not block; the client calls the block endpoint for
that. Rate limit: the friend-request endpoint's (`MAX_REQUESTS_PER_DAY`
reports per rolling 24h).
"""

from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta
from typing import Literal

from api.v1.friends.send_request import MAX_REQUESTS_PER_DAY
from api.v1.user.create_user_feedback import store_feedback
from api.v1.user_blocks.guard import as_uuid
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import func, select
from utils.api.endpoint import APIException, AsyncEndpoint, success
from utils.classes.error_code import ErrorCode
from utils.models.recipe import Recipe
from utils.models.recipe_book import RecipeBook
from utils.models.recipe_book_user import RecipeBookUser
from utils.models.user import User
from utils.models.user_feedback import FEEDBACK_MAX_BODY_LENGTH, UserFeedback

REPORT_CATEGORY = "report"
REPORT_DETAILS_MAX_LENGTH = 1000


class CreateReport(AsyncEndpoint):
    """File a report into the feedback inbox."""

    async def execute(self, params: CreateReport.Params):
        user: User = self.user
        me = as_uuid(user.id)

        if params.target_type == "user" and params.target_id == me:
            raise APIException(
                status_code=400,
                detail="You cannot report yourself",
                code=ErrorCode.CANNOT_REPORT_SELF,
            )

        context = await self._describe_target(params)

        day_ago = datetime.now(UTC) - timedelta(days=1)
        reports_today = (
            await self.db.execute(
                select(func.count(UserFeedback.id)).where(
                    UserFeedback.user_id == me,
                    UserFeedback.category == REPORT_CATEGORY,
                    UserFeedback.created_at >= day_ago,
                )
            )
        ).scalar()
        if reports_today >= MAX_REQUESTS_PER_DAY:
            raise APIException(
                status_code=429,
                detail=f"You can only send {MAX_REQUESTS_PER_DAY} reports per day",
                code=ErrorCode.RATE_LIMITED,
            )

        context["reason"] = params.reason
        body = (
            f'Report ({params.reason}) — {params.target_type} "{context["target_label"]}"'
        )
        if params.details:
            body = f"{body}: {params.details}"

        feedback = await store_feedback(
            self.db,
            user_id=me,
            body=body[:FEEDBACK_MAX_BODY_LENGTH],
            category=REPORT_CATEGORY,
            context=context,
        )

        return success(
            data=CreateReport.Response(id=str(feedback.id), status=feedback.status),
            status=201,
        )

    async def _describe_target(self, params: CreateReport.Params) -> dict:
        """Look the target up (404 if it does not exist) and snapshot it."""
        context: dict = {
            "target_type": params.target_type,
            "target_id": str(params.target_id),
        }

        if params.target_type == "user":
            target = await self._get(User, params.target_id, ErrorCode.USER_NOT_FOUND)
            context["target_label"] = (
                f"@{target.username}" if target.username else target.name or str(target.id)
            )
            context["reported_user_id"] = str(target.id)
            return context

        if params.target_type == "recipe":
            recipe = await self._get(Recipe, params.target_id, ErrorCode.RECIPE_NOT_FOUND)
            context["target_label"] = recipe.name
            context["recipe_book_id"] = str(recipe.recipe_book_id)
            book_id = recipe.recipe_book_id
        else:
            book = await self._get(
                RecipeBook, params.target_id, ErrorCode.RECIPE_BOOK_NOT_FOUND
            )
            context["target_label"] = book.name
            book_id = book.id

        owner_id = (
            await self.db.execute(
                select(RecipeBookUser.user_id)
                .where(
                    RecipeBookUser.recipe_book_id == book_id,
                    RecipeBookUser.role == "owner",
                )
                .order_by(RecipeBookUser.created_at)
                .limit(1)
            )
        ).scalar_one_or_none()
        context["reported_user_id"] = str(owner_id) if owner_id else None
        return context

    async def _get(self, model, target_id: uuid.UUID, code: ErrorCode):
        row = (
            await self.db.execute(select(model).where(model.id == target_id))
        ).scalar_one_or_none()
        if row is None:
            raise APIException(
                status_code=404,
                detail="The reported item was not found",
                code=code,
            )
        return row

    class Params(BaseModel):
        model_config = ConfigDict(extra="forbid")

        target_type: Literal["user", "recipe", "recipe_book"]
        target_id: uuid.UUID
        reason: Literal["spam", "harassment", "inappropriate", "impersonation", "other"]
        details: str | None = Field(default=None, max_length=REPORT_DETAILS_MAX_LENGTH)

        @field_validator("details")
        @classmethod
        def _strip_details(cls, v: str | None) -> str | None:
            if v is None:
                return None
            stripped = v.strip()
            return stripped or None

    class Response(BaseModel):
        id: str
        status: str
