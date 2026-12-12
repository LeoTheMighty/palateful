"""ugcrb1 — block and report, against a real Postgres.

Mock-database tests cannot prove a block blocks: they script `db.execute`
positionally, so the block lookup has to be stubbed there (see the
`mock_async_db` fixture). This module runs the API against a throwaway
database built from the models, so the guard's query, the search filters
(ORM and raw SQL) and the block's side effects all execute for real.

Every send path is tested the same way: the blocked pair is refused with
403 `USER_BLOCKED` in both directions, nothing outbound fires (no push, no
row), and a control — a third, unblocked user through the same path —
succeeds, so the refusal is the block's and not some other failure.

Needs Postgres at UGCRB1_TEST_ADMIN_URL (default: the CI service and the
local docker-compose db, postgres:postgres@localhost:5432).
"""

from __future__ import annotations

import importlib
import io
import json
import os
import pathlib
import pkgutil
import uuid
from collections.abc import Iterator
from contextlib import contextmanager, redirect_stdout
from datetime import UTC, datetime, timedelta
from unittest.mock import AsyncMock, patch

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import Session

ADMIN_URL = os.environ.get(
    "UGCRB1_TEST_ADMIN_URL", "postgresql://postgres:postgres@localhost:5432/postgres"
)
USER_BLOCKED = 230
CANNOT_BLOCK_SELF = 231
CANNOT_REPORT_SELF = 232
BLOCK_NOT_FOUND = 233
RATE_LIMITED = 203

_FETCH_FEEDBACK = pathlib.Path(__file__).parent.parent / "scripts" / "fetch_feedback.py"


# ---------------------------------------------------------------------------
# Throwaway database + API bound to it
# ---------------------------------------------------------------------------


def _import_all_models() -> None:
    import utils.models as pkg

    for mod in pkgutil.walk_packages(pkg.__path__, pkg.__name__ + "."):
        importlib.import_module(mod.name)


@pytest.fixture(scope="module")
def blocks_db() -> Iterator[str]:
    name = f"ugcrb1_{uuid.uuid4().hex[:10]}"
    admin = create_engine(ADMIN_URL, isolation_level="AUTOCOMMIT")
    with admin.connect() as conn:
        conn.execute(text(f'CREATE DATABASE "{name}"'))
    url = ADMIN_URL.rsplit("/", 1)[0] + "/" + name
    engine = create_engine(url)
    try:
        with engine.begin() as conn:
            conn.execute(text("CREATE EXTENSION IF NOT EXISTS vector"))
            conn.execute(text("CREATE EXTENSION IF NOT EXISTS pg_trgm"))
        _import_all_models()
        from utils.models.base import Base

        Base.metadata.create_all(engine)
        yield url
    finally:
        engine.dispose()
        with admin.connect() as conn:
            conn.execute(text(f'DROP DATABASE IF EXISTS "{name}" WITH (FORCE)'))
        admin.dispose()


@pytest.fixture(scope="module")
def engine(blocks_db) -> Iterator[Engine]:
    eng = create_engine(blocks_db)
    yield eng
    eng.dispose()


@pytest.fixture
def outbound():
    """Every outbound side channel a send path or report has, as one mock.

    A refused send must leave it untouched; a control send must hit it.
    """
    sink = AsyncMock()
    targets = [
        "api.v1.friends.send_request.notify_via_threadpool",
        "api.v1.friends.accept_request.notify_via_threadpool",
        "api.v1.invitations.send_invitation.run_in_threadpool",
        "api.v1.invitations.accept_invitation.run_in_threadpool",
        "api.v1.invite_links.join_via_link.run_in_threadpool",
        "routers.v1.recipe_book_router.notify_via_threadpool",
        "api.v1.shopping_list.invite_member.notify_via_threadpool",
        "api.v1.shopping_list.join_shopping_list.notify_via_threadpool",
        "api.v1.meal_event.invite_participant.run_in_threadpool",
    ]
    patches = [patch(t, sink) for t in targets]
    send_task = patch("api.v1.user.create_user_feedback.celery_app.send_task")
    for p in patches:
        p.start()
    sink.send_task = send_task.start()
    try:
        yield sink
    finally:
        send_task.stop()
        for p in patches:
            p.stop()


@contextmanager
def api_as(url: str, user_id: uuid.UUID):
    from dependencies import get_async_database, get_current_user_async
    from fastapi.testclient import TestClient
    from main import app
    from sqlalchemy.ext.asyncio import AsyncSession, create_async_engine
    from sqlalchemy.pool import NullPool
    from utils.models.user import User
    from utils.services.async_database import AsyncDatabase

    async_url = url.replace("postgresql://", "postgresql+asyncpg://", 1)

    async def _database():
        eng = create_async_engine(async_url, poolclass=NullPool)
        database = AsyncDatabase(engine=eng)
        try:
            yield database
        finally:
            await database.close()
            await eng.dispose()

    async def _user():
        eng = create_async_engine(async_url, poolclass=NullPool)
        try:
            async with AsyncSession(eng, expire_on_commit=False) as session:
                return await session.get(User, user_id)
        finally:
            await eng.dispose()

    saved = dict(app.dependency_overrides)
    app.dependency_overrides[get_async_database] = _database
    app.dependency_overrides[get_current_user_async] = _user
    try:
        with TestClient(app) as client:
            yield client
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(saved)


