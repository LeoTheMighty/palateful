"""Erase one user's data inside the caller's transaction (FR-4, FR-5, FR-8).

`erase_user(session, user_id)` runs every statement of a self-service account
deletion except the commit. The caller deletes the Auth0 identity and commits
only if that succeeded, so nothing here is visible to any other request until
the identity is gone too (FR-2).

What it does, in order (design § Erasure):

1. Lock the user row (`FOR UPDATE`); a second concurrent deletion waits here
   and then finds nothing (returns `None`).
2. Plan each space the user is in — recipe books and pantries by active
   membership, shopping lists and calendars by membership or `owner_id`.
   A space with no other active participant is deleted. Any other space is
   kept and, if the user owned it, handed to another member: the existing
   other active owner, else the earliest-joined other active member.
3. Clear what would block deleting the solo spaces — the six blocking keys
   named in `HANDLED_BLOCKING_FKS`, plus cooking logs whose meal would be
   nulled (the `ck_cooking_logs_target` CHECK makes that `SET NULL` a block).
4. Delete the solo spaces; their contents go by `ON DELETE CASCADE`.
5. Reassign the user's meal plans in surviving calendars to their owner.
6. Unlink `error_logs` (no FK), clear self-references, delete the user row —
   everything else they own goes by `CASCADE`, latency rows by `SET NULL`.
7. Upsert the tombstone; write the audit row (no email, no name).

Raw SQL rather than ORM cascades for the reason `delete_user.py` gives: the
database's `ON DELETE` rules are the source of truth, and the ORM relationship
cascades on `User` cover only some tables and would load every row.
"""

from __future__ import annotations

import json
import uuid
from dataclasses import dataclass, field
from typing import Any

from account_deletion.guard import GUARD_WINDOW, sub_digest
from sqlalchemy import MetaData, text
from sqlalchemy.ext.asyncio import AsyncSession

#: Blocking (`NO ACTION`/`RESTRICT`) keys into tables the erasure deletes
#: from, and what `erase_user` does about each. Measured from `Base.metadata`
#: 2026-12-11: exactly these six. `unhandled_blocking_fks` fails the schema
#: guard (E-5) when a new one appears.
HANDLED_BLOCKING_FKS: dict[tuple[str, str], str] = {
    ("ingredients", "submitted_by_id"): "nulled (ingredients are not owned)",
    ("cooking_logs", "recipe_id"): "logs on a deleted recipe are deleted",
    ("cooking_logs", "pantry_id"): "logs in a deleted pantry are deleted",
    ("meal_recipes", "recipe_id"): "components naming a deleted recipe are deleted",
    ("meal_events", "calendar_id"): "events in a deleted calendar are deleted",
    ("meal_recurrence_rules", "calendar_id"): "rules in a deleted calendar are deleted",
}

#: Tables whose rows `erase_user` deletes directly. Everything reachable from
#: these by `ON DELETE CASCADE` is deleted too; `unhandled_blocking_fks`
#: computes that closure rather than trusting a hand-kept list.
_DELETE_ROOTS = frozenset({
    "users", "recipe_books", "pantries", "shopping_lists", "calendars",
    "meal_events", "meal_recurrence_rules", "cooking_logs", "meal_recipes",
})

_SPACE_KINDS = ("recipe_books", "pantries", "shopping_lists", "calendars")


@dataclass
class ErasureResult:
    user_id: uuid.UUID
    auth0_id: str
    deleted_recipe_ids: list[uuid.UUID] = field(default_factory=list)
    spaces_deleted: dict[str, int] = field(default_factory=dict)
    spaces_handed_over: dict[str, int] = field(default_factory=dict)


