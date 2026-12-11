"""aicns1 — AI consent across the API (Apple 5.1.2(i)).

The acceptance test of this story is the negative case: with consent absent,
a call that would have gone to OpenAI or Anthropic does not. Every "refused"
test below asserts on the provider SDK (`openai.OpenAI`, `openai.AsyncOpenAI`)
or on `get_llm_provider` — never only on a stored flag.

The default `mock_user` has consented (conftest); each test here that needs a
user without consent sets the attributes on it.
"""

from __future__ import annotations

import base64
import re
import uuid
from pathlib import Path
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from conftest import MockExecuteResult, MockRecipeBook, MockRecipeBookUser
from utils.models.user import AI_CONSENT_VERSION
from utils.services.ai_consent import AI_CONSENT_REQUIRED_CODE, require_ai_egress

REPO = Path(__file__).resolve().parents[3]

NOT_ASKED = {"ai_consent_status": None, "ai_consent_version": None, "ai_consent_decided_at": None}
DECLINED = {"ai_consent_status": "declined"}
WITHDRAWN = {"ai_consent_status": "withdrawn"}
STALE_GRANT = {"ai_consent_status": "granted", "ai_consent_version": "2000-01-01"}
NON_CONSENTING = [NOT_ASKED, DECLINED, WITHDRAWN, STALE_GRANT]
NON_CONSENTING_IDS = ["not-asked", "declined", "withdrawn", "stale-grant"]


def _set(user, attrs):
    for key, value in attrs.items():
        setattr(user, key, value)


def _async_openai():
    """An `openai.AsyncOpenAI` double whose client records embeddings + chat calls."""
    client = MagicMock()
    client.embeddings.create = AsyncMock(
        return_value=MagicMock(data=[MagicMock(embedding=[0.1] * 384)])
    )
    client.chat.completions.create = AsyncMock(
        return_value=MagicMock(choices=[MagicMock(message=MagicMock(
            content='{"primary_vibe": "comfort", "secondary_vibe": null}'
        ))])
    )
    return client


# ---------------------------------------------------------------------------
# GET /v1/users/me and PUT /v1/users/me/ai-consent
# ---------------------------------------------------------------------------


class TestConsentState:
    def test_existing_user_reads_as_not_asked(self, client, mock_user, mock_async_db):
        _set(mock_user, NOT_ASKED)
        mock_async_db.db.execute.return_value = MockExecuteResult([0])
        consent = client.get("/v1/users/me").json()["ai_consent"]
        assert consent == {
            "status": "not_asked",
            "active": False,
            "version": None,
            "decided_at": None,
            "current_version": AI_CONSENT_VERSION,
            "needs_prompt": True,
        }

    def test_consenting_user(self, client, mock_user, mock_async_db):
        mock_async_db.db.execute.return_value = MockExecuteResult([0])
        consent = client.get("/v1/users/me").json()["ai_consent"]
        assert consent["status"] == "granted"
        assert consent["active"] is True
        assert consent["needs_prompt"] is False

    def test_stale_grant_is_inactive_and_asks_again(self, client, mock_user, mock_async_db):
        _set(mock_user, STALE_GRANT)
        mock_async_db.db.execute.return_value = MockExecuteResult([0])
        consent = client.get("/v1/users/me").json()["ai_consent"]
        assert consent["active"] is False
        assert consent["needs_prompt"] is True


def _audit_rows(mock_async_db):
    from utils.models.error_log import ErrorLog

    return [
        call.args[0] for call in mock_async_db.db.add.call_args_list
        if isinstance(call.args[0], ErrorLog)
    ]


