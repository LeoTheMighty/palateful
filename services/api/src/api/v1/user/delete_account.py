"""DELETE /v1/users/me — self-service account deletion (FR-1, FR-2, FR-6–FR-9).

Order, and why (design § Architecture):

1. Refuse before touching anything: wrong confirmation (400), admin (403 —
   the rule `delete_user.py` sets, no override), Auth0 Management not
   provisioned (503).
2. `erase_user` does every row change in this request's transaction and does
   not commit.
3. The Auth0 identity is deleted *before* the commit. If that fails the
   transaction is rolled back: the person, their data and their sign-in are
   exactly as they were, and they can retry. Database errors surface in step
   2, before Auth0 is called, so they never strand a deleted identity.
4. Commit. The tombstone written in step 2 becomes visible together with the
   missing user row, which is what makes the auth-path guard race-free.
5. Purge media after the response (S3 cannot roll back).
"""

from account_deletion import auth0_management, erasure, media
from fastapi import BackgroundTasks
from pydantic import BaseModel
from utils.api.endpoint import APIException, AsyncEndpoint, success
from utils.classes.error_code import ErrorCode
from utils.models.user import User

CONFIRMATION = "DELETE"


class DeleteAccount(AsyncEndpoint):
    """Delete the caller's account, identity and data."""

    async def execute(
        self,
        params: "DeleteAccount.Params",
        background_tasks: BackgroundTasks | None = None,
    ):
        user: User = self.user
        if params.confirmation != CONFIRMATION:
            raise APIException(
                status_code=400,
                detail=f'Type "{CONFIRMATION}" to confirm account deletion.',
                code=ErrorCode.ACCOUNT_DELETION_CONFIRMATION_REQUIRED,
                retryable=False,
            )
        if user.is_admin:
            raise APIException(
                status_code=403,
                detail="Admin accounts can't be deleted from the app.",
                code=ErrorCode.ADMIN_ACCOUNT_DELETION_REFUSED,
                retryable=False,
            )
        client = auth0_management.get_auth0_management_client()
        if client is None:
            raise APIException(
                status_code=503,
                detail="Account deletion isn't available right now. Nothing was deleted.",
                code=ErrorCode.ACCOUNT_DELETION_UNAVAILABLE,
                retryable=False,
            )

        session = self.db
        try:
            result = await erasure.erase_user(session, user.id)
            if result is not None:
                await client.delete_user(result.auth0_id)
        except auth0_management.Auth0ManagementError as exc:
            await self._record_failure("auth0", user, str(exc))
            raise APIException(
                status_code=503,
                # Every row change is rolled back. The identity may still be
                # gone (a timeout after Auth0 acted); a retry then finishes
                # the deletion, because Auth0 answers 404 and that counts.
                detail="Couldn't finish deleting your account. Your data hasn't been deleted — please try again.",
                code=ErrorCode.ACCOUNT_DELETION_FAILED,
                retryable=True,
            ) from None
        except Exception as exc:
            await self._record_failure("erase", user, type(exc).__name__)
            raise

        if result is None:
            # A concurrent deletion won the row lock and already finished.
            await session.rollback()
            return success(data=DeleteAccount.Response(deleted=True, already_deleted=True))

        await session.commit()
        if background_tasks is not None:
            background_tasks.add_task(
                media.purge_user_media, result.user_id, result.deleted_recipe_ids
            )
        return success(data=DeleteAccount.Response(
            deleted=True,
            already_deleted=False,
            spaces_deleted=result.spaces_deleted,
            spaces_handed_over=result.spaces_handed_over,
        ))

    async def _record_failure(self, stage: str, user: User, reason: str) -> None:
        """Roll the deletion back, then write one `AccountDeletionFailed`
        audit row on a fresh transaction (the account still exists, so its
        id is fine to keep)."""
        await self.db.rollback()
        await erasure.write_audit(self.db, "AccountDeletionFailed", {
            "stage": stage,
            "user_id": str(user.id),
            "reason": reason,
        })
        await self.db.commit()

    class Params(BaseModel):
        confirmation: str = ""

    class Response(BaseModel):
        deleted: bool
        already_deleted: bool
        spaces_deleted: dict[str, int] = {}
        spaces_handed_over: dict[str, int] = {}
