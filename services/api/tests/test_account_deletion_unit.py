"""Unit branches of the deletion endpoint, Auth0 client and media purge.

The behaviour is proven end to end on Postgres by E-2/E-3/E-8
(`test_account_deletion_endpoint.py`). This file was written when the api
coverage config had no `concurrency = greenlet`, so coverage lost the frame
after each await crossing SQLAlchemy's greenlet and the E-tests' lines did not
count. ugcrb1 (#154) fixed that config, so the E-tests now count too; these
stay as fast, DB-free checks of the same branches, including failure paths
(a commit-time Auth0 error, an erasure exception) that are awkward to force on
a real database. This file adds no claim the E-tests do not already make.
"""

import asyncio
import uuid
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

import httpx
import pytest
from account_deletion import auth0_management, erasure, media
from api.v1.user.delete_account import DeleteAccount


def _call(*, erase_result=None, erase_error=None, delete_error=None, background_tasks=None,
          is_admin=False):
    session = MagicMock()
    session.rollback = AsyncMock()
    session.commit = AsyncMock()
    database = SimpleNamespace(db=session)
    user = SimpleNamespace(id=uuid.uuid4(), is_admin=is_admin)
    client = MagicMock()
    client.delete_user = AsyncMock(side_effect=delete_error)
    audits = []

    async def write_audit(_session, error_type, payload):
        audits.append((error_type, payload))

    with (
        patch.object(auth0_management, "get_auth0_management_client", return_value=client),
        patch.object(erasure, "erase_user", AsyncMock(return_value=erase_result, side_effect=erase_error)),
        patch.object(erasure, "write_audit", write_audit),
        patch.object(DeleteAccount, "_log_error_to_db_async", AsyncMock()),
        patch.object(DeleteAccount, "_log_api_error_to_db_async", AsyncMock()),
    ):
        response = asyncio.run(DeleteAccount.call(
            DeleteAccount.Params(confirmation="DELETE"),
            user=user, database=database, background_tasks=background_tasks,
        ))
    return response, session, client, audits


def _result():
    return erasure.ErasureResult(
        user_id=uuid.uuid4(), auth0_id="auth0|x", deleted_recipe_ids=[uuid.uuid4()],
        spaces_deleted={"recipe_books": 1}, spaces_handed_over={"calendars": 1},
    )


def test_success_commits_then_schedules_the_purge():
    result = _result()
    tasks = MagicMock()
    response, session, client, audits = _call(erase_result=result, background_tasks=tasks)
    assert response.status_code == 200
    client.delete_user.assert_awaited_once_with("auth0|x")
    session.commit.assert_awaited_once()
    tasks.add_task.assert_called_once_with(
        media.purge_user_media, result.user_id, result.deleted_recipe_ids
    )
    assert audits == []


def test_success_without_background_tasks_still_commits():
    response, session, _, _ = _call(erase_result=_result(), background_tasks=None)
    assert response.status_code == 200
    session.commit.assert_awaited_once()


def test_lost_race_rolls_back_and_reports_already_deleted():
    response, session, client, _ = _call(erase_result=None)
    assert response.status_code == 200
    assert b'"already_deleted":true' in response.body
    client.delete_user.assert_not_awaited()
    session.rollback.assert_awaited_once()
    session.commit.assert_not_awaited()


def test_auth0_failure_rolls_back_and_records_the_stage():
    response, session, _, audits = _call(
        erase_result=_result(), delete_error=auth0_management.Auth0ManagementError("HTTP 500")
    )
    assert response.status_code == 503
    session.rollback.assert_awaited_once()
    assert [(t, p["stage"]) for t, p in audits] == [("AccountDeletionFailed", "auth0")]


def test_erasure_failure_rolls_back_records_and_surfaces_500():
    response, session, client, audits = _call(erase_error=RuntimeError("fk violation"))
    assert response.status_code == 500
    client.delete_user.assert_not_awaited()
    session.rollback.assert_awaited_once()
    assert audits[0][0] == "AccountDeletionFailed"
    assert audits[0][1]["stage"] == "erase"
    assert audits[0][1]["reason"] == "RuntimeError"


def test_purge_follows_continuation_tokens():
    pages = [
        {"Contents": [{"Key": "a"}], "IsTruncated": True, "NextContinuationToken": "t1"},
        {"Contents": [], "IsTruncated": False},
    ]
    s3 = MagicMock()
    s3.list_objects_v2.side_effect = pages
    media._delete_prefix(s3, "bucket", "uploads/u/")
    assert s3.list_objects_v2.call_args_list[1].kwargs["ContinuationToken"] == "t1"
    s3.delete_objects.assert_called_once()


def test_client_wraps_a_transport_error_on_delete():
    def handler(request):
        if request.url.path == "/oauth/token":
            return httpx.Response(200, json={"access_token": "t", "expires_in": 3600})
        raise httpx.ConnectError("down", request=request)

    client = auth0_management.Auth0ManagementClient(
        "tenant.example.auth0.com", "id", "s3cr3t", transport=httpx.MockTransport(handler)
    )
    with pytest.raises(auth0_management.Auth0ManagementError, match="ConnectError"):
        asyncio.run(client.delete_user("auth0|x"))


def test_factory_reuses_the_client_for_the_same_credentials():
    from config import settings

    with (
        patch.object(settings, "auth0_mgmt_client_id", "id-reuse"),
        patch.object(settings, "auth0_mgmt_client_secret", "x"),
        patch.object(settings, "auth0_mgmt_domain", "tenant.us.auth0.com"),
    ):
        first = auth0_management.get_auth0_management_client()
        assert auth0_management.get_auth0_management_client() is first
