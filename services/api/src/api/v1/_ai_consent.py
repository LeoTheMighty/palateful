"""API-side AI consent glue (aicns1): the typed refusal and the state shape.

The predicate itself is `utils.models.user.has_ai_consent`; the provider
backstop is `utils.services.ai_consent`. This module only turns them into what
the app sees.
"""

from datetime import datetime

from pydantic import BaseModel
from utils.api.endpoint import APIException
from utils.classes.error_code import ErrorCode
from utils.models.user import (
    AI_CONSENT_VERSION,
    ai_consent_needs_prompt,
    has_ai_consent,
)
from utils.services.ai_consent import AI_CONSENT_REQUIRED_MESSAGE

AI_CONSENT_NOT_ASKED = "not_asked"


class AiConsentState(BaseModel):
    """The user's AI consent as the app reads it (`GET /v1/users/me`)."""

    # "not_asked" | "granted" | "declined" | "withdrawn"
    status: str
    # What the server enforces: True only for a grant of `current_version`.
    active: bool
    # The disclosure version the user answered, if they have.
    version: str | None = None
    decided_at: datetime | None = None
    # The disclosure version the server currently requires for a grant.
    current_version: str
    # Show the consent screen: never answered, or granted an older disclosure.
    needs_prompt: bool


def ai_consent_state(user) -> AiConsentState:
    return AiConsentState(
        status=getattr(user, "ai_consent_status", None) or AI_CONSENT_NOT_ASKED,
        active=has_ai_consent(user),
        version=getattr(user, "ai_consent_version", None),
        decided_at=getattr(user, "ai_consent_decided_at", None),
        current_version=AI_CONSENT_VERSION,
        needs_prompt=ai_consent_needs_prompt(user),
    )


def require_ai_consent(user) -> None:
    """Raise a 403 `AI_CONSENT_REQUIRED` unless `user` has consented to AI.

    `data.needs_prompt` tells the app whether to show the consent screen (the
    user has not answered, or answered an older disclosure) or to point at
    Settings (the user declined or withdrew).
    """
    if has_ai_consent(user):
        return
    raise APIException(
        status_code=403,
        detail=AI_CONSENT_REQUIRED_MESSAGE,
        code=ErrorCode.AI_CONSENT_REQUIRED,
        retryable=False,
        data={"needs_prompt": ai_consent_needs_prompt(user)},
    )