# ---------------------------------------------------------------------------
# Seeding
# ---------------------------------------------------------------------------


def _add(engine: Engine, *rows):
    with Session(engine, expire_on_commit=False) as session:
        session.add_all(rows)
        session.commit()
    return rows[0] if len(rows) == 1 else rows


def make_user(engine: Engine, label: str, **kw):
    from utils.models.user import User

    tag = uuid.uuid4().hex[:8]
    return _add(
        engine,
        User(
            auth0_id=f"auth0|ugcrb1-{tag}",
            email=kw.pop("email", f"{label}-{tag}@example.test"),
            name=kw.pop("name", f"{label.title()} {tag}"),
            username=kw.pop("username", f"{label}{tag}"),
            **kw,
        ),
    )


def make_book(engine: Engine, owner, *, public: bool = False, name: str = "Book"):
    from utils.models.recipe_book import RecipeBook
    from utils.models.recipe_book_user import RecipeBookUser

    book = _add(engine, RecipeBook(name=name, is_public=public))
    _add(engine, RecipeBookUser(user_id=owner.id, recipe_book_id=book.id, role="owner"))
    return book


def make_calendar(engine: Engine, owner):
    from utils.models.calendar import Calendar
    from utils.models.calendar_user import CalendarUser

    cal = _add(engine, Calendar(name="Dinners", owner_id=owner.id))
    _add(engine, CalendarUser(user_id=owner.id, calendar_id=cal.id, role="owner"))
    return cal


def make_list(engine: Engine, owner, share_code: str | None = None):
    from utils.models.shopping_list import ShoppingList
    from utils.models.shopping_list_user import ShoppingListUser

    sl = _add(engine, ShoppingList(name="Groceries", owner_id=owner.id, share_code=share_code))
    _add(engine, ShoppingListUser(user_id=owner.id, shopping_list_id=sl.id, role="owner"))
    return sl


def make_meal_event(engine: Engine, owner):
    from utils.models.meal_event import MealEvent

    cal = make_calendar(engine, owner)
    return _add(
        engine,
        MealEvent(
            title="Supper",
            scheduled_at=datetime.now(UTC) + timedelta(days=2),
            meal_type="dinner",
            owner_id=owner.id,
            calendar_id=cal.id,
        ),
    )


def make_link(engine: Engine, creator, book):
    from utils.models.invite_link import InviteLink

    return _add(
        engine,
        InviteLink(
            token=uuid.uuid4().hex[:16],
            created_by_id=creator.id,
            resource_type="recipe_book",
            resource_id=book.id,
            role_offered="viewer",
        ),
    )


def befriend(engine: Engine, a, b):
    from utils.models.friendship import Friendship

    _add(engine, Friendship(user_id=a.id, friend_id=b.id), Friendship(user_id=b.id, friend_id=a.id))


def scalar(engine: Engine, sql: str, **params):
    with engine.connect() as conn:
        return conn.execute(text(sql), params).scalar()


def block(url: str, blocker, blocked) -> None:
    with api_as(url, blocker.id) as client:
        response = client.post(f"/v1/users/{blocked.id}/block")
    assert response.status_code == 201, response.text


def assert_refused(response, *, by_blocker: bool) -> None:
    from api.v1.user_blocks.guard import BLOCKED_DETAIL, BLOCKER_DETAIL

    assert response.status_code == 403, response.text
    body = response.json()
    assert body["error_code"] == USER_BLOCKED
    assert body["error_message"] == (BLOCKER_DETAIL if by_blocker else BLOCKED_DETAIL)


@pytest.fixture
def trio(engine, blocks_db):
    """`a` has blocked `b`; `c` is unrelated to both (the control)."""
    a, b, c = (make_user(engine, n) for n in ("alice", "bob", "carol"))
    block(blocks_db, a, b)
    return a, b, c


# ---------------------------------------------------------------------------
# Block / unblock / list
# ---------------------------------------------------------------------------


