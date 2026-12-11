"""PUT /v1/users/me/ai-consent — grant, decline or withdraw AI consent (aicns1)."""

from datetime import UTC, datetime

from api.v1._ai_consent import AI_CONSENT_NOT_ASKED, AiConsentState, ai_consent_state
from pydantic import BaseModel, Field
from utils.api.endpoint import APIException, AsyncEndpoint, success
from utils.classes.error_code import ErrorCode
from utils.models.error_log import ErrorLog
from utils.models.user import (
    AI_CONSENT_DECLINED,
    AI_CONSENT_GRANTED,
    AI_CONSENT_VERSION,
    AI_CONSENT_WITHDRAWN,
    User,
)


def _next_status(previous: str | None, granted: bool) -> str:
    """Yes is always "granted". No after a grant is a withdrawal, and stays one."""
    if granted:
        return AI_CONSENT_GRANTED
    if previous in (AI_CONSENT_GRANTED, AI_CONSENT_WITHDRAWN):
        return AI_CONSENT_WITHDRAWN
    return AI_CONSENT_DECLINED


class SetAiConsent(AsyncEndpoint):
    """Record the user's answer to the AI-consent screen or Settings toggle.

    One consent covers every AI feature (Leo, 2026-12-11). A grant must name
    the current disclosure version, so an app showing outdated text cannot
    record consent to text the user never saw. Every change writes a
    `service="audit"`, `error_type="AiConsentChange"` error_logs row in the same
    transaction; a repeat of the current answer writes nothing.

    Withdrawal takes effect for the next unit of AI work: every entry point and
    background task reads consent when it runs. Past chat threads are kept
    (the user can delete them); see docs/AI_CONSENT.md.
    """

    async def execute(self, params: "SetAiConsent.Params"):
        user: User = self.user

        if params.granted and params.disclosure_version != AI_CONSENT_VERSION:
            raise APIException(
                status_code=409,
                detail=(
                    "The AI disclosure you were shown is out of date. Update the "
                    "app to review the current one."
                ),
                code=ErrorCode.AI_CONSENT_VERSION_MISMATCH,
                retryable=False,
                data={"current_version": AI_CONSENT_VERSION},
            )

        previous = user.ai_consent_status
        status = _next_status(previous, params.granted)
        if status != previous or params.disclosure_version != user.ai_consent_version:
            user.ai_consent_status = status
            user.ai_consent_version = params.disclosure_version
            user.ai_consent_decided_at = datetime.now(UTC)
            # Ids and versions only: the row outlives a deleted user.
            self.db.add(
                ErrorLog(
                    service="audit",
                    error_type="AiConsentChange",
                    error_message=(
                        f"AI consent {previous or AI_CONSENT_NOT_ASKED} -> {status} "
                        f"(disclosure {params.disclosure_version}) for user {user.id}"
                    ),
                    user_id=user.id,
                )
            )
            await self.db.commit()
            await self.db.refresh(user)

        return success(data=ai_consent_state(user))

    class Params(BaseModel):
        granted: bool
        # The disclosure version the app displayed (AI_CONSENT_VERSION).
        disclosure_version: str = Field(min_length=1, max_length=32)

    Response = AiConsentState
