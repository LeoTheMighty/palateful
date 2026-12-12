"""PUT /v1/users/me/privacy-policy-notice — record that the user was told (pvnote1)."""

from datetime import UTC, datetime

from api.v1._privacy_policy import PrivacyPolicyState, privacy_policy_state
from pydantic import BaseModel, Field
from utils.api.endpoint import APIException, AsyncEndpoint, success
from utils.classes.error_code import ErrorCode
from utils.models.error_log import ErrorLog
from utils.models.user import PRIVACY_POLICY_VERSION, User


class AcknowledgePrivacyPolicy(AsyncEndpoint):
    """Record that the app showed this user the privacy-policy update notice.

    The app calls this when the user dismisses the notice or opens the policy
    from it (policy §9: "the app tells you the next time you open it"). The
    version must be the current one: the notice carries the "what changed"
    copy for the app's `kPrivacyPolicyVersion`, and a build whose constant lags
    the server's would otherwise record notice of a change it never described.
    Idempotent: a repeat for the recorded version writes nothing. Every change
    writes a `service="audit"`, `error_type="PrivacyPolicyNotice"` error_logs
    row in the same transaction, so there is a history of notice given.
    """

    async def execute(self, params: "AcknowledgePrivacyPolicy.Params"):
        user: User = self.user

        if params.version != PRIVACY_POLICY_VERSION:
            raise APIException(
                status_code=409,
                detail=(
                    "This app describes a different version of the privacy policy "
                    "than the current one. Update the app to see what changed."
                ),
                code=ErrorCode.PRIVACY_POLICY_VERSION_MISMATCH,
                retryable=False,
                data={"current_version": PRIVACY_POLICY_VERSION},
            )

        previous = user.privacy_policy_version_notified
        if previous != params.version:
            user.privacy_policy_version_notified = params.version
            user.privacy_policy_notified_at = datetime.now(UTC)
            # Ids and versions only: the row outlives a deleted user.
            self.db.add(
                ErrorLog(
                    service="audit",
                    error_type="PrivacyPolicyNotice",
                    error_message=(
                        f"Privacy policy notice {previous or 'none'} -> "
                        f"{params.version} for user {user.id}"
                    ),
                    user_id=user.id,
                )
            )
            await self.db.commit()
            await self.db.refresh(user)

        return success(data=privacy_policy_state(user))

    class Params(BaseModel):
        # The policy version the app's notice described (kPrivacyPolicyVersion).
        version: str = Field(min_length=1, max_length=16)

    Response = PrivacyPolicyState
