"""pvnote1 — the privacy-policy notice record on the user (policy §9).

The predicate `privacy_policy_needs_notice` decides who the app tells; the
column defaults decide that a new account is recorded as told at creation,
without the notice. Both are asserted here, not assumed from the model.
"""

from __future__ import annotations

import re
from datetime import datetime
from types import SimpleNamespace

from utils.models.user import (
    PRIVACY_POLICY_VERSION,
    User,
    privacy_policy_needs_notice,
    privacy_policy_version_key,
)


def test_the_version_is_a_dotted_pair_like_the_page_header():
    # `Version X.Y` on app/web/privacy.html; tools/privacy-policy-version-check.py
    # compares the two, and its regex needs this shape.
    assert re.fullmatch(r"\d+\.\d+", PRIVACY_POLICY_VERSION)


class TestVersionKey:
    def test_dotted_integers_parse_and_compare_numerically(self):
        assert privacy_policy_version_key("1.1") == (1, 1)
        assert privacy_policy_version_key(" 2.0 ") == (2, 0)
        assert privacy_policy_version_key("1.10") > privacy_policy_version_key("1.9")

    def test_anything_else_is_none(self):
        for raw in (None, 11, 1.1, "", "1.a", "one point one", "1..1", "-1.0"):
            assert privacy_policy_version_key(raw) is None, raw


class TestNeedsNotice:
    def _user(self, notified):
        return SimpleNamespace(privacy_policy_version_notified=notified)

    def test_never_told_is_due(self):
        assert privacy_policy_needs_notice(self._user(None)) is True

    def test_a_row_without_the_attribute_is_due(self):
        # Detached rows and duck-typed users that predate the column.
        assert privacy_policy_needs_notice(SimpleNamespace()) is True

    def test_told_about_the_current_version_is_not_due(self):
        assert privacy_policy_needs_notice(self._user(PRIVACY_POLICY_VERSION)) is False

    def test_told_about_an_older_version_is_due(self):
        assert privacy_policy_needs_notice(self._user("1.0")) is True
        assert privacy_policy_needs_notice(self._user("0.9")) is True

    def test_told_about_a_newer_version_is_not_due(self):
        # A rollback must not re-notify everyone who saw the newer policy.
        assert privacy_policy_needs_notice(self._user("99.0")) is False

    def test_a_corrupt_record_fails_toward_notice(self):
        assert privacy_policy_needs_notice(self._user("garbage")) is True
        assert privacy_policy_needs_notice(self._user(11)) is True


class TestNewAccountsAreStampedAtCreation:
    """The Python-side column defaults are what keeps a new account from
    seeing the notice. Every creation path builds `User(...)` and inserts it
    (`find_or_create_by`), and SQLAlchemy applies a column default to any
    insert that does not carry the column — so these two assertions are the
    whole mechanism."""

    def test_version_default_is_the_current_version(self):
        column = User.__table__.c.privacy_policy_version_notified
        assert column.nullable is True
        assert column.default is not None
        assert column.default.arg == PRIVACY_POLICY_VERSION

    def test_notified_at_default_is_an_aware_now(self):
        column = User.__table__.c.privacy_policy_notified_at
        assert column.default is not None
        stamped = column.default.arg(None)  # SQLAlchemy passes an execution context
        assert isinstance(stamped, datetime)
        assert stamped.tzinfo is not None