class TestSetConsent:
    URL = "/v1/users/me/ai-consent"

    def _put(self, client, granted, version=AI_CONSENT_VERSION):
        return client.put(self.URL, json={"granted": granted, "disclosure_version": version})

    def test_grant_from_not_asked_records_and_audits(self, client, mock_user, mock_async_db):
        _set(mock_user, NOT_ASKED)
        response = self._put(client, True)
        assert response.status_code == 200
        assert response.json()["status"] == "granted"
        assert response.json()["active"] is True
        assert mock_user.ai_consent_status == "granted"
        assert mock_user.ai_consent_version == AI_CONSENT_VERSION
        assert mock_user.ai_consent_decided_at is not None
        (audit,) = _audit_rows(mock_async_db)
        assert audit.service == "audit"
        assert audit.error_type == "AiConsentChange"
        assert audit.user_id == mock_user.id
        assert "not_asked -> granted" in audit.error_message
        # Ids and versions only — never the email or name.
        assert mock_user.email not in audit.error_message
        mock_async_db.db.commit.assert_awaited()

    def test_grant_of_an_outdated_disclosure_is_refused(self, client, mock_user, mock_async_db):
        _set(mock_user, NOT_ASKED)
        response = self._put(client, True, version="2000-01-01")
        assert response.status_code == 409
        body = response.json()
        assert body["error_code"] == 321
        assert body["data"]["current_version"] == AI_CONSENT_VERSION
        assert mock_user.ai_consent_status is None
        assert _audit_rows(mock_async_db) == []

    def test_decline_from_not_asked(self, client, mock_user, mock_async_db):
        _set(mock_user, NOT_ASKED)
        response = self._put(client, False)
        assert response.json()["status"] == "declined"
        assert response.json()["needs_prompt"] is False
        (audit,) = _audit_rows(mock_async_db)
        assert "not_asked -> declined" in audit.error_message

    def test_no_after_a_grant_is_a_withdrawal(self, client, mock_user, mock_async_db):
        response = self._put(client, False)
        assert response.json()["status"] == "withdrawn"
        assert response.json()["active"] is False
        (audit,) = _audit_rows(mock_async_db)
        assert "granted -> withdrawn" in audit.error_message

    def test_repeating_the_current_answer_writes_nothing(self, client, mock_user, mock_async_db):
        _set(mock_user, {"ai_consent_status": "withdrawn", "ai_consent_version": AI_CONSENT_VERSION})
        response = self._put(client, False)
        assert response.json()["status"] == "withdrawn"
        self._put(client, True)  # then a real change, to prove the spy works
        (audit,) = _audit_rows(mock_async_db)
        assert "withdrawn -> granted" in audit.error_message

    def test_repeat_grant_writes_nothing(self, client, mock_user, mock_async_db):
        assert self._put(client, True).json()["status"] == "granted"
        assert _audit_rows(mock_async_db) == []
        mock_async_db.db.commit.assert_not_awaited()

    def test_a_new_disclosure_version_on_a_decline_is_a_change(self, client, mock_user, mock_async_db):
        _set(mock_user, {"ai_consent_status": "declined", "ai_consent_version": "2000-01-01"})
        assert self._put(client, False).json()["version"] == AI_CONSENT_VERSION
        (audit,) = _audit_rows(mock_async_db)
        assert "declined -> declined" in audit.error_message

    @pytest.mark.parametrize("body", [{"granted": True}, {"granted": True, "disclosure_version": ""}])
    def test_disclosure_version_is_required(self, client, body):
        assert client.put(self.URL, json=body).status_code == 422


# ---------------------------------------------------------------------------
# Chat
# ---------------------------------------------------------------------------