def unhandled_blocking_fks(metadata: MetaData) -> list[tuple[str, str, str]]:
    """Blocking foreign keys into anything `erase_user` can delete that it
    does not handle by name — as `(table, column, rule)`. Empty is the only
    safe answer: a new one would make every deletion of an affected user
    fail (atomically, but every time)."""
    reachable = set(_DELETE_ROOTS)
    grew = True
    while grew:
        grew = False
        for table in metadata.tables.values():
            if table.name in reachable:
                continue
            for fk in table.foreign_keys:
                if fk.column.table.name in reachable and (fk.ondelete or "").upper() == "CASCADE":
                    reachable.add(table.name)
                    grew = True
                    break
    found = []
    for table in sorted(metadata.tables.values(), key=lambda t: t.name):
        for fk in sorted(table.foreign_keys, key=lambda f: f.parent.name):
            rule = (fk.ondelete or "NO ACTION").upper()
            if (
                fk.column.table.name in reachable
                and rule not in ("CASCADE", "SET NULL")
                and (table.name, fk.parent.name) not in HANDLED_BLOCKING_FKS
            ):
                found.append((table.name, fk.parent.name, rule))
    return found


class _Sql:
    """Thin helper: every statement goes through one place."""

    def __init__(self, session: AsyncSession):
        self.session = session

    async def rows(self, sql: str, **params: Any) -> list[dict[str, Any]]:
        result = await self.session.execute(text(sql), params)
        return [dict(r._mapping) for r in result]

    async def ids(self, sql: str, **params: Any) -> list[uuid.UUID]:
        return [r["id"] for r in await self.rows(sql, **params)]

    async def run(self, sql: str, **params: Any) -> None:
        await self.session.execute(text(sql), params)


async def _plan_membership_spaces(sql: _Sql, members: str, key: str, u):
    """Books / pantries: spaces = active memberships. Returns
    (to_delete, handed_over_count) and promotes owners for kept ones."""
    spaces = await sql.rows(
        f"""
        SELECT m.{key} AS id, m.role,
          (SELECT count(*) FROM {members} o WHERE o.{key} = m.{key}
             AND o.user_id <> :u AND o.archived_at IS NULL) AS others,
          (SELECT count(*) FROM {members} o WHERE o.{key} = m.{key}
             AND o.user_id <> :u AND o.archived_at IS NULL AND o.role = 'owner') AS other_owners
        FROM {members} m WHERE m.user_id = :u AND m.archived_at IS NULL
        ORDER BY m.{key}
        """,  # noqa: S608 — identifiers are module constants
        u=u,
    )
    to_delete, handed = [], 0
    for space in spaces:
        if space["others"] == 0:
            to_delete.append(space["id"])
            continue
        if space["other_owners"] == 0:
            await sql.run(
                f"""
                UPDATE {members} SET role = 'owner', updated_at = now()
                WHERE {key} = :s AND user_id = (
                  SELECT user_id FROM {members} WHERE {key} = :s AND user_id <> :u
                    AND archived_at IS NULL ORDER BY created_at, user_id LIMIT 1)
                """,  # noqa: S608
                s=space["id"], u=u,
            )
        if space["role"] == "owner":
            handed += 1
    return to_delete, handed


async def _plan_shopping_lists(sql: _Sql, u):
    spaces = await sql.rows(
        """
        SELECT l.id, l.owner_id,
          (SELECT count(*) FROM shopping_list_users o WHERE o.shopping_list_id = l.id
             AND o.user_id <> :u AND o.archived_at IS NULL) AS others
        FROM shopping_lists l
        WHERE l.owner_id = :u OR EXISTS (
          SELECT 1 FROM shopping_list_users m WHERE m.shopping_list_id = l.id
            AND m.user_id = :u AND m.archived_at IS NULL)
        ORDER BY l.id
        """,
        u=u,
    )
    to_delete, handed = [], 0
    for space in spaces:
        if space["owner_id"] != u:
            continue  # its owner stays; the user's membership cascades
        if space["others"] == 0:
            to_delete.append(space["id"])
            continue
        new_owner = (await sql.rows(
            """
            SELECT user_id FROM shopping_list_users WHERE shopping_list_id = :s
              AND user_id <> :u AND archived_at IS NULL
            ORDER BY (role = 'owner') DESC, created_at, user_id LIMIT 1
            """,
            s=space["id"], u=u,
        ))[0]["user_id"]
        await sql.run(
            "UPDATE shopping_lists SET owner_id = :n, updated_at = now() WHERE id = :s",
            n=new_owner, s=space["id"],
        )
        await sql.run(
            "UPDATE shopping_list_users SET role = 'owner', updated_at = now() "
            "WHERE shopping_list_id = :s AND user_id = :n",
            s=space["id"], n=new_owner,
        )
        handed += 1
    return to_delete, handed


