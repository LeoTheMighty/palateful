"""E-2 / E-3 / E-8 — `DELETE /v1/users/me`, end to end on a real schema.

Workstream account-deletion (plan 78df0d), phase 3. The API runs on the
throwaway Postgres from `account_deletion_harness`; only the two outside
services are faked, at their boundary: the Auth0 Management API (a fake
client in place of `get_auth0_management_client()`; the real client is
tested separately against an `httpx.MockTransport`) and S3 (a fake boto
client in place of `account_deletion.media._s3_client()`).

The E-3 tests compare a row-count fingerprint of every table before and
after. `error_logs` is excluded from the fingerprint and asserted on
separately, because a refused or failed deletion is *supposed* to leave an
audit row there.
"""

# ruff: noqa: F811 — acct_db is a fixture imported from the harness by design

from __future__ import annotations

import asyncio
import importlib
import json
import uuid
from contextlib import contextmanager
from unittest.mock import patch

import httpx
import pytest
from account_deletion_harness import (  # noqa: F401 (acct_db is a fixture)
    Seed,
    acct_db,
    sub_digest,
)

CONFIRM = {"confirmation": "DELETE"}


def _module(name: str, marker: str):
    try:
        return importlib.import_module(name)
    except ImportError as exc:
        pytest.fail(f"RED[{marker}] {name} missing: {exc}")


class FakeAuth0:
    def __init__(self, error: Exception | None = None):
        self.calls: list[str] = []
        self.error = error

    async def delete_user(self, auth0_id: str) -> None:
        self.calls.append(auth0_id)
        if self.error is not None:
            raise self.error


class FakeS3:
    def __init__(self, objects: dict[str, set[str]], fail: bool = False):
        self.objects = {b: set(keys) for b, keys in objects.items()}
        self.fail = fail
        self.deleted: list[tuple[str, str]] = []

    def list_objects_v2(self, Bucket, Prefix, **kwargs):  # noqa: N803 — boto signature
        if self.fail:
            raise RuntimeError("s3 unavailable")
        keys = sorted(k for k in self.objects.get(Bucket, set()) if k.startswith(Prefix))
        return {"Contents": [{"Key": k} for k in keys], "IsTruncated": False}

    def delete_objects(self, Bucket, Delete):  # noqa: N803
        for obj in Delete["Objects"]:
            self.objects[Bucket].discard(obj["Key"])
            self.deleted.append((Bucket, obj["Key"]))
        return {"Deleted": Delete["Objects"]}


@contextmanager
def _client(acct_db, user_id, *, auth0=None, s3=None, buckets=("in-b", "out-b", "imp-b")):
    """TestClient with the DB, the caller, Auth0 and S3 bound to fakes."""
    from config import settings
    from dependencies import get_async_database, get_current_user_async
    from fastapi.testclient import TestClient
    from main import app
    from sqlalchemy.ext.asyncio import AsyncSession, create_async_engine
    from sqlalchemy.pool import NullPool
    from utils.models.user import User
    from utils.services.async_database import AsyncDatabase

    async def _database():
        engine = create_async_engine(acct_db.async_url, poolclass=NullPool)
        database = AsyncDatabase(engine=engine)
        try:
            yield database
        finally:
            await database.close()
            await engine.dispose()

    async def _user():
        engine = create_async_engine(acct_db.async_url, poolclass=NullPool)
        try:
            async with AsyncSession(engine, expire_on_commit=False) as session:
                return await session.get(User, user_id)
        finally:
            await engine.dispose()

    mgmt = _module("account_deletion.auth0_management", "E-2:no-auth0-client")
    media = _module("account_deletion.media", "E-8:no-media-module")
    saved = dict(app.dependency_overrides)
    app.dependency_overrides[get_async_database] = _database
    app.dependency_overrides[get_current_user_async] = _user
    failures: list[dict] = []
    with (
        patch.object(mgmt, "get_auth0_management_client", return_value=auth0),
        patch.object(media, "_s3_client", return_value=s3 or FakeS3({})),
        patch.object(media, "record_purge_failure",
                     side_effect=lambda **kw: failures.append(kw)),
        patch.object(settings, "parser_inputs_bucket", buckets[0]),
        patch.object(settings, "parser_outputs_bucket", buckets[1]),
        patch.object(settings, "s3_imports_bucket", buckets[2]),
    ):
        try:
            with TestClient(app) as client:
                client.purge_failures = failures
                yield client
        finally:
            app.dependency_overrides.clear()
            app.dependency_overrides.update(saved)


