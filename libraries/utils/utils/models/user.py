"""User model."""

import uuid
from datetime import UTC, datetime
from typing import TYPE_CHECKING, Any

from sqlalchemy import Boolean, CheckConstraint, DateTime, ForeignKey, String
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.ext.mutable import MutableList
from sqlalchemy.orm import Mapped, mapped_column, relationship

from utils.models.base import Base

# ---------------------------------------------------------------------------
# AI consent (aicns1, Apple 5.1.2(i))
# ---------------------------------------------------------------------------
#
# One consent covers every feature that sends user-derived content to a
# third-party AI provider (OpenAI, Anthropic): chat, AI imports, recipe
# vibes/embeddings and semantic search. See docs/AI_CONSENT.md for the
# inventory of call paths and what each one does without consent.
#
# `ai_consent_status` is NULL until the user answers ("not yet asked"), and
# NULL is NOT consent: existing users are not grandfathered.
#
# AI_CONSENT_VERSION names the disclosure text the app shows. Bump it when
# that text changes materially (a new provider, a new kind of data): a grant
# of an older version stops counting and the app asks again.
AI_CONSENT_VERSION = "2026-12-11"

AI_CONSENT_GRANTED = "granted"
AI_CONSENT_DECLINED = "declined"
AI_CONSENT_WITHDRAWN = "withdrawn"
AI_CONSENT_STATUSES = (AI_CONSENT_GRANTED, AI_CONSENT_DECLINED, AI_CONSENT_WITHDRAWN)


def has_ai_consent(user: Any) -> bool:
    """The one AI-consent predicate. Every AI entry point calls this.

    True only for an explicit grant of the CURRENT disclosure version. A
    missing user, an unanswered prompt, a decline, a withdrawal and a grant of
    an older disclosure are all False. Reads attributes with `getattr` so it
    works on detached rows and on the API test suite's duck-typed users.
    """
    if user is None:
        return False
    return (
        getattr(user, "ai_consent_status", None) == AI_CONSENT_GRANTED
        and getattr(user, "ai_consent_version", None) == AI_CONSENT_VERSION
    )


def ai_consent_needs_prompt(user: Any) -> bool:
    """Whether the app should show the consent screen.

    Unanswered users, and users whose grant predates the current disclosure.
    A decline or withdrawal is an answer and is not re-asked; Settings is
    where the user changes it.
    """
    status = getattr(user, "ai_consent_status", None)
    if status is None:
        return True
    return status == AI_CONSENT_GRANTED and not has_ai_consent(user)


# ---------------------------------------------------------------------------
# Privacy-policy notice (pvnote1, policy §9)
# ---------------------------------------------------------------------------
#
# Policy §9 promises that a material change is announced in the app the next
# time it is opened, with a link to the page. The record of that notice lives
# here, on the user, so it holds across devices and reinstalls and is evidence
# that notice was given. See docs/PRIVACY_POLICY_NOTICE.md.
#
# PRIVACY_POLICY_VERSION is the `Version X.Y` on app/web/privacy.html. The app
# carries the same value (`kPrivacyPolicyVersion`) together with the "what
# changed" copy for it, and tools/privacy-policy-version-check.py fails CI when
# the three disagree. Bump all three in the PR that changes the policy
# materially; a bump is what makes every existing user due for one notice.
PRIVACY_POLICY_VERSION = "1.1"


def privacy_policy_version_key(version: Any) -> tuple[int, ...] | None:
    """`"1.1"` -> `(1, 1)`, so versions compare numerically ("1.10" > "1.9").

    None for anything that is not dotted non-negative integers, including a
    non-string: a corrupt record must read as "never told", never as "told".
    """
    if not isinstance(version, str):
        return None
    parts = version.strip().split(".")
    if not all(part.isdigit() for part in parts):
        return None
    return tuple(int(part) for part in parts)


_PRIVACY_POLICY_CURRENT_KEY = privacy_policy_version_key(PRIVACY_POLICY_VERSION)


