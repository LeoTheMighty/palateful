"""E-1 / E-9 — a still-valid token never recreates a deleted user.

Workstream account-deletion (plan 78df0d), phase 1. The failure this whole
feature turns on: `get_current_user`, `get_current_user_async` and the MCP
authenticator each `find_or_create_by(User, auth0_id=sub)` on every request,
and deleting an Auth0 user does not invalidate access tokens already issued.
So once the rows are gone, the next request from any device still holding a
token recreates the account.

Each test here runs the real auth function against a real Postgres schema
with only the JWT signature check stubbed. A test passes only if the token is
refused with 401 ACCOUNT_DELETED *and* no `users` row exists for the identity
afterwards.

The interleaving tests are the ones that can tell a correct guard from a
misplaced one: the deletion is held open on a second connection and
committed at the exact moment the auth path issues its user lookup. A guard
that runs before the lookup sees no tombstone, the lookup then sees no user,
and the user is recreated — the test fails. A guard after the lookup sees the
tombstone, because both commit in one transaction.
"""

# ruff: noqa: F811 — acct_db is a fixture imported from the harness by design

from __future__ import annotations

import uuid
from contextlib import contextmanager
from unittest.mock import patch

import pytest
from account_deletion_harness import (  # noqa: F401 (acct_db is a fixture)
    ACCOUNT_DELETED,
    Seed,
    StubVerifier,
    acct_db,
    claims_for,
    now_epoch,
    sub_digest,
)
from sqlalchemy import create_engine, event, text
from sqlalchemy.ext.asyncio import create_async_engine
from sqlalchemy.pool import NullPool

PATHS = ("sync", "async", "mcp")


# ---------------------------------------------------------------------------
# Driving the three real auth paths
# ---------------------------------------------------------------------------


async def _authenticate(path: str, acct_db, claims: dict, on_engine=None):
    """Run one real user-creating auth path with `claims` as the verified
    token. `on_engine(sync_engine)` may attach listeners before the call."""
    from utils.services.async_database import AsyncDatabase
    from utils.services.database import Database

    verifier = StubVerifier(claims)
    header = "Bearer not-a-real-jwt"
    with patch("utils.services.auth0.get_auth0_verifier", return_value=verifier):
        if path == "async":
            engine = create_async_engine(acct_db.async_url, poolclass=NullPool)
            if on_engine:
                on_engine(engine.sync_engine)
            database = AsyncDatabase(engine=engine)
            try:
                from dependencies import get_current_user_async

                return await get_current_user_async(authorization=header, database=database)
            finally:
                await database.close()
                await engine.dispose()

        engine = create_engine(acct_db.url, poolclass=NullPool)
        if on_engine:
            on_engine(engine)
        try:
            if path == "sync":
                from dependencies import get_current_user

                database = Database(engine=engine)
                try:
                    return await get_current_user(authorization=header, database=database)
                finally:
                    database.close()

            import mcp_server.auth as mcp_auth

            with patch.object(mcp_auth, "Database", lambda: Database(engine=engine)):
                user, database = await mcp_auth._authenticate(header)
            database.close()
            return user
        finally:
            engine.dispose()


async def _expect_refused(coro, path: str, marker: str, acct_db, sub: str) -> None:
    """Await an auth call that must be refused. Fails with a RED marker if it
    returned a user (re-provisioned) or refused the wrong way."""
    try:
        await coro
    except Exception as exc:  # noqa: BLE001 — the refusal is the assertion
        rows = _users_for(acct_db, sub)
        if rows:
            pytest.fail(
                f"RED[E-1:{path}:{marker}] the user was re-provisioned "
                f"(users rows now {rows}) before the call raised "
                f"{type(exc).__name__}: {exc}"
            )
        _assert_refused(exc, path)
        return
    pytest.fail(
        f"RED[E-1:{path}:{marker}] a token issued before the deletion authenticated "
        f"and re-provisioned the user (users rows now {_users_for(acct_db, sub)})"
    )


def _assert_refused(exc: BaseException, path: str) -> None:
    status = getattr(exc, "status_code", None)
    code = getattr(exc, "code", None)
    assert status == 401 and code == ACCOUNT_DELETED, (
        f"RED[E-1:{path}:wrong-refusal] expected 401/ACCOUNT_DELETED({ACCOUNT_DELETED}), "
        f"got {type(exc).__name__} status={status} code={code}: {exc}"
    )


def _users_for(acct_db, sub: str) -> int:
    return acct_db.count("users", "auth0_id = :s", s=sub)


