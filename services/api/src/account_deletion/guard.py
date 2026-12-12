"""Refuse to re-provision a deleted account (FR-3).

`get_current_user`, `get_current_user_async` and the MCP authenticator create
a `users` row for any verified token whose `sub` has none. Deleting an Auth0
user does not invalidate access tokens it already issued, and Auth0 revokes
refresh tokens asynchronously, so after a deletion the person's other device
can still present a valid token. Without this guard, that request recreates
the account (plus a default calendar and starter book).

Each auth path passes `refuse_if_deleted` to `find_or_create_by` as
`before_create`: it runs inside the advisory lock, *after* the user lookup
missed and before the insert. That order is the guarantee. The deletion
deletes the `users` row and writes the tombstone in one transaction; under
READ COMMITTED a statement sees every commit an earlier statement of the same
session saw, so a lookup that observed the row gone is always followed by a
guard query that observes the tombstone. A guard run *before* the lookup has
no such guarantee — `tests/test_account_deletion_reprovision.py` commits the
deletion at exactly that moment to prove it.
"""

from __future__ import annotations

import hashlib
from datetime import UTC, datetime, timedelta

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import Session
from utils.api.endpoint import APIException
from utils.classes.error_code import ErrorCode
from utils.models.deleted_identity import DeletedIdentity

#: How long after a deletion commits every token for the identity is still
#: refused, whatever its `iat`. Covers clock skew and Auth0's eventually
#: consistent refresh-token revocation (decision D-6). A same-identity
#: re-signup inside the window is refused; after it, it gets a new account.
GUARD_WINDOW = timedelta(hours=1)

_DELETED_DETAIL = "This account has been deleted."


def sub_digest(sub: str) -> str:
    """SHA-256 of an Auth0 `sub` — the only form of it a tombstone keeps."""
    return hashlib.sha256(sub.encode("utf-8")).hexdigest()


def _cutoff_query(claims: dict):
    return select(DeletedIdentity.refuse_tokens_issued_before).where(
        DeletedIdentity.auth0_sub_sha256 == sub_digest(claims["sub"])
    )


def _issued_at(claims: dict) -> datetime | None:
    iat = claims.get("iat")
    if isinstance(iat, bool) or not isinstance(iat, int | float):
        return None
    return datetime.fromtimestamp(iat, UTC)


def _check(cutoff: datetime | None, claims: dict) -> None:
    if cutoff is None:
        return
    issued = _issued_at(claims)
    if issued is not None and issued >= cutoff:
        return  # a sign-in after the window: a new account, not a revival
    raise APIException(
        status_code=401,
        detail=_DELETED_DETAIL,
        code=ErrorCode.ACCOUNT_DELETED,
        retryable=False,
    )


def refuse_if_deleted(session: Session, claims: dict) -> None:
    """Raise 401 ACCOUNT_DELETED if `claims` is a pre-cutoff token for a
    deleted identity. A token with no usable `iat` is refused (fail closed)."""
    _check(session.execute(_cutoff_query(claims)).scalar_one_or_none(), claims)


async def refuse_if_deleted_async(session: AsyncSession, claims: dict) -> None:
    """Async twin of `refuse_if_deleted`."""
    result = await session.execute(_cutoff_query(claims))
    _check(result.scalar_one_or_none(), claims)