class TestChatGate:
    @pytest.mark.parametrize("attrs", NON_CONSENTING, ids=NON_CONSENTING_IDS)
    def test_new_thread_refused_with_typed_error(self, client, mock_user, attrs):
        _set(mock_user, attrs)
        response = client.post("/v1/chat/threads", json={})
        assert response.status_code == 403
        body = response.json()
        assert body["error_code"] == 320
        assert body["retryable"] is False
        assert body["data"]["needs_prompt"] is (attrs in (NOT_ASKED, STALE_GRANT))

    @pytest.mark.parametrize("attrs", NON_CONSENTING, ids=NON_CONSENTING_IDS)
    def test_send_message_refused_before_the_stream_opens(self, client, mock_user, attrs):
        _set(mock_user, attrs)
        with patch("api.v1.chat.send_message.run_chat_agent") as agent, \
             patch("agent.llm.provider.get_llm_provider") as get_provider:
            response = client.post(
                f"/v1/chat/threads/{uuid.uuid4()}/messages", json={"message": "what's in my pantry?"}
            )
        assert response.status_code == 403
        # Raised outside an Endpoint, so this is the app-level handler's body.
        assert response.json()["error_code"] == 320
        assert response.json()["retryable"] is False
        assert "needs_prompt" in response.json()["data"]
        agent.assert_not_called()
        get_provider.assert_not_called()

    async def test_agent_loop_refuses_without_consent_when_called_directly(self):
        """For callers that skip send_message's check (eval harness, tests)."""
        from api.v1.chat.agent_loop import run_chat_agent

        user = MagicMock(id=uuid.uuid4(), ai_consent_status="withdrawn",
                         ai_consent_version=AI_CONSENT_VERSION)
        database = MagicMock()
        with patch("agent.llm.provider.get_llm_provider") as get_provider:
            events = [e async for e in run_chat_agent("t1", "hello", user, database)]
        assert events == [{
            "type": "error",
            "code": AI_CONSENT_REQUIRED_CODE,
            "message": events[0]["message"],
        }]
        get_provider.assert_not_called()
        database.create.assert_not_called()  # the message was not even stored

    async def test_agent_loop_runs_provider_calls_inside_the_users_scope(self):
        """Consent present: unchanged behaviour, and every provider call passes
        the same backstop the real providers run."""
        from api.v1.chat.agent_loop import run_chat_agent

        class _ScopedProvider:
            calls = 0

            def chat(self, messages, tools=None, temperature=0.7):
                require_ai_egress("test.chat")
                _ScopedProvider.calls += 1
                return MagicMock(finish_reason="stop", tool_calls=None, content="",
                                 model="m", usage={"prompt_tokens": 1, "completion_tokens": 1})

            async def stream_chat(self, messages, temperature=0.7):
                require_ai_egress("test.stream_chat")
                yield "Hi"

        user = MagicMock(id=uuid.uuid4(), ai_consent_status="granted",
                         ai_consent_version=AI_CONSENT_VERSION)
        database = MagicMock()
        database.db.get.return_value = MagicMock(chats=[])
        database.create.side_effect = lambda obj: setattr(obj, "id", uuid.uuid4())
        with patch("api.v1.chat.agent_loop.get_user_monthly_tokens", return_value=0), \
             patch("config.settings") as settings, \
             patch("agent.llm.provider.get_llm_provider", return_value=_ScopedProvider()):
            settings.e2e_test_mode = False
            settings.ai_chat_monthly_token_cap = 10_000
            events = [e async for e in run_chat_agent("t1", "hello", user, database)]
        assert [e["type"] for e in events] == ["token", "done"]
        assert _ScopedProvider.calls == 1


# ---------------------------------------------------------------------------
# Imports
# ---------------------------------------------------------------------------


def _book(mock_async_db, mock_user, book_id="book-1"):
    from utils.models.recipe_book import RecipeBook
    from utils.models.recipe_book_user import RecipeBookUser

    mock_async_db.set_find_by(
        RecipeBookUser,
        MockRecipeBookUser(user_id=str(mock_user.id), recipe_book_id=book_id, role="owner"),
        user_id=str(mock_user.id), recipe_book_id=book_id,
    )
    mock_async_db.set_find_by(RecipeBook, MockRecipeBook(id=book_id), id=book_id)
    return book_id


AUDIO_B64 = base64.b64encode(b"fake audio").decode()
AI_ONLY_IMPORTS = [
    {"source_type": "photo", "ocr_texts": ["Grandma's cookies: 2 cups flour"]},
    {"source_type": "image", "s3_key": "imports/x/photo.jpg"},
    {"source_type": "audio", "file_base64": AUDIO_B64, "file_name": "voice.m4a"},
    {"source_type": "video_file", "s3_key": "imports/x/clip.mp4"},
    {"source_type": "url", "url": "https://www.tiktok.com/@chef/video/1"},
    {"source_type": "url", "url": "https://www.instagram.com/reel/abc/"},
]