@contextmanager
def _pending_deletion(acct_db, user: dict):
    """Delete `user` and write its tombstone on a second connection, without
    committing. Yields a `commit()` callable. Mirrors what the deletion
    transaction leaves behind at commit (design § Erasure 6–7)."""
    engine = create_engine(acct_db.url, poolclass=NullPool)
    conn = engine.connect()
    txn = conn.begin()
    conn.execute(text("DELETE FROM users WHERE id = :u"), {"u": user["id"]})
    if acct_db.table_exists("deleted_identities"):
        conn.execute(
            text(
                "INSERT INTO deleted_identities (id, auth0_sub_sha256, "
                "refuse_tokens_issued_before, created_at, updated_at) VALUES "
                "(:id, :h, now() + interval '1 hour', now(), now())"
            ),
            {"id": uuid.uuid4(), "h": sub_digest(user["auth0_id"])},
        )
    state = {"committed": False}

    def commit():
        if not state["committed"]:
            txn.commit()
            state["committed"] = True

    try:
        yield commit
    finally:
        if not state["committed"]:
            txn.rollback()
        conn.close()
        engine.dispose()


def _commit_before_user_lookup(commit):
    """Attach a listener that commits the pending deletion immediately
    before the auth path's first `SELECT … FROM users`. The guard's own
    query (`deleted_identities`) and advisory-lock statements do not match."""

    def attach(sync_engine):
        @event.listens_for(sync_engine, "before_cursor_execute")
        def _before(conn, cursor, statement, parameters, context, executemany):
            s = " ".join(statement.split()).lower()
            if s.startswith("select") and " from users" in s:
                commit()

    return attach


# ---------------------------------------------------------------------------
# E-1
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("path", PATHS)
async def test_committed_deletion_refuses_pre_cutoff_token(acct_db, path):
    seed = Seed(acct_db)
    user = seed.user()
    books_before = acct_db.count("recipe_books")
    with _pending_deletion(acct_db, user) as commit:
        commit()

    claims = claims_for(user["auth0_id"], iat=now_epoch() - 60, email=user["email"])
    await _expect_refused(
        _authenticate(path, acct_db, claims), path, "recreated", acct_db, user["auth0_id"]
    )
    assert acct_db.count("recipe_books") == books_before, f"RED[E-1:{path}:book-written]"


@pytest.mark.parametrize("path", PATHS)
async def test_deletion_committing_at_the_user_lookup_still_refuses(acct_db, path):
    """The interleaving a guard-before-lookup gets wrong."""
    seed = Seed(acct_db)
    user = seed.user()
    claims = claims_for(user["auth0_id"], iat=now_epoch() - 60, email=user["email"])

    with _pending_deletion(acct_db, user) as commit:
        await _expect_refused(
            _authenticate(path, acct_db, claims, on_engine=_commit_before_user_lookup(commit)),
            path, "recreated-at-lookup", acct_db, user["auth0_id"],
        )


@pytest.mark.parametrize("path", PATHS)
async def test_token_without_iat_is_refused_for_a_deleted_identity(acct_db, path):
    seed = Seed(acct_db)
    user = seed.user()
    with _pending_deletion(acct_db, user) as commit:
        commit()
    claims = claims_for(user["auth0_id"], iat=None, email=user["email"])
    await _expect_refused(
        _authenticate(path, acct_db, claims), path, "no-iat-recreated", acct_db, user["auth0_id"]
    )


@pytest.mark.parametrize("path", PATHS)
async def test_control_unrelated_identity_still_signs_in(acct_db, path):
    """control: the guard must not refuse identities it has no tombstone for."""
    seed = Seed(acct_db)
    other = seed.user()
    deleted = seed.user()
    with _pending_deletion(acct_db, deleted) as commit:
        commit()
    user = await _authenticate(
        path, acct_db, claims_for(other["auth0_id"], iat=now_epoch() - 60, email=other["email"])
    )
    assert str(user.id) == str(other["id"])


# ---------------------------------------------------------------------------
# E-9
# ---------------------------------------------------------------------------


# Not the sync path: its `_ensure_default_calendar` calls `Database.create`
# (which commits) inside `begin_nested()`, so the sync dependency cannot
# provision ANY brand-new user — a pre-existing defect unrelated to deletion,
# filed as debug-syncprov1. The sync path is still covered for refusal above.
@pytest.mark.parametrize("path", ("async", "mcp"))
async def test_signin_after_the_cutoff_gets_a_fresh_account(acct_db, path):
    if not acct_db.table_exists("deleted_identities"):
        pytest.fail("RED[E-9:no-tombstone-table] deleted_identities does not exist")
    seed = Seed(acct_db)
    user = seed.user()
    with _pending_deletion(acct_db, user) as commit:
        commit()
    # Move the cutoff into the past: this token was issued after it.
    acct_db.execute(
        "UPDATE deleted_identities SET refuse_tokens_issued_before = now() - interval '1 minute' "
        "WHERE auth0_sub_sha256 = :h",
        h=sub_digest(user["auth0_id"]),
    )
    fresh = await _authenticate(
        path, acct_db, claims_for(user["auth0_id"], iat=now_epoch(), email=user["email"])
    )
    assert str(fresh.id) != str(user["id"])
    assert _users_for(acct_db, user["auth0_id"]) == 1
    owned_recipes = acct_db.scalar(
        "SELECT count(*) FROM recipes r JOIN recipe_book_users m "
        "ON m.recipe_book_id = r.recipe_book_id WHERE m.user_id = :u",
        u=fresh.id,
    )
    assert owned_recipes == 0