class TestBlockEndpoint:
    def test_block_then_block_again_is_idempotent(self, engine, blocks_db):
        a, b = make_user(engine, "a"), make_user(engine, "b")
        with api_as(blocks_db, a.id) as client:
            first = client.post(f"/v1/users/{b.id}/block")
            second = client.post(f"/v1/users/{b.id}/block")
        assert first.status_code == 201
        assert first.json() == {
            "blocked_user": {
                "id": str(b.id), "username": b.username, "name": b.name, "picture": None,
            },
            "already_blocked": False,
        }
        assert second.status_code == 200
        assert second.json()["already_blocked"] is True
        assert scalar(engine, "SELECT count(*) FROM user_blocks WHERE blocker_id = :a", a=a.id) == 1

    def test_cannot_block_yourself(self, engine, blocks_db):
        a = make_user(engine, "a")
        with api_as(blocks_db, a.id) as client:
            response = client.post(f"/v1/users/{a.id}/block")
        assert response.status_code == 400
        assert response.json()["error_code"] == CANNOT_BLOCK_SELF

    def test_unknown_user_is_404(self, engine, blocks_db):
        a = make_user(engine, "a")
        with api_as(blocks_db, a.id) as client:
            response = client.post(f"/v1/users/{uuid.uuid4()}/block")
        assert response.status_code == 404
        assert response.json()["error_code"] == 42  # USER_NOT_FOUND

    def test_non_uuid_id_is_422(self, engine, blocks_db):
        a = make_user(engine, "a")
        with api_as(blocks_db, a.id) as client:
            response = client.post("/v1/users/me/block")
        assert response.status_code == 422

    def test_rate_limit_matches_friend_requests(self, engine, blocks_db):
        from api.v1.friends.send_request import MAX_REQUESTS_PER_DAY
        from utils.models.user_block import UserBlock

        a = make_user(engine, "a")
        others = [make_user(engine, f"o{i}") for i in range(MAX_REQUESTS_PER_DAY)]
        # Unblocked rows still count: block/unblock cycles cannot evade it.
        _add(engine, *[
            UserBlock(blocker_id=a.id, blocked_id=o.id, archived_at=datetime.now(UTC))
            for o in others
        ])
        target = make_user(engine, "t")
        with api_as(blocks_db, a.id) as client:
            response = client.post(f"/v1/users/{target.id}/block")
        assert response.status_code == 429
        assert response.json()["error_code"] == RATE_LIMITED

    def test_losing_a_race_reports_already_blocked(self, engine, blocks_db, monkeypatch):
        """Two concurrent blocks: the partial unique index lets one insert,
        the other's ON CONFLICT DO NOTHING returns no row."""
        from api.v1.user_blocks import guard

        a, b = make_user(engine, "a"), make_user(engine, "b")
        block(blocks_db, a, b)
        monkeypatch.setattr(guard, "find_own_block", AsyncMock(return_value=None))
        with api_as(blocks_db, a.id) as client:
            response = client.post(f"/v1/users/{b.id}/block")
        assert response.status_code == 200
        assert response.json()["already_blocked"] is True
        assert scalar(
            engine,
            "SELECT count(*) FROM user_blocks WHERE blocker_id = :a AND archived_at IS NULL",
            a=a.id,
        ) == 1

    def test_block_is_not_announced_to_the_blocked_user(self, engine, blocks_db, outbound):
        a, b = make_user(engine, "a"), make_user(engine, "b")
        block(blocks_db, a, b)
        outbound.assert_not_awaited()
        assert scalar(engine, "SELECT count(*) FROM notifications WHERE user_id = :b", b=b.id) == 0
        with api_as(blocks_db, b.id) as client:
            assert client.get("/v1/users/me/blocks").json() == {"blocks": [], "count": 0}


class TestWhatABlockSevers:
    def test_friendship_requests_and_invitations_both_directions(self, engine, blocks_db):
        from utils.models.friend_request import FriendRequest
        from utils.models.invitation import Invitation

        a, b, c = (make_user(engine, n) for n in ("a", "b", "c"))
        befriend(engine, a, b)
        befriend(engine, a, c)
        book_a, book_b = make_book(engine, a), make_book(engine, b)
        req_ab = _add(engine, FriendRequest(from_user_id=a.id, to_user_id=b.id, status="pending"))
        req_ba = _add(engine, FriendRequest(from_user_id=b.id, to_user_id=a.id, status="pending"))
        req_ac = _add(engine, FriendRequest(from_user_id=a.id, to_user_id=c.id, status="pending"))

        def invite(frm, book, **to):
            return _add(engine, Invitation(
                from_user_id=frm.id, resource_type="recipe_book", resource_id=book.id,
                role_offered="viewer", status="pending", **to,
            ))

        inv_ab = invite(a, book_a, to_user_id=b.id)
        inv_ba = invite(b, book_b, to_user_id=a.id)
        # An email invitation to b's address, not yet claimed (to_user_id NULL).
        inv_ab_email = invite(a, book_a, to_email=b.email.upper())
        inv_ac = invite(a, book_a, to_user_id=c.id)

        block(blocks_db, a, b)

        friends = lambda x, y: scalar(  # noqa: E731
            engine,
            "SELECT count(*) FROM friendships WHERE user_id = :x AND friend_id = :y",
            x=x.id, y=y.id,
        )
        assert (friends(a, b), friends(b, a)) == (0, 0)
        assert (friends(a, c), friends(c, a)) == (1, 1), "only the blocked pair is severed"

        status = lambda table, row: scalar(  # noqa: E731
            engine, f"SELECT status FROM {table} WHERE id = :id", id=row.id
        )
        assert status("friend_requests", req_ab) == "declined"
        assert status("friend_requests", req_ba) == "declined"
        assert status("friend_requests", req_ac) == "pending"
        assert status("invitations", inv_ab) == "revoked"
        assert status("invitations", inv_ba) == "revoked"
        assert status("invitations", inv_ab_email) == "revoked"
        assert status("invitations", inv_ac) == "pending"

    def test_a_user_with_no_email_is_still_severed(self, engine, blocks_db):
        """NULL email must neither match every email invitation nor break."""
        from utils.models.invitation import Invitation

        a, b, c = make_user(engine, "a"), make_user(engine, "b", email=None), make_user(engine, "c")
        book_a = make_book(engine, a)
        other = _add(engine, Invitation(
            from_user_id=a.id, resource_type="recipe_book", resource_id=book_a.id,
            role_offered="viewer", status="pending", to_email=c.email,
        ))
        block(blocks_db, a, b)
        assert scalar(engine, "SELECT status FROM invitations WHERE id = :id", id=other.id) == "pending"

    def test_shared_spaces_are_not_changed(self, engine, blocks_db):
        """Decision (spec + PR): a book both belong to stays as it was."""
        from utils.models.recipe_book_user import RecipeBookUser

        a, b = make_user(engine, "a"), make_user(engine, "b")
        book = make_book(engine, b)  # b owns it; a is an editor
        _add(engine, RecipeBookUser(user_id=a.id, recipe_book_id=book.id, role="editor"))
        block(blocks_db, a, b)
        members = scalar(
            engine,
            "SELECT count(*) FROM recipe_book_users WHERE recipe_book_id = :b AND archived_at IS NULL",
            b=book.id,
        )
        assert members == 2
        with api_as(blocks_db, a.id) as client:
            assert client.get(f"/v1/recipe-books/{book.id}").status_code == 200

    def test_deleting_either_account_removes_the_block(self, engine, blocks_db):
        a, b = make_user(engine, "a"), make_user(engine, "b")
        block(blocks_db, a, b)
        with engine.begin() as conn:
            conn.execute(text("DELETE FROM users WHERE id = :b"), {"b": b.id})
        assert scalar(engine, "SELECT count(*) FROM user_blocks WHERE blocker_id = :a", a=a.id) == 0


