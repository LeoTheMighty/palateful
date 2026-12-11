"""AI consent enforcement at the provider boundary (aicns1, Apple 5.1.2(i)).

Consent is enforced in two layers, and this module is the second one.

1. **Entry points** (chat, imports, recipe save, search, suggestions) ask
   `has_ai_consent(user)` (`utils.models.user`) and degrade in a way the user
   can see: a typed `AI_CONSENT_REQUIRED` error, a non-AI fallback, or a
   skipped optional step.

2. **The backstop.** Every function that sends data to OpenAI or Anthropic
   calls `require_ai_egress()` before it builds the request. That call passes
   only inside an `ai_consent_scope(user)` whose user has consented, or inside
   an explicit `operator_ai_scope(...)`. Anything else raises
   `AiConsentRequired` before a byte leaves: a declined user, and also a call
   path nobody wrapped. The second case is the point. A new endpoint that
   reaches an extractor without an entry-point check fails closed (and logs an
   ERROR naming the egress) instead of shipping user content silently.

The scope lives in a `ContextVar`, so it follows the work: into
`run_in_threadpool`, into `asyncio.run` inside a Celery task, and into the MCP
server's `copy_context()` hops. It does not leak between requests or between
Celery tasks, because each scope restores the previous value on exit.

The inventory of every egress and its entry point is `docs/AI_CONSENT.md`.
"""

from __future__ import annotations

import contextvars
import logging
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass
from typing import Any

from utils.models.user import has_ai_consent

logger = logging.getLogger(__name__)

# String form of ErrorCode.AI_CONSENT_REQUIRED for places that carry a string
# code rather than the enum: `import_items.error_code`, SSE error events and
# `ExtractionResult.error_code`.
AI_CONSENT_REQUIRED_CODE = "AI_CONSENT_REQUIRED"

AI_CONSENT_REQUIRED_MESSAGE = (
    "This feature sends your content to an AI service, and AI features are "
    "turned off for your account. You can turn them on in Settings."
)


@dataclass(frozen=True)
class _Scope:
    allowed: bool
    subject: str


_SCOPE: contextvars.ContextVar[_Scope | None] = contextvars.ContextVar(
    "palateful_ai_consent_scope", default=None
)


class AiConsentRequired(Exception):
    """Raised by `require_ai_egress` when no consent covers the current work."""

    def __init__(self, egress: str, reason: str):
        super().__init__(f"AI egress '{egress}' refused: {reason}")
        self.egress = egress
        self.reason = reason


@contextmanager
def _scoped(scope: _Scope) -> Iterator[None]:
    previous = _SCOPE.get()
    _SCOPE.set(scope)
    try:
        yield
    finally:
        # `set(previous)` rather than `reset(token)`: a chat stream's async
        # generator can be finalised from a different context than it started
        # in (client disconnect), where `reset` raises. Restoring the previous
        # value is equivalent in the normal case and harmless in that one.
        _SCOPE.set(previous)


@contextmanager
def ai_consent_scope(user: Any) -> Iterator[bool]:
    """Run a unit of work under `user`'s consent; yields whether AI is allowed.

    Entry points branch on the yielded bool for their visible degradation; the
    egress backstop reads the same decision. Consent is read once, here, at
    execution time, so a withdrawal applies to the next unit of work, including
    background work queued before it.
    """
    allowed = has_ai_consent(user)
    subject = f"user:{getattr(user, 'id', None)}"
    with _scoped(_Scope(allowed=allowed, subject=subject)):
        yield allowed


@contextmanager
def operator_ai_scope(reason: str) -> Iterator[None]:
    """Allow AI egress for operator tooling run on the operator's own inputs.

    For the eval harness and similar tools that send fixture data, not any
    user's content. Never wrap a request handler or a task that processes a
    user's data in this.
    """
    logger.debug("AI egress allowed by operator scope: %s", reason)
    with _scoped(_Scope(allowed=True, subject=f"operator:{reason}")):
        yield


def ai_egress_allowed(step: str) -> bool:
    """Whether the current scope permits AI egress. For optional AI steps.

    An optional step (the JSON-LD ingredient parse pass, PDF boundary
    detection, the AI fallback after a structured extractor) asks this and
    skips itself when it is False, rather than calling the guarded function and
    handling the refusal. `step` names it for the log line.
    """
    scope = _SCOPE.get()
    if scope is None:
        logger.warning(
            "Optional AI step '%s' skipped: no consent scope. Its entry point is "
            "missing ai_consent_scope(user) (aicns1).",
            step,
        )
        return False
    return scope.allowed


def require_ai_egress(egress: str) -> None:
    """Refuse unless the current scope permits sending data to an AI provider.

    Call this first in every function that talks to OpenAI or Anthropic, before
    the request is built. `egress` names the call site for the log line.
    """
    scope = _SCOPE.get()
    if scope is None:
        logger.error(
            "AI egress '%s' refused: no consent scope. A call path reached an AI "
            "provider without an entry-point consent check (aicns1); wrap the "
            "entry point in ai_consent_scope(user).",
            egress,
        )
        raise AiConsentRequired(egress, "no consent scope")
    if not scope.allowed:
        logger.info("AI egress '%s' refused for %s: no AI consent", egress, scope.subject)
        raise AiConsentRequired(egress, "no AI consent")
