"""aicns1 — AI consent in the agent library.

Negative cases assert on the provider client: with consent absent, nothing is
sent. All tests here are `no_ai_scope`, so a call can only pass if the code
under test opened the user's consent scope itself.
"""

from __future__ import annotations

import uuid
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

import pytest
from utils.models.user import (
    AI_CONSENT_DECLINED,
    AI_CONSENT_GRANTED,
    AI_CONSENT_VERSION,
    AI_CONSENT_WITHDRAWN,
)
from utils.services.ai_consent import AiConsentRequired, ai_consent_scope

from agent.llm.provider import Message

pytestmark = pytest.mark.no_ai_scope


def _user(status=AI_CONSENT_GRANTED):
    return SimpleNamespace(
        id=uuid.uuid4(), ai_consent_status=status, ai_consent_version=AI_CONSENT_VERSION
    )


NON_CONSENTING = [
    _user(None),
    _user(AI_CONSENT_DECLINED),
    _user(AI_CONSENT_WITHDRAWN),
    None,
]
NON_CONSENTING_IDS = ["not-asked", "declined", "withdrawn", "no-user"]


async def _drain(gen):
    return [token async for token in gen]


# ---------------------------------------------------------------------------
# Providers: the backstop
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("scope_user", [*NON_CONSENTING, "unscoped"],
                         ids=[*NON_CONSENTING_IDS, "unscoped"])
async def test_openai_provider_sends_nothing_without_consent(scope_user):
    from agent.llm.openai import OpenAIProvider

    with patch("agent.llm.openai.OpenAI") as sync_sdk, \
         patch("agent.llm.openai.AsyncOpenAI") as async_sdk:
        provider = OpenAIProvider(api_key="k")

        async def attempt():
            with pytest.raises(AiConsentRequired):
                provider.chat([Message(role="user", content="my pantry has eggs")])
            with pytest.raises(AiConsentRequired):
                await _drain(provider.stream_chat([Message(role="user", content="hi")]))
            with pytest.raises(AiConsentRequired):
                provider.generate_embedding("my recipe text")

        if scope_user == "unscoped":
            await attempt()
        else:
            with ai_consent_scope(scope_user):
                await attempt()

    assert sync_sdk.return_value.mock_calls == []
    async_sdk.assert_not_called()


@pytest.mark.parametrize("scope_user", [*NON_CONSENTING, "unscoped"],
                         ids=[*NON_CONSENTING_IDS, "unscoped"])
async def test_anthropic_provider_sends_nothing_without_consent(scope_user):
    from agent.llm.anthropic import AnthropicProvider

    with patch("agent.llm.anthropic.Anthropic") as sync_sdk, \
         patch("agent.llm.anthropic.AsyncAnthropic") as async_sdk:
        provider = AnthropicProvider(api_key="k")

        async def attempt():
            with pytest.raises(AiConsentRequired):
                provider.chat([Message(role="user", content="my pantry has eggs")])
            with pytest.raises(AiConsentRequired):
                await _drain(provider.stream_chat([Message(role="user", content="hi")]))

        if scope_user == "unscoped":
            await attempt()
        else:
            with ai_consent_scope(scope_user):
                await attempt()

    assert sync_sdk.return_value.mock_calls == []
    async_sdk.assert_not_called()


def test_openai_provider_with_consent_is_unchanged():
    from agent.llm.openai import OpenAIProvider

    with patch("agent.llm.openai.OpenAI") as sdk:
        sdk.return_value.chat.completions.create.return_value = MagicMock(
            choices=[MagicMock(message=MagicMock(content="ok", tool_calls=None), finish_reason="stop")],
            model="gpt-4o-mini",
            usage=MagicMock(prompt_tokens=1, completion_tokens=1, total_tokens=2),
        )
        with ai_consent_scope(_user()):
            response = OpenAIProvider(api_key="k").chat([Message(role="user", content="hi")])
    assert response.content == "ok"
    sdk.return_value.chat.completions.create.assert_called_once()


