"""`find_or_create_by(..., before_create=)` — the hook account deletion uses.

Workstream account-deletion (plan 78df0d). The guard that stops a deleted
user being re-provisioned is passed as `before_create`; its correctness
depends on three properties of the hook, pinned here for both wrappers:
it runs only when the lookup missed, it runs before the insert, and raising
from it means nothing is inserted.
"""

from contextlib import contextmanager
from unittest.mock import MagicMock, patch

import pytest
from utils.services.async_database import AsyncDatabase
from utils.services.database import Database


class _Refused(Exception):
    pass


@contextmanager
def _noop_lock(*_args, **_kwargs):
    yield True


class _AsyncNoopLock:
    async def __aenter__(self):
        return True

    async def __aexit__(self, *exc):
        return None


def _sync_db(found):
    database = Database(db=MagicMock(), engine=MagicMock())
    query = MagicMock()
    query.first.return_value = found
    return database, query


def test_sync_hook_not_called_when_the_row_exists():
    existing = object()
    database, query = _sync_db(existing)
    hook = MagicMock()
    with patch.object(database, "lock", _noop_lock), patch.object(database, "where", return_value=query):
        assert database.find_or_create_by(MagicMock, before_create=hook, key="v") is existing
    hook.assert_not_called()


def test_sync_hook_runs_after_the_miss_and_before_the_insert():
    database, query = _sync_db(None)
    order = []
    with (
        patch.object(database, "lock", _noop_lock),
        patch.object(database, "where", side_effect=lambda **kw: order.append("lookup") or query),
        patch.object(database, "create", side_effect=lambda m: order.append("insert") or m),
    ):
        database.find_or_create_by(MagicMock, before_create=lambda: order.append("hook"), key="v")
    assert order == ["lookup", "hook", "insert"]


def test_sync_hook_raising_inserts_nothing():
    database, query = _sync_db(None)
    create = MagicMock()

    def refuse():
        raise _Refused

    with (
        patch.object(database, "lock", _noop_lock),
        patch.object(database, "where", return_value=query),
        patch.object(database, "create", create),
        pytest.raises(_Refused),
    ):
        database.find_or_create_by(MagicMock, before_create=refuse, key="v")
    create.assert_not_called()


def _async_db(found):
    database = AsyncDatabase(db=MagicMock(), engine=MagicMock())
    query = MagicMock()

    async def first():
        return found

    query.first = first
    return database, query


async def test_async_hook_not_called_when_the_row_exists():
    existing = object()
    database, query = _async_db(existing)
    calls = []

    async def hook():
        calls.append("hook")

    with patch.object(database, "lock", return_value=_AsyncNoopLock()), patch.object(database, "where", return_value=query):
        assert await database.find_or_create_by(MagicMock, before_create=hook, key="v") is existing
    assert calls == []


async def test_async_hook_runs_after_the_miss_and_before_the_insert():
    database, query = _async_db(None)
    order = []

    async def hook():
        order.append("hook")

    async def create(model):
        order.append("insert")
        return model

    with (
        patch.object(database, "lock", return_value=_AsyncNoopLock()),
        patch.object(database, "where", side_effect=lambda **kw: order.append("lookup") or query),
        patch.object(database, "create", side_effect=create),
    ):
        await database.find_or_create_by(MagicMock, before_create=hook, key="v")
    assert order == ["lookup", "hook", "insert"]


async def test_async_hook_raising_inserts_nothing():
    database, query = _async_db(None)
    created = []

    async def refuse():
        raise _Refused

    async def create(model):
        created.append(model)
        return model

    with (
        patch.object(database, "lock", return_value=_AsyncNoopLock()),
        patch.object(database, "where", return_value=query),
        patch.object(database, "create", side_effect=create),
        pytest.raises(_Refused),
    ):
        await database.find_or_create_by(MagicMock, before_create=refuse, key="v")
    assert created == []