class TestUnblockAndList:
    def test_unblock_restores_reachability_but_not_the_friendship(
        self, engine, blocks_db, outbound
    ):
        a, b = make_user(engine, "a"), make_user(engine, "b")
        befriend(engine, a, b)
        block(blocks_db, a, b)
        with api_as(blocks_db, a.id) as client:
            assert client.delete(f"/v1/users/{b.id}/block").json() == {"unblocked": True}
            again = client.delete(f"/v1/users/{b.id}/block")
            assert client.get("/v1/friends").json()["count"] == 0
            request = client.post("/v1/friends/requests", json={"user_id": str(b.id)})
        assert again.status_code == 404
        assert again.json()["error_code"] == BLOCK_NOT_FOUND
        assert request.status_code == 200, request.text

    def test_list_shows_only_my_blocks_newest_first(self, engine, blocks_db):
        a, b, c, d = (make_user(engine, n) for n in ("a", "b", "c", "d"))
        block(blocks_db, a, b)
        block(blocks_db, a, c)
        block(blocks_db, d, a)  # someone blocking a is not a's to see
        with api_as(blocks_db, a.id) as client:
            body = client.get("/v1/users/me/blocks").json()
        assert body["count"] == 2
        assert [e["user"]["id"] for e in body["blocks"]] == [str(c.id), str(b.id)]
        assert all(e["blocked_at"] for e in body["blocks"])

    def test_mutual_blocks_each_need_lifting(self, engine, blocks_db):
        """Each side is told about its *own* block. Asked from both sides,
        so an unordered lookup (which returns the same physical row to
        both) is wrong for one of them whichever row comes first."""
        a, b = make_user(engine, "a"), make_user(engine, "b")
        block(blocks_db, a, b)
        block(blocks_db, b, a)
        with api_as(blocks_db, b.id) as client:
            b_sees = client.post("/v1/friends/requests", json={"user_id": str(a.id)})
        with api_as(blocks_db, a.id) as client:
            a_sees = client.post("/v1/friends/requests", json={"user_id": str(b.id)})
            client.delete(f"/v1/users/{b.id}/block")
            after_unblock = client.post("/v1/friends/requests", json={"user_id": str(b.id)})
        assert_refused(a_sees, by_blocker=True)
        assert_refused(b_sees, by_blocker=True)
        assert_refused(after_unblock, by_blocker=False)


# ---------------------------------------------------------------------------
# Every send path refuses a blocked pair, both directions
# ---------------------------------------------------------------------------


class TestFriendRequests:
    def test_send_refused_both_directions(self, engine, blocks_db, trio, outbound):
        a, b, c = trio
        with api_as(blocks_db, a.id) as client:
            assert_refused(
                client.post("/v1/friends/requests", json={"user_id": str(b.id)}),
                by_blocker=True,
            )
        with api_as(blocks_db, b.id) as client:
            assert_refused(
                client.post("/v1/friends/requests", json={"username": a.username}),
                by_blocker=False,
            )
        outbound.assert_not_awaited()
        with api_as(blocks_db, c.id) as client:
            control = client.post("/v1/friends/requests", json={"user_id": str(a.id)})
        assert control.status_code == 200, control.text
        outbound.assert_awaited()

    def test_accept_refused_for_a_request_that_raced_the_block(
        self, engine, blocks_db, trio, outbound
    ):
        from utils.models.friend_request import FriendRequest

        a, b, c = trio
        raced = _add(engine, FriendRequest(from_user_id=b.id, to_user_id=a.id, status="pending"))
        control = _add(engine, FriendRequest(from_user_id=c.id, to_user_id=a.id, status="pending"))
        with api_as(blocks_db, a.id) as client:
            assert_refused(client.post(f"/v1/friends/requests/{raced.id}/accept"), by_blocker=True)
            outbound.assert_not_awaited()
            assert client.post(f"/v1/friends/requests/{control.id}/accept").status_code == 200
        assert scalar(engine, "SELECT count(*) FROM friendships WHERE user_id = :a AND friend_id = :b",
                      a=a.id, b=b.id) == 0