class TestImportGate:
    @pytest.mark.parametrize("attrs", NON_CONSENTING, ids=NON_CONSENTING_IDS)
    @pytest.mark.parametrize("body", AI_ONLY_IMPORTS,
                             ids=["photo", "image", "audio", "video_file", "tiktok", "instagram"])
    @patch("api.v1.import_job.start_import.parse_source_task")
    def test_ai_only_imports_refused_before_a_job_exists(
        self, task, client, mock_async_db, mock_user, attrs, body
    ):
        _set(mock_user, attrs)
        book_id = _book(mock_async_db, mock_user)
        with patch("openai.OpenAI") as sdk, \
             patch.object(mock_async_db, "create", wraps=mock_async_db.create) as create:
            response = client.post(f"/v1/recipe-books/{book_id}/import", json=body)
        assert response.status_code == 403
        assert response.json()["error_code"] == 320
        sdk.assert_not_called()
        create.assert_not_called()
        task.delay.assert_not_called()

    @pytest.mark.parametrize("body", [
        {"source_type": "url", "url": "https://www.seriouseats.com/a-recipe"},
        {"source_type": "url_list", "urls": ["https://example.com/a", "https://www.tiktok.com/@c/video/2"]},
        {"source_type": "text", "raw_text": "2 cups flour, 1 egg, mix"},
    ], ids=["web-url", "url-list", "text"])
    @patch("api.v1.import_job.start_import.parse_source_task")
    def test_imports_with_a_non_ai_path_still_start(self, task, client, mock_async_db, mock_user, body):
        """Web pages import from structured data; a url_list's social item fails
        later, item by item, in the worker."""
        _set(mock_user, DECLINED)
        book_id = _book(mock_async_db, mock_user)
        with patch("openai.OpenAI") as sdk:
            response = client.post(f"/v1/recipe-books/{book_id}/import", json=body)
        assert response.status_code == 201
        sdk.assert_not_called()
        task.delay.assert_called_once()

    @patch("api.v1.import_job.start_import.parse_source_task")
    def test_inline_audio_is_transcribed_with_consent_inside_the_scope(
        self, task, client, mock_async_db, mock_user
    ):
        """Consent present: unchanged behaviour. The transcription runs in a
        threadpool; it only passes the backstop if the scope travelled with it."""
        book_id = _book(mock_async_db, mock_user)
        openai_client = MagicMock()
        openai_client.audio.transcriptions.create.return_value = MagicMock(text="two cups flour")
        with patch("openai.OpenAI", return_value=openai_client):
            response = client.post(
                f"/v1/recipe-books/{book_id}/import",
                json={"source_type": "audio", "file_base64": AUDIO_B64, "file_name": "v.m4a"},
            )
        assert response.status_code == 201
        openai_client.audio.transcriptions.create.assert_called_once()

    @pytest.mark.parametrize(("attrs", "boundary_calls"), [(DECLINED, 0), ({}, 1)],
                             ids=["declined", "granted"])
    @patch("api.v1.import_job.start_import.parse_source_task")
    @patch("utils.services.recipe_extractors.pdf_extractor.extract_text_from_pdf")
    @patch("utils.services.recipe_extractors.pdf_extractor.classify_pdf")
    def test_inline_pdf_splits_only_with_consent(
        self, classify, extract_text, task, client, mock_async_db, mock_user, attrs, boundary_calls
    ):
        from utils.services.recipe_extractors.pdf_extractor import PDFType

        _set(mock_user, attrs)
        book_id = _book(mock_async_db, mock_user)
        classify.return_value = (PDFType.TEXT, 3)
        extract_text.return_value = "Ingredients: flour. Bake. " * 300
        openai_client = MagicMock()
        openai_client.chat.completions.create.return_value = MagicMock(choices=[MagicMock(
            message=MagicMock(content='{"recipes": [{"title": "A", "text": "a"}]}')
        )])
        with patch("openai.OpenAI", return_value=openai_client):
            response = client.post(
                f"/v1/recipe-books/{book_id}/import",
                json={"source_type": "pdf", "file_base64": AUDIO_B64, "file_name": "r.pdf"},
            )
        assert response.status_code == 201
        assert response.json()["total_items"] == 1
        assert openai_client.chat.completions.create.call_count == boundary_calls


# ---------------------------------------------------------------------------
# Recipe vibes + embeddings, and search
# ---------------------------------------------------------------------------


