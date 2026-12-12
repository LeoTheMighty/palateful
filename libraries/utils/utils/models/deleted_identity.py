"""DeletedIdentity — the tombstone a self-service account deletion leaves.

Workstream account-deletion (plan 78df0d), FR-3. Every authenticated request
runs `find_or_create_by(User, auth0_id=sub)`, and deleting an Auth0 user does
not invalidate access tokens it already holds, so without this row the next
request from the deleted person's other device recreates the account. The
auth paths refuse a token for this identity whose `iat` is before
`refuse_tokens_issued_before` (see `services/api/src/account_deletion/guard.py`).

Holds the SHA-256 of the Auth0 `sub`, never the raw id, email or name. A row
is inert once every token issued before its cutoff has expired; rows are tiny
and kept.
"""

from datetime import datetime

from sqlalchemy import DateTime, String
from sqlalchemy.orm import Mapped, mapped_column

from utils.models.base import Base


class DeletedIdentity(Base):
    """A deleted Auth0 identity and the token-issue cutoff it is refused before."""

    __tablename__ = "deleted_identities"

    auth0_sub_sha256: Mapped[str] = mapped_column(String(64), unique=True, nullable=False)
    refuse_tokens_issued_before: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )

    def __repr__(self) -> str:
        return self.get_repr(["id", "refuse_tokens_issued_before"])