class TestInvitations:
    @pytest.mark.parametrize("resource", ["recipe_book", "calendar"])
    def test_send_refused_both_directions(self, engine, blocks_db, trio, outbound, resource):
        a, b, c = trio
        make = make_book if resource == "recipe_book" else make_calendar
        role = "viewer" if resource == "recipe_book" else "editor"
        space_a, space_b = make(engine, a), make(engine, b)

        def invite(client, space, **to):
            return client.post("/v1/invitations", json={
                "resource_type": resource, "resource_id": str(space.id),
                "role_offered": role, **to,
            })

        with api_as(blocks_db, a.id) as client:
            assert_refused(invite(client, space_a, to_user_id=str(b.id)), by_blocker=True)
            assert_refused(invite(client, space_a, to_username=b.username), by_blocker=True)
            # By email: the address resolves to b's account, so it is refused too.
            assert_refused(invite(client, space_a, to_email=b.email), by_blocker=True)
        with api_as(blocks_db, b.id) as client:
            assert_refused(invite(client, space_b, to_user_id=str(a.id)), by_blocker=False)
        outbound.assert_not_awaited()
        with api_as(blocks_db, a.id) as client:
            control = invite(client, space_a, to_user_id=str(c.id))
        assert control.status_code == 201, control.text

    def test_email_invite_to_an_address_with_no_account_is_unaffected(
        self, engine, blocks_db, trio
    ):
        a, _b, _c = trio
        book = make_book(engine, a)
        with api_as(blocks_db, a.id) as client:
            response = client.post("/v1/invitations", json={
                "resource_type": "recipe_book", "resource_id": str(book.id),
                "role_offered": "viewer", "to_email": f"nobody-{uuid.uuid4().hex[:6]}@example.test",
            })
        assert response.status_code == 201, response.text

    def test_accept_refused_for_an_email_invite_claimed_after_the_block(
        self, engine, blocks_db, trio, outbound
    ):
        """b invited an address before it was a's; a blocked b; a claims it."""
        from utils.models.invitation import Invitation

        a, b, c = trio
        book_b, book_c = make_book(engine, b), make_book(engine, c)
        raced = _add(engine, Invitation(
            from_user_id=b.id, to_user_id=a.id, resource_type="recipe_book",
            resource_id=book_b.id, role_offered="viewer", status="pending",
        ))
        control = _add(engine, Invitation(
            from_user_id=c.id, to_user_id=a.id, resource_type="recipe_book",
            resource_id=book_c.id, role_offered="viewer", status="pending",
        ))
        with api_as(blocks_db, a.id) as client:
            assert_refused(client.post(f"/v1/invitations/{raced.id}/accept"), by_blocker=True)
            outbound.assert_not_awaited()
            assert client.post(f"/v1/invitations/{control.id}/accept").status_code == 200
        assert scalar(
            engine,
            "SELECT count(*) FROM recipe_book_users WHERE recipe_book_id = :bk AND user_id = :a",
            bk=book_b.id, a=a.id,
        ) == 0


class TestInviteLinks:
    def test_join_and_preview_refused_both_directions(self, engine, blocks_db, trio, outbound):
        a, b, c = trio
        link_a = make_link(engine, a, make_book(engine, a))
        link_b = make_link(engine, b, make_book(engine, b))
        with api_as(blocks_db, b.id) as client:
            assert_refused(client.get(f"/v1/invite-links/{link_a.token}"), by_blocker=False)
            assert_refused(client.post(f"/v1/invite-links/{link_a.token}/join"), by_blocker=False)
        with api_as(blocks_db, a.id) as client:
            assert_refused(client.post(f"/v1/invite-links/{link_b.token}/join"), by_blocker=True)
        outbound.assert_not_awaited()
        assert scalar(engine, "SELECT use_count FROM invite_links WHERE id = :id", id=link_a.id) == 0
        with api_as(blocks_db, c.id) as client:
            assert client.get(f"/v1/invite-links/{link_a.token}").json()["state"] == "active"
            control = client.post(f"/v1/invite-links/{link_a.token}/join")
        assert control.status_code == 200, control.text
        assert control.json()["already_member"] is False