class TestRecipeAndSearchGates:
    @pytest.mark.parametrize(("attrs", "ai_calls"), [(DECLINED, 0), (NOT_ASKED, 0), ({}, 1)],
                             ids=["declined", "not-asked", "granted"])
    def test_create_recipe_sends_text_only_with_consent(
        self, client, mock_async_db, mock_user, attrs, ai_calls
    ):
        _set(mock_user, attrs)
        book_id = _book(mock_async_db, mock_user)
        from api.v1.search import generate_recipe_embedding as helpers

        sdk_client = _async_openai()
        with patch("openai.AsyncOpenAI", return_value=sdk_client) as sdk, \
             patch.object(helpers, "generate_recipe_embedding",
                          wraps=helpers.generate_recipe_embedding) as embed, \
             patch.object(helpers, "assign_vibes_for_recipe",
                          wraps=helpers.assign_vibes_for_recipe) as vibes:
            response = client.post(
                f"/v1/recipe-books/{book_id}/recipes",
                json={"name": "Grandma's Soup", "description": "family recipe"},
            )
        assert response.status_code == 201
        # The entry gate, not only the backstop: without consent the helpers
        # are never entered.
        assert embed.call_count == vibes.call_count == ai_calls
        assert sdk.call_count == 2 * ai_calls  # vibes + embedding
        assert sdk_client.embeddings.create.await_count == ai_calls
        assert sdk_client.chat.completions.create.await_count == ai_calls

    @pytest.mark.parametrize(("attrs", "ai_calls"), [(WITHDRAWN, 0), ({}, 1)],
                             ids=["withdrawn", "granted"])
    def test_update_recipe_reembeds_only_with_consent(
        self, client, mock_async_db, mock_user, attrs, ai_calls
    ):
        from conftest import MockRecipe
        from utils.models.recipe import Recipe
        from utils.models.recipe_book_user import RecipeBookUser

        _set(mock_user, attrs)
        recipe_id = "recipe-1"
        mock_async_db.set_find_by(Recipe, MockRecipe(id=recipe_id, recipe_book_id="book-1", tags=[]),
                                  id=recipe_id)
        mock_async_db.set_find_by(
            RecipeBookUser,
            MockRecipeBookUser(user_id=str(mock_user.id), recipe_book_id="book-1", role="owner"),
            user_id=str(mock_user.id), recipe_book_id="book-1",
        )
        from api.v1.search import generate_recipe_embedding as helpers

        sdk_client = _async_openai()
        with patch("openai.AsyncOpenAI", return_value=sdk_client), \
             patch.object(helpers, "generate_recipe_embedding",
                          wraps=helpers.generate_recipe_embedding) as embed:
            response = client.put(f"/v1/recipes/{recipe_id}", json={"description": "now spicier"})
        assert response.status_code == 200
        assert embed.call_count == ai_calls  # entry gate
        assert sdk_client.embeddings.create.await_count == ai_calls

    @pytest.mark.parametrize(("attrs", "ai_calls"), [(DECLINED, 0), (STALE_GRANT, 0), ({}, 1)],
                             ids=["declined", "stale-grant", "granted"])
    async def test_search_embeds_the_query_only_with_consent(
        self, mock_async_db, mock_user, attrs, ai_calls
    ):
        from api.v1.search.unified_search import UnifiedSearch

        _set(mock_user, attrs)
        mock_async_db.db.execute.return_value = MockExecuteResult([])
        sdk_client = _async_openai()
        with patch("openai.AsyncOpenAI", return_value=sdk_client), \
             patch.object(UnifiedSearch, "_generate_query_embedding", autospec=True,
                          side_effect=UnifiedSearch._generate_query_embedding) as embed:
            result = await UnifiedSearch(user=mock_user, database=mock_async_db).execute(q="soup")
        assert result["success"] is True  # lexical search still answers
        assert embed.call_count == ai_calls  # entry gate
        assert sdk_client.embeddings.create.await_count == ai_calls

    async def test_helpers_send_nothing_outside_a_consent_scope(self, caplog):
        """The backstop for any future caller that forgets the entry-point check."""
        from api.v1.search.generate_recipe_embedding import (
            assign_vibes_for_recipe,
            generate_recipe_embedding,
        )
        from api.v1.search.unified_search import UnifiedSearch

        with patch("openai.AsyncOpenAI") as sdk:
            assert await generate_recipe_embedding("Soup", "d", ["t"]) is None
            assert await assign_vibes_for_recipe("Soup", "d") == (None, None)
            assert await UnifiedSearch._generate_query_embedding(MagicMock(), "soup") is None
        sdk.assert_not_called()
        assert "no consent scope" in caplog.text


# ---------------------------------------------------------------------------
# Inventory: a new provider call site cannot land without the backstop
# ---------------------------------------------------------------------------

# Every way this codebase reaches a third-party AI provider today.
_EGRESS = re.compile(
    r"\b(?:Async)?OpenAI\(|\b(?:Async)?Anthropic\(|"
    r"\.chat\.completions\.create\(|\.embeddings\.create\(|"
    r"\.audio\.transcriptions\.create\(|\.messages\.(?:create|stream)\("
)
# Code that runs on behalf of users. services/ingredient-scraper (public
# catalogue data) and services/eval (operator fixtures) are outside it on
# purpose; see docs/AI_CONSENT.md.
_USER_CODE_ROOTS = ["libraries/utils/utils", "libraries/agent/agent", "services/api/src", "services/worker/src"]