def privacy_policy_needs_notice(user: Any) -> bool:
    """Whether the app should tell this user the policy changed.

    True when the user was never recorded as told (NULL: every account that
    predates the column, and nothing else — new rows are stamped at creation)
    or was told about an older version. A record of the current or a newer
    version (a rollback) is not re-notified. Reads with `getattr` so it works on
    detached rows and on the API test suite's duck-typed users.
    """
    notified = privacy_policy_version_key(
        getattr(user, "privacy_policy_version_notified", None)
    )
    if notified is None:
        return True
    return notified < _PRIVACY_POLICY_CURRENT_KEY


def _utcnow() -> datetime:
    return datetime.now(UTC)


if TYPE_CHECKING:
    from utils.models.friend_request import FriendRequest
    from utils.models.friendship import Friendship
    from utils.models.import_job import ImportJob
    from utils.models.ingredient import Ingredient
    from utils.models.invitation import Invitation
    from utils.models.notification import Notification
    from utils.models.pantry_user import PantryUser
    from utils.models.parser_job import ParserJob
    from utils.models.recipe_book import RecipeBook
    from utils.models.recipe_book_user import RecipeBookUser
    from utils.models.shopping_list import ShoppingList
    from utils.models.shopping_list_user import ShoppingListUser
    from utils.models.suggestion import Suggestion
    from utils.models.thread import Thread