async def _plan_calendars(sql: _Sql, u):
    spaces = await sql.rows(
        """
        SELECT c.id, c.owner_id,
          EXISTS (SELECT 1 FROM calendar_users m WHERE m.calendar_id = c.id
            AND m.user_id = :u AND m.archived_at IS NULL AND m.role = 'owner') AS is_role_owner,
          (SELECT count(*) FROM calendar_users o WHERE o.calendar_id = c.id
             AND o.user_id <> :u AND o.archived_at IS NULL) AS others
        FROM calendars c
        WHERE c.owner_id = :u OR EXISTS (
          SELECT 1 FROM calendar_users m WHERE m.calendar_id = c.id
            AND m.user_id = :u AND m.archived_at IS NULL)
        ORDER BY c.id
        """,
        u=u,
    )
    to_delete, handed = [], 0
    for space in spaces:
        if space["others"] == 0:
            # Deleted even when owner_id names someone else: every creation
            # path adds an owner membership and an owner cannot leave without
            # transferring, so such a creator already handed it over and left.
            to_delete.append(space["id"])
            continue
        if not (space["is_role_owner"] or space["owner_id"] == u):
            continue
        if space["is_role_owner"]:
            # One active owner per calendar (uq_calendar_users_one_owner_active):
            # the user's row has to go before anyone else can be promoted.
            await sql.run(
                "DELETE FROM calendar_users WHERE calendar_id = :c AND user_id = :u",
                c=space["id"], u=u,
            )
        owners = await sql.rows(
            "SELECT user_id FROM calendar_users WHERE calendar_id = :c AND user_id <> :u "
            "AND archived_at IS NULL AND role = 'owner'",
            c=space["id"], u=u,
        )
        if not owners:
            owners = await sql.rows(
                """
                UPDATE calendar_users SET role = 'owner', updated_at = now()
                WHERE calendar_id = :c AND user_id = (
                  SELECT user_id FROM calendar_users WHERE calendar_id = :c
                    AND user_id <> :u AND archived_at IS NULL
                  ORDER BY created_at, user_id LIMIT 1)
                RETURNING user_id
                """,
                c=space["id"], u=u,
            )
        new_owner = owners[0]["user_id"]
        # The existing role-only transfer leaves owner_id on the creator, so
        # this runs even when the user is no longer the role-owner; a default
        # calendar stops being one (one default per owner).
        await sql.run(
            "UPDATE calendars SET owner_id = :n, is_default = false, updated_at = now() "
            "WHERE id = :c AND owner_id = :u",
            n=new_owner, c=space["id"], u=u,
        )
        handed += 1
    return to_delete, handed