class TestDirectMembershipAdds:
    def test_recipe_book_add_member_refused_and_nothing_pushed(
        self, engine, blocks_db, trio, outbound
    ):
        """Before ugcrb1 the router pushed "book shared" even when the add
        failed, so a refused add would still have reached the blocker."""
        a, b, c = trio
        book_a, book_b = make_book(engine, a), make_book(engine, b)
        with api_as(blocks_db, a.id) as client:
            assert_refused(client.post(
                f"/v1/recipe-books/{book_a.id}/members",
                json={"user_id": str(b.id), "role": "viewer"},
            ), by_blocker=True)
        with api_as(blocks_db, b.id) as client:
            assert_refused(client.post(
                f"/v1/recipe-books/{book_b.id}/members",
                json={"user_id": str(a.id), "role": "viewer"},
            ), by_blocker=False)
        outbound.assert_not_awaited()
        with api_as(blocks_db, a.id) as client:
            control = client.post(
                f"/v1/recipe-books/{book_a.id}/members",
                json={"user_id": str(c.id), "role": "viewer"},
            )
        assert control.status_code == 200, control.text
        outbound.assert_awaited_once()

    def test_shopping_list_invite_and_share_code_refused(self, engine, blocks_db, trio, outbound):
        a, b, c = trio
        code = uuid.uuid4().hex[:8].upper()
        list_a = make_list(engine, a, share_code=code)
        list_b = make_list(engine, b)
        with api_as(blocks_db, a.id) as client:
            assert_refused(client.post(
                f"/v1/shopping-lists/{list_a.id}/members", json={"user_id": str(b.id)},
            ), by_blocker=True)
        with api_as(blocks_db, b.id) as client:
            assert_refused(client.post(
                f"/v1/shopping-lists/{list_b.id}/members", json={"user_id": str(a.id)},
            ), by_blocker=False)
            assert_refused(client.post(f"/v1/shopping-lists/join/{code}"), by_blocker=False)
        outbound.assert_not_awaited()
        with api_as(blocks_db, c.id) as client:
            control = client.post(f"/v1/shopping-lists/join/{code}")
        assert control.status_code == 201, control.text

    def test_meal_event_invite_refused(self, engine, blocks_db, trio, outbound):
        a, b, c = trio
        event_a, event_b = make_meal_event(engine, a), make_meal_event(engine, b)
        with api_as(blocks_db, a.id) as client:
            assert_refused(client.post(
                f"/v1/meal-events/{event_a.id}/invite", json={"user_id": str(b.id)},
            ), by_blocker=True)
        with api_as(blocks_db, b.id) as client:
            assert_refused(client.post(
                f"/v1/meal-events/{event_b.id}/invite", json={"email": a.email},
            ), by_blocker=False)
        outbound.assert_not_awaited()
        with api_as(blocks_db, a.id) as client:
            control = client.post(f"/v1/meal-events/{event_a.id}/invite", json={"user_id": str(c.id)})
        assert control.status_code == 201, control.text


# ---------------------------------------------------------------------------
# Search hides each side of a block from the other
# ---------------------------------------------------------------------------


class TestSearch:
    @pytest.fixture
    def tagged(self, engine, blocks_db):
        tag = f"zq{uuid.uuid4().hex[:6]}"
        a = make_user(engine, "a", username=f"{tag}a", name=f"Ann {tag}")
        b = make_user(engine, "b", username=f"{tag}b", name=f"Ben {tag}")
        c = make_user(engine, "c", username=f"{tag}c", name=f"Cat {tag}")
        block(blocks_db, a, b)
        return tag, a, b, c

    @staticmethod
    def _ids(results):
        return {r["id"] for r in results}

    def test_user_search_hides_both_sides(self, blocks_db, tagged):
        tag, a, b, c = tagged
        with api_as(blocks_db, a.id) as client:
            seen_by_a = self._ids(client.get("/v1/users/search", params={"q": tag}).json()["results"])
        with api_as(blocks_db, b.id) as client:
            seen_by_b = self._ids(client.get("/v1/users/search", params={"q": tag}).json()["results"])
        assert seen_by_a == {str(c.id)}
        assert seen_by_b == {str(c.id)}

    def test_unified_search_users_hides_both_sides(self, blocks_db, tagged):
        tag, a, b, c = tagged
        with api_as(blocks_db, a.id) as client:
            seen_by_a = self._ids(client.get("/v1/search", params={"q": tag}).json()["users"])
        with api_as(blocks_db, c.id) as client:
            seen_by_c = self._ids(client.get("/v1/search", params={"q": tag}).json()["users"])
        assert seen_by_a == {str(c.id)}
        assert seen_by_c == {str(a.id), str(b.id)}, "control: unrelated users see both"

    def test_unblock_brings_them_back(self, blocks_db, tagged):
        tag, a, b, c = tagged
        with api_as(blocks_db, a.id) as client:
            client.delete(f"/v1/users/{b.id}/block")
            seen = self._ids(client.get("/v1/users/search", params={"q": tag}).json()["results"])
        assert seen == {str(b.id), str(c.id)}

    @pytest.fixture
    def public_recipe(self, engine, tagged):
        """b owns a public book with one recipe named after the tag."""
        from utils.models.recipe import Recipe
        from utils.models.recipe_book import RecipeBook

        tag, a, b, c = tagged
        book = make_book(engine, b, public=True, name=f"{tag} book")
        ownerless = _add(engine, RecipeBook(name=f"{tag} orphan", is_public=True))
        vector = [0.0] * 384
        vector[0] = 1.0
        recipe = _add(engine, Recipe(
            name=f"Stew {tag}", recipe_book_id=book.id, embedding=vector,
        ))
        orphan = _add(engine, Recipe(
            name=f"Soup {tag}", recipe_book_id=ownerless.id, embedding=vector,
        ))
        return tag, a, b, c, recipe, orphan, vector

    def _public(self, blocks_db, viewer, q, vector=None):
        from api.v1.search.unified_search import UnifiedSearch

        embed = AsyncMock(return_value=vector)
        with patch.object(UnifiedSearch, "_generate_query_embedding", embed), \
                api_as(blocks_db, viewer.id) as client:
            body = client.get("/v1/search", params={"q": q, "scope": "recipes"}).json()
        return self._ids(body["public_recipes"])

    def test_public_recipes_exact_tier(self, blocks_db, public_recipe):
        tag, a, b, c, recipe, orphan, _ = public_recipe
        assert self._public(blocks_db, a, tag) == {str(orphan.id)}
        assert self._public(blocks_db, c, tag) == {str(recipe.id), str(orphan.id)}

    def test_public_recipes_fuzzy_tier(self, blocks_db, public_recipe):
        """Raw-SQL tier: a near-miss query reaches it only via pg_trgm."""
        tag, a, b, c, recipe, orphan, _ = public_recipe
        near_miss = f"Stew {tag[:-1]}x"
        assert self._public(blocks_db, c, near_miss) >= {str(recipe.id)}, "control"
        assert str(recipe.id) not in self._public(blocks_db, a, near_miss)

    def test_public_recipes_semantic_tier(self, engine, blocks_db, public_recipe):
        from utils.models.user import AI_CONSENT_VERSION

        tag, a, b, c, recipe, orphan, vector = public_recipe
        # aicns1: tier 3 runs only for a viewer who granted AI consent for
        # the current disclosure; without it the control below fails.
        with engine.begin() as conn:
            conn.execute(
                text(
                    "UPDATE users SET ai_consent_status = 'granted', "
                    "ai_consent_version = :version, ai_consent_decided_at = now() "
                    "WHERE id IN (:a, :c)"
                ),
                {"version": AI_CONSENT_VERSION, "a": a.id, "c": c.id},
            )
        unrelated = "qqqqqqqq"  # matches nothing exactly or by trigram
        assert self._public(blocks_db, c, unrelated, vector) >= {str(recipe.id)}, "control"
        assert str(recipe.id) not in self._public(blocks_db, a, unrelated, vector)