def _delete(client, body=CONFIRM):
    resp = client.request("DELETE", "/v1/users/me", json=body)
    if resp.status_code in (404, 405):
        pytest.fail(f"RED[E-2:no-route] DELETE /v1/users/me → {resp.status_code}")
    return resp


def _fingerprint(acct_db) -> dict:
    counts = acct_db.table_counts()
    counts.pop("error_logs", None)
    return counts


def _audit_rows(acct_db, error_type: str, user_id) -> list[dict]:
    return acct_db.rows(
        "SELECT user_id, error_message FROM error_logs WHERE service = 'audit' "
        "AND error_type = :t AND error_message LIKE :p",
        t=error_type, p=f"%{user_id}%",
    )


# ---------------------------------------------------------------------------
# E-2
# ---------------------------------------------------------------------------


def test_confirmed_deletion_removes_account_identity_and_writes_tombstone(acct_db):
    s = Seed(acct_db)
    a = s.user(name="Ana Delete")
    auth0 = FakeAuth0()
    with _client(acct_db, a["id"], auth0=auth0) as client:
        resp = _delete(client)
    assert resp.status_code == 200, f"RED[E-2:status] {resp.status_code} {resp.text}"
    body = resp.json()
    data = body.get("data", body)
    assert data["deleted"] is True
    assert auth0.calls == [a["auth0_id"]], "RED[E-2:auth0-not-called-once]"
    assert acct_db.count("users", "id = :u", u=a["id"]) == 0
    assert acct_db.count(
        "deleted_identities", "auth0_sub_sha256 = :h", h=sub_digest(a["auth0_id"])
    ) == 1
    audit = _audit_rows(acct_db, "AccountDeletionAudit", a["id"])
    assert len(audit) == 1 and audit[0]["user_id"] is None
    assert a["email"] not in audit[0]["error_message"]
    assert a["name"] not in audit[0]["error_message"]


def test_second_request_after_a_won_deletion_reports_already_deleted(acct_db):
    """The row lock serialises two deletions; the loser must not call Auth0
    again or fail — the outcome the user asked for already holds."""
    s = Seed(acct_db)
    a = s.user()
    auth0 = FakeAuth0()
    with _client(acct_db, a["id"], auth0=auth0) as client:
        first = _delete(client)
        # The caller dependency resolves the (now deleted) user from a stale
        # read; simulate it by serving the pre-deletion row object again.
        from utils.models.user import User

        stale = User(id=a["id"], auth0_id=a["auth0_id"], is_admin=False)
        from dependencies import get_current_user_async
        from main import app

        app.dependency_overrides[get_current_user_async] = lambda: stale
        second = _delete(client)
    assert first.status_code == 200
    assert second.status_code == 200, second.text
    body = second.json()
    assert body.get("data", body)["already_deleted"] is True
    assert auth0.calls == [a["auth0_id"]]