class User(Base):
    """User model - corresponds to Auth0 users."""

    __tablename__ = "users"

    __table_args__ = (
        CheckConstraint(
            "ai_consent_status IS NULL OR ai_consent_status IN "
            "('granted', 'declined', 'withdrawn')",
            name="ck_users_ai_consent_status",
        ),
    )

    # Override id to use String (auth0_id based)
    auth0_id: Mapped[str] = mapped_column(String, unique=True, nullable=False)
    email: Mapped[str | None] = mapped_column(String, unique=True, nullable=True)
    name: Mapped[str | None] = mapped_column(String, nullable=True)
    picture: Mapped[str | None] = mapped_column(String, nullable=True)
    email_verified: Mapped[bool] = mapped_column(Boolean, default=False)
    has_completed_onboarding: Mapped[bool] = mapped_column(Boolean, default=False)
    is_admin: Mapped[bool] = mapped_column(Boolean, default=False)

    # Username for social features (@username)
    username: Mapped[str | None] = mapped_column(
        String(20), unique=True, index=True, nullable=True
    )
    username_changed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    # Default recipe book for the user (opened on home screen)
    default_recipe_book_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("recipe_books.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )

    # Previous default recipe book (for auto-recovery when current is archived)
    previous_recipe_book_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("recipe_books.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )

    # Default shopping list for quick "Add to Cart" actions
    default_shopping_list_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("shopping_lists.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )

    # Previous default shopping list (for auto-recovery when current is completed)
    previous_shopping_list_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("shopping_lists.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )

    # Auth0 profile snapshot (synced on login)
    auth0_profile: Mapped[dict | None] = mapped_column(JSONB, nullable=True)

    # Notification settings
    notification_preferences: Mapped[dict | None] = mapped_column(
        JSONB,
        default={
            "push_enabled": True,
            "email_digest": "daily",
            "quiet_hours_start": "22:00",
            "quiet_hours_end": "08:00",
            "timezone": "America/Denver",
        },
        nullable=True,
    )
    # MutableList wrapping so in-place mutations (append/remove) are tracked by
    # SQLAlchemy's dirty state — plain JSONB treats `user.push_tokens.append(x)`
    # as a no-op because the attribute reference didn't change.
    push_tokens: Mapped[list | None] = mapped_column(
        MutableList.as_mutable(JSONB), default=list, nullable=True
    )

    # Recorded from the onboarding notification-permission step. Reflects
    # the OS AuthorizationStatus outcome, not which button the user tapped:
    # "granted" (authorized), "provisional", "declined" (denied or
    # notDetermined), or NULL (pre-notif-4 user / web).
    notification_permission_status: Mapped[str | None] = mapped_column(
        String, nullable=True
    )

    # AI consent (aicns1). NULL = not yet asked (not consent). The current
    # decision only; every change also writes a `service="audit"`,
    # `error_type="AiConsentChange"` error_logs row, which is the history.
    ai_consent_status: Mapped[str | None] = mapped_column(String, nullable=True)
    # The disclosure version the user was shown when they answered.
    ai_consent_version: Mapped[str | None] = mapped_column(String, nullable=True)
    # When the current status was decided (the grant time, while granted).
    ai_consent_decided_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    # Privacy-policy notice (pvnote1). The policy version this user was last
    # told about, and when. NULL = never told: every row that predates the
    # column, which the app tells once. New rows are stamped with the current
    # version at creation by the Python-side defaults here — every creation
    # path (`find_or_create_by` on first login, the E2E and MCP users) builds
    # `User(...)` and inserts it — so a new account never sees the notice.
    # Every later change also writes a `service="audit"`,
    # `error_type="PrivacyPolicyNotice"` error_logs row, which is the history.
    privacy_policy_version_notified: Mapped[str | None] = mapped_column(
        String, nullable=True, default=PRIVACY_POLICY_VERSION
    )
    privacy_policy_notified_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True, default=_utcnow
    )

    # Relationships
    default_recipe_book: Mapped["RecipeBook | None"] = relationship(
        foreign_keys=[default_recipe_book_id],
    )
    previous_recipe_book: Mapped["RecipeBook | None"] = relationship(
        foreign_keys=[previous_recipe_book_id],
    )
    default_shopping_list: Mapped["ShoppingList | None"] = relationship(
        foreign_keys=[default_shopping_list_id],
    )
    previous_shopping_list: Mapped["ShoppingList | None"] = relationship(
        foreign_keys=[previous_shopping_list_id],
    )
    pantry_memberships: Mapped[list["PantryUser"]] = relationship(
        "PantryUser",
        foreign_keys="[PantryUser.user_id]",
        back_populates="user", cascade="all, delete-orphan",
    )
    recipe_book_memberships: Mapped[list["RecipeBookUser"]] = relationship(
        "RecipeBookUser",
        foreign_keys="[RecipeBookUser.user_id]",
        back_populates="user", cascade="all, delete-orphan",
    )
    submitted_ingredients: Mapped[list["Ingredient"]] = relationship(
        back_populates="submitted_by"
    )
    threads: Mapped[list["Thread"]] = relationship(
        back_populates="user", cascade="all, delete-orphan"
    )
    suggestions: Mapped[list["Suggestion"]] = relationship(
        back_populates="user", cascade="all, delete-orphan"
    )
    notifications: Mapped[list["Notification"]] = relationship(
        "Notification",
        foreign_keys="[Notification.user_id]",
        back_populates="user", cascade="all, delete-orphan",
    )
    import_jobs: Mapped[list["ImportJob"]] = relationship(
        back_populates="user", cascade="all, delete-orphan"
    )
    parser_jobs: Mapped[list["ParserJob"]] = relationship(
        back_populates="user", cascade="all, delete-orphan"
    )
    shopping_list_memberships: Mapped[list["ShoppingListUser"]] = relationship(
        "ShoppingListUser",
        foreign_keys="[ShoppingListUser.user_id]",
        back_populates="user", cascade="all, delete-orphan",
    )

    # Invitation relationships
    sent_invitations: Mapped[list["Invitation"]] = relationship(
        "Invitation",
        foreign_keys="[Invitation.from_user_id]",
        back_populates="from_user",
        cascade="all, delete-orphan",
    )
    received_invitations: Mapped[list["Invitation"]] = relationship(
        "Invitation",
        foreign_keys="[Invitation.to_user_id]",
        back_populates="to_user",
    )

    # Friendship relationships
    friendships: Mapped[list["Friendship"]] = relationship(
        "Friendship",
        foreign_keys="[Friendship.user_id]",
        back_populates="user",
        cascade="all, delete-orphan",
    )
    sent_friend_requests: Mapped[list["FriendRequest"]] = relationship(
        "FriendRequest",
        foreign_keys="[FriendRequest.from_user_id]",
        back_populates="from_user",
        cascade="all, delete-orphan",
    )
    received_friend_requests: Mapped[list["FriendRequest"]] = relationship(
        "FriendRequest",
        foreign_keys="[FriendRequest.to_user_id]",
        back_populates="to_user",
        cascade="all, delete-orphan",
    )
