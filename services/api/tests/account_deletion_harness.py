"""Real-Postgres harness for the account-deletion workstream (plan 78df0d).

Not a test module (no ``test_`` prefix). The E-1/E-9, E-2/E-3/E-8 and
E-4/E-5 test files import it.

Why a real database and not the suite's MagicMock sessions: the properties
these tests pin are properties of Postgres — `ON DELETE` rules, RESTRICT
keys, READ COMMITTED visibility between two connections, and a commit that
lands between two statements of another session. A mock cannot be wrong in
any of those ways, so a test against one cannot fail on them.

* ``acct_db`` — a throwaway database built from every model's table, dropped
  at session end. CI's ``test`` job has Postgres at localhost:5432 (the same
  server ``devreq_harness`` uses); locally, the compose ``db`` service.
* ``Seed`` — small helpers that insert rows with raw SQL, so a test states
  exactly which rows exist without going through code under test.
"""

from __future__ import annotations

import hashlib
import importlib
import os
import pkgutil
import time
import uuid
from collections.abc import Iterator
from dataclasses import dataclass
from typing import Any

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.engine import Engine

ADMIN_URL = os.environ.get(
    "ACCOUNT_DELETION_EVAL_ADMIN_URL",
    "postgresql://postgres:postgres@localhost:5432/postgres",
)

ACCOUNT_DELETED = 45  # ErrorCode contract (design § Interfaces)


def _import_all_models() -> None:
    import utils.models as pkg

    for mod in pkgutil.walk_packages(pkg.__path__, pkg.__name__ + "."):
        importlib.import_module(mod.name)


@dataclass
class AcctDb:
    url: str
    engine: Engine

    @property
    def async_url(self) -> str:
        return self.url.replace("postgresql://", "postgresql+asyncpg://", 1)

    def scalar(self, sql: str, **params: Any) -> Any:
        with self.engine.connect() as conn:
            return conn.execute(text(sql), params).scalar()

    def rows(self, sql: str, **params: Any) -> list[dict[str, Any]]:
        with self.engine.connect() as conn:
            return [dict(r._mapping) for r in conn.execute(text(sql), params)]

    def execute(self, sql: str, **params: Any) -> None:
        with self.engine.begin() as conn:
            conn.execute(text(sql), params)

    def table_exists(self, table: str) -> bool:
        return self.scalar("SELECT to_regclass(:t) IS NOT NULL", t=f"public.{table}")

    def count(self, table: str, where: str = "TRUE", **params: Any) -> int:
        return self.scalar(f'SELECT count(*) FROM "{table}" WHERE {where}', **params)  # noqa: S608

    def table_counts(self) -> dict[str, int]:
        """Row count of every table — the 'nothing changed' fingerprint."""
        names = [
            r["tablename"]
            for r in self.rows(
                "SELECT tablename FROM pg_tables WHERE schemaname = 'public' "
                "ORDER BY tablename"
            )
        ]
        return {n: self.count(n) for n in names}


@pytest.fixture(scope="session")
def acct_db() -> Iterator[AcctDb]:
    name = f"acctdel_eval_{uuid.uuid4().hex[:10]}"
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
        yield AcctDb(url=url, engine=engine)
    finally:
        engine.dispose()
        with admin.connect() as conn:
            conn.execute(text(f'DROP DATABASE IF EXISTS "{name}" WITH (FORCE)'))
        admin.dispose()


def sub_digest(sub: str) -> str:
    return hashlib.sha256(sub.encode("utf-8")).hexdigest()


def claims_for(sub: str, *, iat: int | None, email: str | None = None) -> dict:
    claims: dict[str, Any] = {
        "sub": sub,
        "email": email or f"{uuid.uuid4().hex[:8]}@example.test",
        "name": "Deleted Person",
        "email_verified": True,
    }
    if iat is not None:
        claims["iat"] = iat
    return claims


def now_epoch() -> int:
    return int(time.time())


class StubVerifier:
    """Stands in for `utils.services.auth0.Auth0Verifier` — returns fixed
    claims. Signature verification is not what these tests are about; what
    happens after a token verifies is."""

    def __init__(self, claims: dict):
        self.claims = claims

    async def verify_token(self, token: str) -> dict:
        return dict(self.claims)