# ---------------------------------------------------------------------------
# E-3
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "case, expected_status, expected_code",
    [
        ("auth0-error", 503, 47),
        ("not-configured", 503, 46),
        ("admin", 403, 48),
        ("wrong-confirmation", 400, 49),
    ],
)
def test_a_deletion_that_cannot_finish_changes_nothing(acct_db, case, expected_status, expected_code):
    mgmt = _module("account_deletion.auth0_management", "E-3:no-auth0-client")
    s = Seed(acct_db)
    user = s.user(is_admin=(case == "admin"))
    s.chat(user)
    s.book(user, name="kept")
    auth0 = None if case == "not-configured" else FakeAuth0(
        error=mgmt.Auth0ManagementError("upstream 500") if case == "auth0-error" else None
    )
    body = {"confirmation": "delete"} if case == "wrong-confirmation" else CONFIRM
    before = _fingerprint(acct_db)
    with _client(acct_db, user["id"], auth0=auth0) as client:
        resp = _delete(client, body)
    assert resp.status_code == expected_status, f"RED[E-3:{case}] {resp.status_code} {resp.text}"
    assert resp.json().get("error_code") == expected_code, resp.text
    assert _fingerprint(acct_db) == before, f"RED[E-3:{case}:rows-changed]"
    assert acct_db.count("deleted_identities", "auth0_sub_sha256 = :h",
                         h=sub_digest(user["auth0_id"])) == 0
    if case == "auth0-error":
        assert auth0.calls == [user["auth0_id"]]
        failed = _audit_rows(acct_db, "AccountDeletionFailed", user["id"])
        assert len(failed) == 1 and json.loads(failed[0]["error_message"])["stage"] == "auth0"
    elif auth0 is not None:
        assert auth0.calls == [], f"RED[E-3:{case}:auth0-called]"


# ---------------------------------------------------------------------------
# E-8
# ---------------------------------------------------------------------------


def test_media_for_deleted_content_is_purged_and_shared_photos_stay(acct_db):
    s = Seed(acct_db)
    a = s.user()
    b = s.user()
    solo = s.book(a)
    r1 = s.recipe(solo)
    shared = s.book(a, members=((b, "editor"),))
    hr = s.recipe(shared)
    u, bid = a["id"], b["id"]
    s3 = FakeS3({
        "in-b": {f"uploads/{u}/x.jpg", f"recipe-photos/{u}/{r1}/p.jpg",
                 f"recipe-photos/{u}/{hr}/p.jpg", f"recipe-photos/{bid}/{hr}/q.jpg"},
        "out-b": {f"results/{u}/r.json", f"manifests/{u}/m.json", f"results/{bid}/r.json"},
        "imp-b": {f"imports/{u}/i.jpg", f"imports/{bid}/i.jpg"},
    })
    with _client(acct_db, a["id"], auth0=FakeAuth0(), s3=s3) as client:
        resp = _delete(client)
    assert resp.status_code == 200, resp.text
    assert s3.objects == {
        "in-b": {f"recipe-photos/{u}/{hr}/p.jpg", f"recipe-photos/{bid}/{hr}/q.jpg"},
        "out-b": {f"results/{bid}/r.json"},
        "imp-b": {f"imports/{bid}/i.jpg"},
    }, f"RED[E-8:wrong-objects] remaining={s3.objects}"
    assert client.purge_failures == []


def test_media_purge_failure_keeps_the_deletion_and_records_it(acct_db):
    s = Seed(acct_db)
    a = s.user()
    with _client(acct_db, a["id"], auth0=FakeAuth0(), s3=FakeS3({}, fail=True)) as client:
        resp = _delete(client)
    assert resp.status_code == 200, resp.text
    assert acct_db.count("users", "id = :u", u=a["id"]) == 0
    assert len(client.purge_failures) == 1, f"RED[E-8:failure-not-recorded] {client.purge_failures}"
    assert str(a["id"]) in json.dumps(client.purge_failures[0], default=str)


def test_record_purge_failure_writes_an_audit_row_without_identity(acct_db):
    media = _module("account_deletion.media", "E-8:no-media-module")
    from utils.services.database import Database

    uid = uuid.uuid4()
    media.record_purge_failure(
        user_id=uid, prefixes=[f"uploads/{uid}/"], error=RuntimeError("x"),
        database_factory=lambda: Database(engine=acct_db.engine),
    )
    rows = _audit_rows(acct_db, "AccountDeletionMediaPurge", uid)
    assert len(rows) == 1 and rows[0]["user_id"] is None