# ---------------------------------------------------------------------------
# SuggestRecipeTool: reachable from chat and from MCP `suggest_recipe`
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("owner", NON_CONSENTING, ids=NON_CONSENTING_IDS)
def test_suggest_recipe_tool_refuses_without_consent(owner):
    from agent.tools.recipes import SuggestRecipeTool

    db = MagicMock()
    db.get.return_value = owner
    with patch("agent.llm.get_llm_provider") as get_provider:
        result = SuggestRecipeTool().execute(db=db, user_id=str(uuid.uuid4()), ingredients=["eggs"])
    get_provider.assert_not_called()
    assert result.success is False
    assert "turned off" in result.error


def test_suggest_recipe_tool_with_consent_calls_the_model():
    from agent.tools.recipes import SuggestRecipeTool

    db = MagicMock()
    db.get.return_value = _user()
    provider = MagicMock()
    provider.chat.return_value = MagicMock(content="Omelette", model="gpt-4o-mini")
    with patch("agent.llm.get_llm_provider", return_value=provider):
        result = SuggestRecipeTool().execute(db=db, user_id=str(uuid.uuid4()), ingredients=["eggs"])
    provider.chat.assert_called_once()
    assert result.success is True


def test_suggest_recipe_tool_reports_provider_failure():
    from agent.tools.recipes import SuggestRecipeTool

    db = MagicMock()
    db.get.return_value = _user()
    provider = MagicMock()
    provider.chat.side_effect = RuntimeError("upstream 500")
    with patch("agent.llm.get_llm_provider", return_value=provider):
        result = SuggestRecipeTool().execute(db=db, user_id="u", ingredients=["eggs"], cuisine="Thai",
                                             meal_type="dinner", dietary_restrictions=["vegan"])
    assert result.success is False
    assert result.error == "upstream 500"


# ---------------------------------------------------------------------------
# Suggestion agent: every trigger goes through `_execute_graph`
# ---------------------------------------------------------------------------


def _graph():
    graph = MagicMock()
    graph.nodes = {
        "fetch_context": MagicMock(return_value={"pantry_items": [{"ingredient_name": "eggs"}]}),
        "generate_suggestions": MagicMock(return_value={"suggestions": []}),
        "create_notifications": MagicMock(return_value={"created_suggestion_ids": []}),
        "handle_error": MagicMock(return_value={}),
    }
    return graph


@pytest.mark.parametrize("owner", NON_CONSENTING, ids=NON_CONSENTING_IDS)
def test_suggestion_agent_skips_users_without_consent(owner):
    from agent.runner import run_suggestion_agent

    db = MagicMock()
    db.get.return_value = owner
    graph = _graph()
    with patch("agent.runner.create_suggestion_graph", return_value=graph), \
         patch("agent.graph.nodes.get_llm_provider") as get_provider:
        state = run_suggestion_agent(user_id=str(uuid.uuid4()), trigger_type="expiring", db=db)
    assert state["current_step"] == "skipped_no_ai_consent"
    graph.nodes["fetch_context"].assert_not_called()
    graph.nodes["generate_suggestions"].assert_not_called()
    get_provider.assert_not_called()


def test_suggestion_agent_runs_for_a_consenting_user_inside_their_scope():
    """The real `generate_suggestions` node, so the provider backstop is live."""
    from agent.graph.nodes import generate_suggestions
    from agent.runner import run_suggestion_agent

    db = MagicMock()
    db.get.return_value = _user()
    graph = _graph()
    graph.nodes["generate_suggestions"] = generate_suggestions

    with patch("agent.runner.create_suggestion_graph", return_value=graph), \
         patch("agent.llm.openai.OpenAI") as sdk:
        sdk.return_value.chat.completions.create.return_value = MagicMock(
            choices=[MagicMock(message=MagicMock(content="Make an omelette", tool_calls=None),
                               finish_reason="stop")],
            model="gpt-4o-mini",
            usage=MagicMock(prompt_tokens=1, completion_tokens=1, total_tokens=2),
        )
        state = run_suggestion_agent(user_id=str(uuid.uuid4()), trigger_type="daily", db=db)
    sdk.return_value.chat.completions.create.assert_called_once()
    graph.nodes["create_notifications"].assert_called_once()
    assert state.get("error") is None
