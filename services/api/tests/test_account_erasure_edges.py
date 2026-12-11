"""Erasure edges beyond E-4's household: the deleting user is only a member.

When A is an editor in someone else's book, list or calendar, nothing about
that space may change except A's membership disappearing; and a space with a
second owner already needs no promotion (so nobody else's role changes).
"""

# ruff: noqa: F811 — acct_db is a fixture imported from the harness by design

from account_deletion_harness import Seed, acct_db  # noqa: F401
from test_account_erasure import _erase, _role


async def test_member_only_spaces_lose_the_member_and_nothing_else(acct_db):
    s = Seed(acct_db)
    a, b, c, d = s.user(), s.user(), s.user(), s.user()
    b_book = s.book(b, members=((a, "editor"),))
    b_list = s.shopping_list(b, members=((a, "editor"),))
    b_cal = s.calendar(b, members=((a, "editor"),))
    a_event_on_b_cal = s.event(b_cal, a)
    co_owned = s.book(a, members=((c, "owner"), (d, "editor")))

    await _erase(acct_db, a["id"])

    assert _role(acct_db, "recipe_book_users", "recipe_book_id", b_book, b) == "owner"
    assert _role(acct_db, "recipe_book_users", "recipe_book_id", b_book, a) is None
    assert acct_db.scalar("SELECT owner_id FROM shopping_lists WHERE id = :i", i=b_list) == b["id"]
    assert _role(acct_db, "calendar_users", "calendar_id", b_cal, b) == "owner"
    assert acct_db.scalar("SELECT owner_id FROM meal_events WHERE id = :i", i=a_event_on_b_cal) == b["id"]
    assert _role(acct_db, "recipe_book_users", "recipe_book_id", co_owned, c) == "owner"
    assert _role(acct_db, "recipe_book_users", "recipe_book_id", co_owned, d) == "editor"