class Seed:
    """ORM inserts so each test states which rows exist without going
    through the code under test. Users get what provisioning gives a real
    user (a default calendar + owner membership, a system Trying Out book +
    owner membership), because every user who has signed in once has them."""

    def __init__(self, db: AcctDb):
        self.db = db

    def _add(self, *objs: Any) -> None:
        from sqlalchemy.orm import Session

        with Session(self.db.engine, expire_on_commit=False) as session:
            session.add_all(objs)
            session.commit()

    def user(self, *, is_admin: bool = False, sub: str | None = None,
             email: str | None = None, name: str = "Person",
             with_defaults: bool = True) -> dict[str, Any]:
        from utils.models.user import User

        u = User(
            id=uuid.uuid4(),
            auth0_id=sub or f"auth0|{uuid.uuid4().hex}",
            email=email or f"{uuid.uuid4().hex[:10]}@example.test",
            name=name,
            email_verified=True,
            has_completed_onboarding=True,
            is_admin=is_admin,
        )
        self._add(u)
        info = {"id": u.id, "auth0_id": u.auth0_id, "email": u.email, "name": name}
        if with_defaults:
            info["calendar_id"] = self.calendar(info, default=True)
            info["trying_out_id"] = self.book(info, name="Trying Out", system=True)
            self.db.execute(
                "UPDATE users SET default_recipe_book_id = :b WHERE id = :u",
                b=info["trying_out_id"], u=u.id,
            )
        return info

    def book(self, owner: dict, *, members: tuple = (), name: str = "Book",
             system: bool = False) -> uuid.UUID:
        """members: (user, role) or (user, role, archived: bool)."""
        from utils.models.recipe_book import RecipeBook
        from utils.models.recipe_book_user import RecipeBookUser

        book = RecipeBook(id=uuid.uuid4(), name=name, is_system=system,
                          is_shared=bool(members))
        rows = [RecipeBookUser(user_id=owner["id"], recipe_book_id=book.id, role="owner")]
        for m in members:
            rows.append(RecipeBookUser(
                user_id=m[0]["id"], recipe_book_id=book.id, role=m[1],
                archived_at=_now() if len(m) > 2 and m[2] else None,
            ))
        self._add(book)
        self._ordered(rows)
        return book.id

    def recipe(self, book_id: uuid.UUID, name: str = "Recipe") -> uuid.UUID:
        from utils.models.recipe import Recipe

        r = Recipe(id=uuid.uuid4(), name=name, recipe_book_id=book_id)
        self._add(r)
        return r.id

    def meal(self, book_id: uuid.UUID, recipe_ids: list) -> uuid.UUID:
        from utils.models.meal import Meal
        from utils.models.meal_recipe import MealRecipe

        m = Meal(id=uuid.uuid4(), name="Meal", recipe_book_id=book_id)
        self._add(m)
        self._add(*[MealRecipe(meal_id=m.id, recipe_id=r) for r in recipe_ids])
        return m.id

    def pantry(self, owner: dict, *, members: tuple = ()) -> uuid.UUID:
        from utils.models.pantry import Pantry
        from utils.models.pantry_user import PantryUser

        p = Pantry(id=uuid.uuid4(), name="Pantry")
        rows = [PantryUser(user_id=owner["id"], pantry_id=p.id, role="owner")]
        rows += [PantryUser(user_id=m[0]["id"], pantry_id=p.id, role=m[1]) for m in members]
        self._add(p)
        self._ordered(rows)
        return p.id

    def shopping_list(self, owner: dict, *, members: tuple = ()) -> uuid.UUID:
        from utils.models.shopping_list import ShoppingList, ShoppingListItem
        from utils.models.shopping_list_user import ShoppingListUser

        sl = ShoppingList(id=uuid.uuid4(), name="List", owner_id=owner["id"],
                          is_shared=bool(members))
        self._add(sl)
        self._add(ShoppingListItem(id=uuid.uuid4(), name="Eggs", shopping_list_id=sl.id))
        if members:
            rows = [ShoppingListUser(shopping_list_id=sl.id, user_id=owner["id"], role="owner")]
            rows += [ShoppingListUser(shopping_list_id=sl.id, user_id=m[0]["id"], role=m[1])
                     for m in members]
            self._ordered(rows)
        return sl.id

    def calendar(self, owner: dict, *, members: tuple = (), default: bool = False) -> uuid.UUID:
        from utils.models.calendar import Calendar
        from utils.models.calendar_user import CalendarUser

        c = Calendar(id=uuid.uuid4(), name="Calendar", owner_id=owner["id"],
                     is_default=default, is_shared=bool(members))
        rows = [CalendarUser(calendar_id=c.id, user_id=owner["id"], role="owner")]
        rows += [CalendarUser(calendar_id=c.id, user_id=m[0]["id"], role=m[1]) for m in members]
        self._add(c)
        self._ordered(rows)
        return c.id

    def event(self, calendar_id: uuid.UUID, owner: dict, *,
              recipe_id: uuid.UUID | None = None) -> uuid.UUID:
        from utils.models.meal_event import MealEvent

        e = MealEvent(id=uuid.uuid4(), title="Dinner", scheduled_at=_now(),
                      meal_type="dinner", owner_id=owner["id"],
                      calendar_id=calendar_id, recipe_id=recipe_id)
        self._add(e)
        return e.id

    def rule(self, calendar_id: uuid.UUID, owner: dict) -> uuid.UUID:
        from datetime import date

        from utils.models.meal_recurrence_rule import MealRecurrenceRule

        r = MealRecurrenceRule(id=uuid.uuid4(), owner_id=owner["id"], meal_type="dinner",
                               weekdays=["mon"], interval="weekly",
                               start_date=date.today(), tz_name="UTC",
                               calendar_id=calendar_id, title="Taco night")
        self._add(r)
        return r.id

    def cooking_log(self, pantry_id: uuid.UUID, *, recipe_id=None, meal_id=None) -> uuid.UUID:
        from utils.models.cooking_log import CookingLog

        log = CookingLog(id=uuid.uuid4(), pantry_id=pantry_id, recipe_id=recipe_id,
                         meal_id=meal_id)
        self._add(log)
        return log.id

    def chat(self, user: dict) -> uuid.UUID:
        from utils.models.chat import Chat
        from utils.models.thread import Thread

        t = Thread(id=uuid.uuid4(), user_id=user["id"])
        self._add(t)
        self._add(Chat(id=uuid.uuid4(), thread_id=t.id, role="user", content="hi"))
        return t.id

    def ingredient(self, submitted_by: dict | None) -> uuid.UUID:
        from utils.models.ingredient import Ingredient

        i = Ingredient(id=uuid.uuid4(), canonical_name=f"ing-{uuid.uuid4().hex[:8]}",
                       submitted_by_id=submitted_by["id"] if submitted_by else None)
        self._add(i)
        return i.id

    def telemetry(self, user: dict) -> None:
        from utils.models.client_latency import (
            CLIENT_LATENCY_PLATFORMS,
            CLIENT_LATENCY_TYPES,
            ClientLatency,
        )
        from utils.models.error_log import ErrorLog

        self._add(
            ClientLatency(id=uuid.uuid4(), type=sorted(CLIENT_LATENCY_TYPES)[0],
                          platform=sorted(CLIENT_LATENCY_PLATFORMS)[0],
                          app_version="1.0.0", duration_ms=5, user_id=user["id"]),
            ErrorLog(id=uuid.uuid4(), error_type="ValueError", error_message="boom",
                     service="api", user_id=user["id"]),
        )

    def tombstone(self, sub: str, *, cutoff_offset_s: int = 3600) -> None:
        self.db.execute(
            "INSERT INTO deleted_identities (id, auth0_sub_sha256, "
            "refuse_tokens_issued_before, created_at, updated_at) VALUES "
            "(:id, :h, now() + make_interval(secs => :off), now(), now())",
            id=uuid.uuid4(), h=sub_digest(sub), off=cutoff_offset_s,
        )

    def _ordered(self, rows: list) -> None:
        """Insert membership rows one per commit so `created_at` orders them
        (the handover picks the earliest-joined member)."""
        for row in rows:
            self._add(row)
            time.sleep(0.002)


def _now():
    from datetime import UTC, datetime

    return datetime.now(UTC)
