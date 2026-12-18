"""API-side privacy-policy notice glue (pvnote1, policy §9): the state shape.

The predicate is `utils.models.user.privacy_policy_needs_notice`; this module
only turns it into what the app reads from `GET /v1/users/me` and gets back
from `PUT /v1/users/me/privacy-policy-notice`.
"""

from datetime import datetime

from pydantic import BaseModel
from utils.models.user import PRIVACY_POLICY_VERSION, privacy_policy_needs_notice


class PrivacyPolicyState(BaseModel):
    """The user's privacy-policy notice record as the app reads it."""

    # The `Version X.Y` on https://palateful.app/privacy right now.
    current_version: str
    # The version the user was last told about. None = never: an account that
    # predates pvnote1 (new accounts are stamped with `current_version`).
    notified_version: str | None = None
    notified_at: datetime | None = None
    # Show the notice: never told, or told about an older version.
    needs_notice: bool


def privacy_policy_state(user) -> PrivacyPolicyState:
    return PrivacyPolicyState(
        current_version=PRIVACY_POLICY_VERSION,
        notified_version=getattr(user, "privacy_policy_version_notified", None),
        notified_at=getattr(user, "privacy_policy_notified_at", None),
        needs_notice=privacy_policy_needs_notice(user),
    )