def test_every_provider_call_site_is_behind_the_backstop():
    """File-granular: a new module that calls a provider must call the guard.
    It cannot see a second, unguarded call added to a module that already
    has one; review still has to."""
    sites = []
    for root in _USER_CODE_ROOTS:
        for path in sorted((REPO / root).rglob("*.py")):
            text = path.read_text()
            if _EGRESS.search(text):
                sites.append(path)
                assert "require_ai_egress(" in text, (
                    f"{path.relative_to(REPO)} calls an AI provider without "
                    "require_ai_egress(); add the guard and an entry-point consent "
                    "check (aicns1, docs/AI_CONSENT.md)"
                )
    # The scan must have something to scan: if these paths move, it should
    # fail rather than pass over nothing.
    names = {p.name for p in sites}
    assert {"openai.py", "anthropic.py", "text_extractor.py", "unified_search.py",
            "generate_recipe_embedding.py", "audio_extractor.py"} <= names, names


def test_backfill_vibes_only_sends_consenting_owners_recipes():
    script = (REPO / "scripts/backfill_vibes.py").read_text()
    version = re.search(r'^AI_CONSENT_VERSION = "([^"]+)"', script, re.M)
    assert version and version.group(1) == AI_CONSENT_VERSION, (
        "scripts/backfill_vibes.py's AI_CONSENT_VERSION must match utils.models.user"
    )
    assert "u.ai_consent_status = 'granted'" in script
    assert "u.ai_consent_version = :consent_version" in script


# ---------------------------------------------------------------------------
# Retry of an item that failed for want of consent
# ---------------------------------------------------------------------------


class TestRetryConsentGate:
    def _item(self, mock_async_db, mock_user, *, error_code, owner_id=None):
        from conftest import MockImportItem, MockImportJob
        from utils.models.import_item import ImportItem
        from utils.models.import_job import ImportJob
        from utils.models.recipe_book_user import RecipeBookUser

        item = MockImportItem(id="item-1", import_job_id="job-1", status="failed",
                              last_successful_stage="parsed", retry_count=0,
                              error_message="x", error_code=error_code)
        job = MockImportJob(id="job-1", user_id=owner_id or str(mock_user.id),
                            recipe_book_id="book-1", status="failed")
        mock_async_db.set_find_by(ImportItem, item, id="item-1")
        mock_async_db.set_find_by(ImportJob, job, id="job-1")
        mock_async_db.set_find_by(
            RecipeBookUser,
            MockRecipeBookUser(user_id=str(mock_user.id), recipe_book_id="book-1", role="owner"),
            user_id=str(mock_user.id), recipe_book_id="book-1",
        )
        return item

    @patch("api.v1.import_job.retry_import_item.extract_task")
    def test_owner_without_consent_is_told_instead_of_requeued(
        self, extract, client, mock_async_db, mock_user
    ):
        _set(mock_user, DECLINED)
        item = self._item(mock_async_db, mock_user, error_code=AI_CONSENT_REQUIRED_CODE)
        response = client.post("/v1/import-items/item-1/retry")
        assert response.status_code == 403
        assert response.json()["error_code"] == 320
        extract.delay.assert_not_called()
        assert item.error_code == AI_CONSENT_REQUIRED_CODE  # untouched

    @pytest.mark.parametrize(("attrs", "error_code", "owner_id"), [
        ({}, AI_CONSENT_REQUIRED_CODE, None),          # granted since: retries
        (DECLINED, "EXTRACTION_ERROR", None),         # unrelated failure
        (DECLINED, AI_CONSENT_REQUIRED_CODE, "someone-else"),  # editor: worker decides
    ], ids=["granted-since", "other-failure", "editor"])
    @patch("api.v1.import_job.retry_import_item.extract_task")
    def test_retry_dispatches_otherwise(
        self, extract, client, mock_async_db, mock_user, attrs, error_code, owner_id
    ):
        _set(mock_user, attrs)
        self._item(mock_async_db, mock_user, error_code=error_code, owner_id=owner_id)
        response = client.post("/v1/import-items/item-1/retry")
        assert response.status_code == 200
        extract.delay.assert_called_once()