def test_purge_skips_buckets_that_are_not_configured():
    media = _module("account_deletion.media", "E-8:no-media-module")
    s3 = FakeS3({"in-b": {"uploads/u/x"}})
    with patch.object(media, "_s3_client", return_value=s3):
        from config import settings

        with (
            patch.object(settings, "parser_inputs_bucket", ""),
            patch.object(settings, "parser_outputs_bucket", ""),
            patch.object(settings, "s3_imports_bucket", ""),
        ):
            assert media.purge_user_media("u", []) == []
    assert s3.deleted == []


# ---------------------------------------------------------------------------
# The real Auth0 Management client, against a mock transport (CAP-1)
# ---------------------------------------------------------------------------


def _mgmt_client(handler):
    mgmt = _module("account_deletion.auth0_management", "E-2:no-auth0-client")
    return mgmt, mgmt.Auth0ManagementClient(
        domain="tenant.example.auth0.com", client_id="cid", client_secret="s3cr3t",
        transport=httpx.MockTransport(handler),
    )


def test_client_gets_a_token_once_and_deletes_with_an_encoded_id():
    seen: list[tuple[str, str]] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append((request.method, request.url.raw_path.decode()))
        if request.url.path == "/oauth/token":
            sent = json.loads(request.content)
            assert sent["audience"] == "https://tenant.example.auth0.com/api/v2/"
            assert sent["grant_type"] == "client_credentials"
            return httpx.Response(200, json={"access_token": "tok", "expires_in": 86400})
        assert request.headers["authorization"] == "Bearer tok"
        return httpx.Response(204)

    _, client = _mgmt_client(handler)
    asyncio.run(client.delete_user("google-oauth2|123"))
    asyncio.run(client.delete_user("auth0|abc"))
    assert seen == [
        ("POST", "/oauth/token"),
        ("DELETE", "/api/v2/users/google-oauth2%7C123"),
        ("DELETE", "/api/v2/users/auth0%7Cabc"),
    ]


def test_client_treats_404_as_already_deleted():
    def handler(request):
        if request.url.path == "/oauth/token":
            return httpx.Response(200, json={"access_token": "t", "expires_in": 60})
        return httpx.Response(404, json={"message": "user not found"})

    _, client = _mgmt_client(handler)
    asyncio.run(client.delete_user("auth0|gone"))


@pytest.mark.parametrize("failure", ["token-401", "delete-500", "timeout"])
def test_client_raises_without_leaking_the_secret(failure):
    def handler(request):
        if failure == "timeout":
            raise httpx.ReadTimeout("slow", request=request)
        if request.url.path == "/oauth/token":
            if failure == "token-401":
                return httpx.Response(401, json={"error": "access_denied"})
            return httpx.Response(200, json={"access_token": "t", "expires_in": 60})
        return httpx.Response(500)

    mgmt, client = _mgmt_client(handler)
    with pytest.raises(mgmt.Auth0ManagementError) as exc_info:
        asyncio.run(client.delete_user("auth0|x"))
    assert "s3cr3t" not in str(exc_info.value)


def test_factory_needs_both_credentials_and_prefers_the_mgmt_domain():
    mgmt = _module("account_deletion.auth0_management", "E-2:no-auth0-client")
    from config import settings

    with (
        patch.object(settings, "auth0_mgmt_client_id", ""),
        patch.object(settings, "auth0_mgmt_client_secret", "x"),
    ):
        assert mgmt.get_auth0_management_client() is None
    with (
        patch.object(settings, "auth0_mgmt_client_id", "id"),
        patch.object(settings, "auth0_mgmt_client_secret", "x"),
        patch.object(settings, "auth0_mgmt_domain", ""),
        patch.object(settings, "auth0_domain", "login.example.com"),
    ):
        assert mgmt.get_auth0_management_client().domain == "login.example.com"
    with (
        patch.object(settings, "auth0_mgmt_client_id", "id"),
        patch.object(settings, "auth0_mgmt_client_secret", "x"),
        patch.object(settings, "auth0_mgmt_domain", "tenant.us.auth0.com"),
    ):
        assert mgmt.get_auth0_management_client().domain == "tenant.us.auth0.com"
