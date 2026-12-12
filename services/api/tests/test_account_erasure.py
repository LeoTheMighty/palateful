"""E-4 / E-5 — what deleting an account removes, hands over and keeps.

Workstream account-deletion (plan 78df0d), phase 2. Runs
`account_deletion.erasure.erase_user` against a real Postgres schema built
from the models, because what is being tested is the schema's own `ON
DELETE` / RESTRICT / CHECK behaviour plus the statements that work around it.

The household (A deletes their account; B shares some spaces with A; C is a
bystander) is built so that every trap found in design research appears at
least once: a solo recipe book that would otherwise survive as an orphan, a
shared list and calendar that `ON DELETE CASCADE` on `owner_id` would destroy
for B, RESTRICT keys from B's meal and B's events, a cooking log in B's
pantry pointing at A's recipe (CHECK forbids nulling it), and a calendar
whose ownership was transferred away from its creator.
"""

# ruff: noqa: F811 — acct_db is a fixture imported from the harness by design

from __future__ import annotations

import importlib
import json
import uuid
from datetime import UTC, datetime, timedelta

import pytest
from account_deletion_harness import (  # noqa: F401 (acct_db is a fixture)
    Seed,
    acct_db,
    sub_digest,
)
from sqlalchemy import Column, ForeignKey, MetaData, Table
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.ext.asyncio import AsyncSession, create_async_engine
from sqlalchemy.pool import NullPool


def _erasure():
    try:
        return importlib.import_module("account_deletion.erasure")
    except ImportError as exc:
        pytest.fail(f"RED[E-4:no-erasure-module] account_deletion.erasure missing: {exc}")


async def _erase(acct_db, user_id, *, commit: bool = True):
    erasure = _erasure()
    engine = create_async_engine(acct_db.async_url, poolclass=NullPool)
    try:
        async with AsyncSession(engine, expire_on_commit=False) as session:
            result = await erasure.erase_user(session, user_id)
            if commit:
                await session.commit()
            else:
                await session.rollback()
            return result
    finally:
        await engine.dispose()


def _exists(acct_db, table: str, row_id) -> bool:
    return acct_db.count(table, "id = :i", i=row_id) == 1


def _role(acct_db, table: str, space_col: str, space_id, user) -> str | None:
    rows = acct_db.rows(
        f"SELECT role FROM {table} WHERE {space_col} = :s AND user_id = :u "  # noqa: S608
        "AND archived_at IS NULL",
        s=space_id, u=user["id"],
    )
    return rows[0]["role"] if rows else None


@pytest.fixture
def household(acct_db):
    s = Seed(acct_db)
    a = s.user(name="Alice A")
    b = s.user(name="Bob B")
    c = s.user(name="Cara C")
    h: dict = {"a": a, "b": b, "c": c}

    # A's solo spaces.
    h["solo_book"] = s.book(a, name="A solo")
    h["r1"] = s.recipe(h["solo_book"], "A recipe 1")
    h["r2"] = s.recipe(h["solo_book"], "A recipe 2")
    h["m1"] = s.meal(h["solo_book"], [h["r1"]])
    h["solo_pantry"] = s.pantry(a)
    h["log_solo_recipe"] = s.cooking_log(h["solo_pantry"], recipe_id=h["r1"])
    h["solo_list"] = s.shopping_list(a)
    h["solo_cal"] = s.calendar(a)
    h["solo_event"] = s.event(h["solo_cal"], a, recipe_id=h["r1"])
    h["solo_rule"] = s.rule(h["solo_cal"], a)
    h["default_event"] = s.event(a["calendar_id"], a)
    # A book whose only other member left (archived) counts as solo.
    h["left_book"] = s.book(a, members=((c, "editor", True),), name="A, C left")
    h["left_recipe"] = s.recipe(h["left_book"])

    # Spaces A owns and shares with B.
    h["shared_book"] = s.book(a, members=((b, "editor"),), name="Household")
    h["shared_recipe"] = s.recipe(h["shared_book"], "Household recipe")
    h["shared_pantry"] = s.pantry(a, members=((b, "editor"),))
    h["shared_list"] = s.shopping_list(a, members=((b, "editor"),))
    h["shared_cal"] = s.calendar(a, members=((b, "editor"),))
    h["a_event_shared"] = s.event(h["shared_cal"], a, recipe_id=h["shared_recipe"])
    h["b_event_shared"] = s.event(h["shared_cal"], b)
    h["a_rule_shared"] = s.rule(h["shared_cal"], a)

    # A calendar A created, then handed to B with the existing role-only
    # transfer (calendars.owner_id stays A). CASCADE on owner_id would
    # delete B's calendar.
    h["transferred_cal"] = s.calendar(a, members=((b, "editor"),))
    acct_db.execute(
        "UPDATE calendar_users SET role = 'editor' WHERE calendar_id = :c AND user_id = :a",
        c=h["transferred_cal"], a=a["id"],
    )
    acct_db.execute(
        "UPDATE calendar_users SET role = 'owner' WHERE calendar_id = :c AND user_id = :b",
        c=h["transferred_cal"], b=b["id"],
    )
    h["b_event_transferred"] = s.event(h["transferred_cal"], b)

    # B's own spaces that reference A's solo recipe and meal.
    h["b_book"] = s.book(b, name="B own")
    h["b_recipe"] = s.recipe(h["b_book"], "B recipe")
    h["b_meal"] = s.meal(h["b_book"], [h["r1"], h["b_recipe"]])
    h["b_pantry"] = s.pantry(b)
    h["b_log_on_a_recipe"] = s.cooking_log(h["b_pantry"], recipe_id=h["r1"])
    h["b_log_on_a_meal"] = s.cooking_log(h["b_pantry"], meal_id=h["m1"])
    h["b_log_own"] = s.cooking_log(h["b_pantry"], recipe_id=h["b_recipe"])

    # A's personal rows.
    h["thread"] = s.chat(a)
    s.telemetry(a)
    s.telemetry(b)
    h["ingredient"] = s.ingredient(a)
    return h


