"""Unit edges of `account_deletion.guard` that the real-DB evals do not reach.

E-1/E-9 (`test_account_deletion_reprovision.py`) prove the guard end to end
on Postgres. These pin the input edges: an `iat` that is not a number is
treated as missing (refused when a tombstone exists), and no tombstone
refuses nothing.
"""

from datetime import UTC, datetime, timedelta
from unittest.mock import AsyncMock, MagicMock

import pytest
from account_deletion import guard
from utils.api.endpoint import APIException
from utils.classes.error_code import ErrorCode


def _session(cutoff):
    session = MagicMock()
    session.execute.return_value.scalar_one_or_none.return_value = cutoff
    return session


def _async_session(cutoff):
    result = MagicMock()
    result.scalar_one_or_none.return_value = cutoff
    session = MagicMock()
    session.execute = AsyncMock(return_value=result)
    return session


def test_digest_is_sha256_hex_of_the_sub():
    import hashlib

    assert guard.sub_digest("auth0|x") == hashlib.sha256(b"auth0|x").hexdigest()


@pytest.mark.parametrize("iat", [True, "1700000000", None, 1.5e9])
def test_non_numeric_or_old_iat_is_refused_when_tombstoned(iat):
    cutoff = datetime.now(UTC) + timedelta(hours=1)
    claims = {"sub": "auth0|x"}
    if iat is not None:
        claims["iat"] = iat
    with pytest.raises(APIException) as exc_info:
        guard.refuse_if_deleted(_session(cutoff), claims)
    assert exc_info.value.status_code == 401
    assert exc_info.value.code == ErrorCode.ACCOUNT_DELETED.value


def test_no_tombstone_refuses_nothing():
    guard.refuse_if_deleted(_session(None), {"sub": "auth0|x"})


async def test_async_no_tombstone_refuses_nothing():
    await guard.refuse_if_deleted_async(_async_session(None), {"sub": "auth0|x", "iat": 1})


async def test_async_post_cutoff_token_passes():
    cutoff = datetime.now(UTC) - timedelta(minutes=1)
    await guard.refuse_if_deleted_async(
        _async_session(cutoff), {"sub": "auth0|x", "iat": int(datetime.now(UTC).timestamp())}
    )