async def erase_user(session: AsyncSession, user_id) -> ErasureResult | None:
    """Erase `user_id` on `session`'s transaction. Never commits.

    Returns `None` when the user does not exist (or a concurrent deletion
    already removed them), otherwise what the caller needs next: the Auth0
    id to delete, the deleted recipe ids (media purge) and counts."""
    sql = _Sql(session)
    found = await sql.rows(
        "SELECT id, auth0_id FROM users WHERE id = :u FOR UPDATE", u=user_id
    )
    if not found:
        return None
    u = found[0]["id"]
    result = ErasureResult(user_id=u, auth0_id=found[0]["auth0_id"])

    delete: dict[str, list] = {}
    delete["recipe_books"], result.spaces_handed_over["recipe_books"] = (
        await _plan_membership_spaces(sql, "recipe_book_users", "recipe_book_id", u)
    )
    delete["pantries"], result.spaces_handed_over["pantries"] = (
        await _plan_membership_spaces(sql, "pantry_users", "pantry_id", u)
    )
    delete["shopping_lists"], result.spaces_handed_over["shopping_lists"] = (
        await _plan_shopping_lists(sql, u)
    )
    delete["calendars"], result.spaces_handed_over["calendars"] = await _plan_calendars(sql, u)

    books, pantries, cals = delete["recipe_books"], delete["pantries"], delete["calendars"]
    recipes = await sql.ids(
        "SELECT id FROM recipes WHERE recipe_book_id = ANY(CAST(:b AS uuid[])) ORDER BY id", b=books
    )
    meals = await sql.ids(
        "SELECT id FROM meals WHERE recipe_book_id = ANY(CAST(:b AS uuid[]))", b=books
    )
    result.deleted_recipe_ids = recipes

    # 3. What would block the deletes below.
    await sql.run("DELETE FROM meal_recipes WHERE recipe_id = ANY(CAST(:r AS uuid[]))", r=recipes)
    await sql.run(
        "DELETE FROM cooking_logs WHERE recipe_id = ANY(CAST(:r AS uuid[])) "
        "OR meal_id = ANY(CAST(:m AS uuid[])) OR pantry_id = ANY(CAST(:p AS uuid[]))",
        r=recipes, m=meals, p=pantries,
    )
    await sql.run("DELETE FROM meal_events WHERE calendar_id = ANY(CAST(:c AS uuid[]))", c=cals)
    await sql.run(
        "DELETE FROM meal_recurrence_rules WHERE calendar_id = ANY(CAST(:c AS uuid[]))", c=cals
    )
    await sql.run("UPDATE ingredients SET submitted_by_id = NULL WHERE submitted_by_id = :u", u=u)
    await sql.run(
        "UPDATE users SET default_recipe_book_id = NULL, previous_recipe_book_id = NULL, "
        "default_shopping_list_id = NULL, previous_shopping_list_id = NULL WHERE id = :u",
        u=u,
    )

    # 4. The solo spaces.
    for kind in _SPACE_KINDS:
        await sql.run(f"DELETE FROM {kind} WHERE id = ANY(CAST(:ids AS uuid[]))", ids=delete[kind])  # noqa: S608
        result.spaces_deleted[kind] = len(delete[kind])

    # 5. Plans on surviving calendars stay with the calendar's owner.
    for table in ("meal_events", "meal_recurrence_rules"):
        await sql.run(
            f"UPDATE {table} t SET owner_id = c.owner_id, updated_at = now() "  # noqa: S608
            "FROM calendars c WHERE t.calendar_id = c.id AND t.owner_id = :u",
            u=u,
        )

    # 6. Unlink what has no FK; delete the account.
    await sql.run("UPDATE error_logs SET user_id = NULL WHERE user_id = :u", u=u)
    await sql.run("DELETE FROM users WHERE id = :u", u=u)

    # 7. Tombstone + audit.
    await sql.run(
        """
        INSERT INTO deleted_identities
          (id, auth0_sub_sha256, refuse_tokens_issued_before, created_at, updated_at)
        VALUES (:id, :h, now() + make_interval(secs => :w), now(), now())
        ON CONFLICT (auth0_sub_sha256) DO UPDATE
          SET refuse_tokens_issued_before = EXCLUDED.refuse_tokens_issued_before,
              updated_at = now()
        """,
        id=uuid.uuid4(), h=sub_digest(result.auth0_id), w=GUARD_WINDOW.total_seconds(),
    )
    await write_audit(session, "AccountDeletionAudit", {
        "actor": "self-service",
        "deleted_user_id": str(u),
        "spaces_deleted": result.spaces_deleted,
        "spaces_handed_over": result.spaces_handed_over,
        "recipes_deleted": len(recipes),
    })
    return result


async def write_audit(session: AsyncSession, error_type: str, payload: dict) -> None:
    """One `service='audit'` row, `user_id` NULL. Never email or name: the
    row outlives the account it describes."""
    await session.execute(
        text(
            "INSERT INTO error_logs (id, created_at, updated_at, service, error_type, "
            "error_message, user_id) VALUES (:id, now(), now(), 'audit', :t, :m, NULL)"
        ),
        {"id": uuid.uuid4(), "t": error_type, "m": json.dumps(payload, sort_keys=True)},
    )