def _b_fingerprint(acct_db, b) -> dict:
    """B's own rows that must survive A's deletion untouched."""
    return {
        "user": acct_db.count("users", "id = :u", u=b["id"]),
        "b_default_cal": acct_db.count("calendars", "id = :c", c=b["calendar_id"]),
        "b_trying_out": acct_db.count("recipe_books", "id = :c", c=b["trying_out_id"]),
        "b_error_logs": acct_db.count("error_logs", "user_id = :u", u=b["id"]),
        "b_latencies": acct_db.count("client_latencies", "user_id = :u", u=b["id"]),
    }


# ---------------------------------------------------------------------------
# E-4
# ---------------------------------------------------------------------------


async def test_erasure_deletes_solo_spaces_and_hands_shared_ones_over(acct_db, household):
    h = household
    a, b = h["a"], h["b"]
    b_before = _b_fingerprint(acct_db, b)
    c_user_before = acct_db.count("users", "id = :u", u=h["c"]["id"])

    result = await _erase(acct_db, a["id"])

    # The account.
    assert acct_db.count("users", "id = :u", u=a["id"]) == 0, "RED[E-4:user-kept]"
    assert acct_db.count("threads", "id = :t", t=h["thread"]) == 0

    # Solo spaces and everything in them.
    for table, key in (
        ("recipe_books", "solo_book"), ("recipe_books", "left_book"),
        ("recipes", "r1"), ("recipes", "r2"), ("recipes", "left_recipe"),
        ("meals", "m1"), ("pantries", "solo_pantry"), ("cooking_logs", "log_solo_recipe"),
        ("shopping_lists", "solo_list"), ("calendars", "solo_cal"),
        ("meal_events", "solo_event"), ("meal_recurrence_rules", "solo_rule"),
        ("meal_events", "default_event"),
    ):
        assert not _exists(acct_db, table, h[key]), f"RED[E-4:solo-kept] {table} {key}"
    assert not _exists(acct_db, "calendars", a["calendar_id"]), "RED[E-4:solo-kept] default cal"
    assert not _exists(acct_db, "recipe_books", a["trying_out_id"]), "RED[E-4:solo-kept] trying out"

    # Shared spaces survive with B as owner.
    assert _exists(acct_db, "recipe_books", h["shared_book"]), "RED[E-4:shared-deleted] book"
    assert _exists(acct_db, "recipes", h["shared_recipe"])
    assert _role(acct_db, "recipe_book_users", "recipe_book_id", h["shared_book"], b) == "owner"
    assert _exists(acct_db, "pantries", h["shared_pantry"]), "RED[E-4:shared-deleted] pantry"
    assert _role(acct_db, "pantry_users", "pantry_id", h["shared_pantry"], b) == "owner"
    assert _exists(acct_db, "shopping_lists", h["shared_list"]), "RED[E-4:shared-deleted] list"
    assert acct_db.scalar(
        "SELECT owner_id FROM shopping_lists WHERE id = :i", i=h["shared_list"]
    ) == b["id"]
    assert _role(acct_db, "shopping_list_users", "shopping_list_id", h["shared_list"], b) == "owner"
    assert acct_db.count("shopping_list_items", "shopping_list_id = :i", i=h["shared_list"]) == 1

    for cal in ("shared_cal", "transferred_cal"):
        assert _exists(acct_db, "calendars", h[cal]), f"RED[E-4:shared-deleted] {cal}"
        row = acct_db.rows("SELECT owner_id, is_default FROM calendars WHERE id = :i", i=h[cal])[0]
        assert row["owner_id"] == b["id"], f"RED[E-4:owner-not-handed] {cal}"
        assert row["is_default"] is False
        assert _role(acct_db, "calendar_users", "calendar_id", h[cal], b) == "owner"

    # A's plans on the shared calendar stay, now B's; B's own plans untouched.
    for key in ("a_event_shared", "b_event_shared", "b_event_transferred"):
        assert acct_db.scalar("SELECT owner_id FROM meal_events WHERE id = :i", i=h[key]) == b["id"], key
    assert acct_db.scalar(
        "SELECT owner_id FROM meal_recurrence_rules WHERE id = :i", i=h["a_rule_shared"]
    ) == b["id"]

    # B's own spaces: the link to A's deleted recipe is gone, B's content stays.
    assert _exists(acct_db, "meals", h["b_meal"])
    assert [r["recipe_id"] for r in acct_db.rows(
        "SELECT recipe_id FROM meal_recipes WHERE meal_id = :m", m=h["b_meal"]
    )] == [h["b_recipe"]]
    assert not _exists(acct_db, "cooking_logs", h["b_log_on_a_recipe"])
    assert not _exists(acct_db, "cooking_logs", h["b_log_on_a_meal"])
    assert _exists(acct_db, "cooking_logs", h["b_log_own"])
    assert _b_fingerprint(acct_db, b) == b_before, "RED[E-4:bystander-rows-changed]"
    assert acct_db.count("users", "id = :u", u=h["c"]["id"]) == c_user_before

    # Unlinked, not deleted: telemetry, error history, catalogue rows.
    assert acct_db.count("client_latencies", "user_id = :u", u=a["id"]) == 0
    assert acct_db.count("error_logs", "user_id = :u", u=a["id"]) == 0
    assert acct_db.count("client_latencies", "user_id IS NULL") >= 1
    assert acct_db.scalar(
        "SELECT submitted_by_id FROM ingredients WHERE id = :i", i=h["ingredient"]
    ) is None

    # Tombstone + audit row.
    tomb = acct_db.rows(
        "SELECT refuse_tokens_issued_before AS cutoff FROM deleted_identities "
        "WHERE auth0_sub_sha256 = :h", h=sub_digest(a["auth0_id"]),
    )
    assert len(tomb) == 1, "RED[E-4:no-tombstone]"
    now = datetime.now(UTC)
    assert now + timedelta(minutes=55) < tomb[0]["cutoff"] < now + timedelta(minutes=65)
    audit = acct_db.rows(
        "SELECT user_id, error_message FROM error_logs WHERE service = 'audit' "
        "AND error_type = 'AccountDeletionAudit' AND error_message LIKE :p",
        p=f"%{a['id']}%",
    )
    assert len(audit) == 1, "RED[E-4:no-audit-row]"
    assert audit[0]["user_id"] is None
    assert a["email"] not in audit[0]["error_message"]
    assert a["name"] not in audit[0]["error_message"]
    json.loads(audit[0]["error_message"])

    # What the caller needs next.
    assert result.auth0_id == a["auth0_id"]
    assert set(result.deleted_recipe_ids) == {h["r1"], h["r2"], h["left_recipe"]}
    assert result.spaces_deleted["recipe_books"] == 3  # solo, left, Trying Out
    assert result.spaces_handed_over["calendars"] == 2