# ---------------------------------------------------------------------------
# Reports
# ---------------------------------------------------------------------------


class TestReports:
    def _feedback(self, engine, feedback_id):
        with engine.connect() as conn:
            return conn.execute(
                text("SELECT user_id, body, category, status, context FROM user_feedbacks WHERE id = :id"),
                {"id": feedback_id},
            ).mappings().one()

    def test_report_a_user_lands_in_the_feedback_inbox(self, engine, blocks_db, outbound):
        a, b = make_user(engine, "a"), make_user(engine, "b")
        with api_as(blocks_db, a.id) as client:
            response = client.post("/v1/reports", json={
                "target_type": "user", "target_id": str(b.id),
                "reason": "harassment", "details": "  keeps sending invites  ",
            })
        assert response.status_code == 201, response.text
        row = self._feedback(engine, response.json()["id"])
        assert row["user_id"] == a.id
        assert row["category"] == "report"
        assert row["status"] == "unread"
        assert row["body"] == f'Report (harassment) — user "@{b.username}": keeps sending invites'
        assert row["context"] == {
            "target_type": "user", "target_id": str(b.id), "reason": "harassment",
            "target_label": f"@{b.username}", "reported_user_id": str(b.id),
        }
        # Same admin push fan-out as feedback.
        outbound.send_task.assert_called_once_with(
            "notify_admins_new_feedback", args=[response.json()["id"]]
        )

    def test_report_content_names_the_owner(self, engine, blocks_db, outbound):
        from utils.models.recipe import Recipe
        from utils.models.recipe_book import RecipeBook

        a, b = make_user(engine, "a"), make_user(engine, "b")
        book = make_book(engine, b, name="B's book")
        recipe = _add(engine, Recipe(name="Bad Pie", recipe_book_id=book.id))
        ownerless = _add(engine, RecipeBook(name="Nobody's"))
        with api_as(blocks_db, a.id) as client:
            r1 = client.post("/v1/reports", json={
                "target_type": "recipe", "target_id": str(recipe.id), "reason": "spam",
            })
            r2 = client.post("/v1/reports", json={
                "target_type": "recipe_book", "target_id": str(book.id), "reason": "other",
                "details": "   ",
            })
            r3 = client.post("/v1/reports", json={
                "target_type": "recipe_book", "target_id": str(ownerless.id), "reason": "other",
                "details": None,
            })
        assert {r1.status_code, r2.status_code, r3.status_code} == {201}
        ctx1 = self._feedback(engine, r1.json()["id"])["context"]
        assert ctx1["reported_user_id"] == str(b.id)
        assert ctx1["recipe_book_id"] == str(book.id)
        assert ctx1["target_label"] == "Bad Pie"
        row2 = self._feedback(engine, r2.json()["id"])
        assert row2["body"] == "Report (other) — recipe_book \"B's book\"", "blank details dropped"
        assert row2["context"]["reported_user_id"] == str(b.id)
        assert self._feedback(engine, r3.json()["id"])["context"]["reported_user_id"] is None

    def test_user_without_username_is_labelled_by_name(self, engine, blocks_db, outbound):
        a = make_user(engine, "a")
        b = make_user(engine, "b", username=None)
        nameless = make_user(engine, "n", username=None, name=None)
        with api_as(blocks_db, a.id) as client:
            r1 = client.post("/v1/reports", json={
                "target_type": "user", "target_id": str(b.id), "reason": "spam"})
            r2 = client.post("/v1/reports", json={
                "target_type": "user", "target_id": str(nameless.id), "reason": "spam"})
        assert self._feedback(engine, r1.json()["id"])["context"]["target_label"] == b.name
        assert self._feedback(engine, r2.json()["id"])["context"]["target_label"] == str(nameless.id)

    def test_cannot_report_yourself(self, engine, blocks_db, outbound):
        a = make_user(engine, "a")
        with api_as(blocks_db, a.id) as client:
            response = client.post("/v1/reports", json={
                "target_type": "user", "target_id": str(a.id), "reason": "spam"})
        assert response.status_code == 400
        assert response.json()["error_code"] == CANNOT_REPORT_SELF
        outbound.send_task.assert_not_called()

    @pytest.mark.parametrize(
        ("target_type", "code"),
        [("user", 42), ("recipe", 110), ("recipe_book", 100)],
    )
    def test_unknown_target_is_404(self, engine, blocks_db, outbound, target_type, code):
        a = make_user(engine, "a")
        with api_as(blocks_db, a.id) as client:
            response = client.post("/v1/reports", json={
                "target_type": target_type, "target_id": str(uuid.uuid4()), "reason": "spam"})
        assert response.status_code == 404
        assert response.json()["error_code"] == code

    @pytest.mark.parametrize(
        "payload",
        [
            {"target_type": "comment", "reason": "spam"},
            {"target_type": "user", "reason": "rude"},
            {"target_type": "user", "reason": "spam", "extra": 1},
            {"target_type": "user", "reason": "spam", "details": "x" * 1001},
        ],
    )
    def test_malformed_report_is_422(self, engine, blocks_db, outbound, payload):
        a, b = make_user(engine, "a"), make_user(engine, "b")
        with api_as(blocks_db, a.id) as client:
            response = client.post("/v1/reports", json={"target_id": str(b.id), **payload})
        assert response.status_code == 422

    def test_rate_limit_matches_friend_requests(self, engine, blocks_db, outbound):
        from api.v1.friends.send_request import MAX_REQUESTS_PER_DAY
        from utils.models.user_feedback import UserFeedback

        a, b = make_user(engine, "a"), make_user(engine, "b")
        _add(engine, *[
            UserFeedback(user_id=a.id, body="r", category="report", status="unread")
            for _ in range(MAX_REQUESTS_PER_DAY)
        ])
        # Ordinary feedback does not count toward the report limit.
        _add(engine, UserFeedback(user_id=b.id, body="f", category="bug", status="unread"))
        with api_as(blocks_db, a.id) as client:
            response = client.post("/v1/reports", json={
                "target_type": "user", "target_id": str(b.id), "reason": "spam"})
        assert response.status_code == 429
        assert response.json()["error_code"] == RATE_LIMITED

    def test_feedback_endpoint_cannot_file_a_report(self, engine, blocks_db, outbound):
        """`category: report` stays the reports endpoint's: a report needs a target."""
        a = make_user(engine, "a")
        with api_as(blocks_db, a.id) as client:
            response = client.post("/v1/users/me/feedback", json={"body": "x", "category": "report"})
        assert response.status_code == 422

    def test_fetch_feedback_lists_reports(self, engine, blocks_db, outbound, monkeypatch):
        """The channel Leo reads: `fetch_feedback.py --category report`."""
        import importlib.util

        a, b = make_user(engine, "a"), make_user(engine, "b")
        with api_as(blocks_db, a.id) as client:
            report = client.post("/v1/reports", json={
                "target_type": "user", "target_id": str(b.id), "reason": "impersonation"})
            client.post("/v1/users/me/feedback", json={"body": "love it", "category": "praise"})
        assert report.status_code == 201

        spec = importlib.util.spec_from_file_location("fetch_feedback_ugcrb1", _FETCH_FEEDBACK)
        script = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(script)
        monkeypatch.setenv("DATABASE_URL", blocks_db)
        out = io.StringIO()
        with redirect_stdout(out):
            rc = script.main(["--since", "all", "--status", "all", "--format", "json",
                              "--category", "report"])
        assert rc == 0
        rows = [json.loads(line) for line in out.getvalue().splitlines()]
        assert {r["category"] for r in rows} == {"report"}
        mine = [r for r in rows if r["id"] == report.json()["id"]]
        assert len(mine) == 1
        assert mine[0]["user_email"] == a.email
        assert mine[0]["context"]["reason"] == "impersonation"
        assert mine[0]["context"]["reported_user_id"] == str(b.id)
        assert scalar(
            engine,
            "SELECT count(*) FROM error_logs WHERE error_type = 'FeedbackExport' "
            "AND error_message LIKE '%category=report%'",
        ) == 1