async def test_erasure_commits_nothing_itself(acct_db):
    s = Seed(acct_db)
    a = s.user()
    await _erase(acct_db, a["id"], commit=False)
    assert acct_db.count("users", "id = :u", u=a["id"]) == 1, "RED[E-4:erase-committed]"
    assert acct_db.count("calendars", "id = :c", c=a["calendar_id"]) == 1


async def test_erasure_of_a_missing_user_returns_none(acct_db):
    assert await _erase(acct_db, uuid.uuid4()) is None


async def test_second_deletion_of_a_resigned_up_identity_refreshes_the_tombstone(acct_db):
    s = Seed(acct_db)
    sub = f"auth0|{uuid.uuid4().hex}"
    first = s.user(sub=sub)
    await _erase(acct_db, first["id"])
    acct_db.execute(
        "UPDATE deleted_identities SET refuse_tokens_issued_before = now() - interval '2 hours' "
        "WHERE auth0_sub_sha256 = :h", h=sub_digest(sub),
    )
    second = s.user(sub=sub)
    await _erase(acct_db, second["id"])
    rows = acct_db.rows(
        "SELECT refuse_tokens_issued_before AS cutoff FROM deleted_identities "
        "WHERE auth0_sub_sha256 = :h", h=sub_digest(sub),
    )
    assert len(rows) == 1
    assert rows[0]["cutoff"] > datetime.now(UTC) + timedelta(minutes=55)


# ---------------------------------------------------------------------------
# E-5
# ---------------------------------------------------------------------------


def test_schema_has_no_unhandled_blocking_foreign_key():
    erasure = _erasure()
    from account_deletion_harness import _import_all_models

    _import_all_models()
    from utils.models.base import Base

    assert erasure.unhandled_blocking_fks(Base.metadata) == []


def test_schema_guard_names_an_injected_blocking_key():
    """Negative control: the guard must see a key it does not handle."""
    erasure = _erasure()
    from account_deletion_harness import _import_all_models

    _import_all_models()
    from utils.models.base import Base

    md = MetaData()
    for table in Base.metadata.tables.values():
        table.to_metadata(md)
    Table(
        "zz_injected", md,
        Column("id", UUID, primary_key=True),
        Column("recipe_id", UUID, ForeignKey("recipes.id", ondelete="RESTRICT")),
    )
    assert erasure.unhandled_blocking_fks(md) == [("zz_injected", "recipe_id", "RESTRICT")]
