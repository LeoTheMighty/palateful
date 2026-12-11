"""aicns1 — AI consent: the predicate, the egress backstop, and every utils gate.

The story's acceptance test is the negative case: with consent absent, a call
that would have reached OpenAI does not. Every test below that says "refused"
asserts on the provider client (a mock that records calls, or a patched SDK
constructor), not on a flag.

Tests marked `no_ai_scope` run without the suite's default operator scope
(`conftest._operator_ai_scope`), which is how they prove that an entry point
opens its own scope rather than borrowing the test's.
"""

from __future__ import annotations

import asyncio
import json
import uuid
from datetime import UTC, datetime
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

import pytest

from utils.models.import_item import ImportItem
from utils.models.import_job import ImportJob
from utils.models.user import (
    AI_CONSENT_DECLINED,
    AI_CONSENT_GRANTED,
    AI_CONSENT_VERSION,
    AI_CONSENT_WITHDRAWN,
    User,
    ai_consent_needs_prompt,
    has_ai_consent,
)
from utils.services.ai_consent import (
    AI_CONSENT_REQUIRED_CODE,
    AiConsentRequired,
    ai_consent_scope,
    ai_egress_allowed,
    operator_ai_scope,
    require_ai_egress,
)


def _user(status=AI_CONSENT_GRANTED, version=AI_CONSENT_VERSION):
    return SimpleNamespace(
        id=uuid.uuid4(),
        ai_consent_status=status,
        ai_consent_version=version,
        ai_consent_decided_at=datetime.now(UTC),
    )


GRANTED = _user()
NOT_ASKED = _user(status=None, version=None)
DECLINED = _user(status=AI_CONSENT_DECLINED)
WITHDRAWN = _user(status=AI_CONSENT_WITHDRAWN)
STALE_GRANT = _user(version="2000-01-01")


# ---------------------------------------------------------------------------
# The predicate
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("user", "consented", "prompt"),
    [
        (GRANTED, True, False),
        (NOT_ASKED, False, True),
        (DECLINED, False, False),
        (WITHDRAWN, False, False),
        # A grant of an older disclosure is not consent to the current one,
        # and is the one answered state that is asked again.
        (STALE_GRANT, False, True),
        (None, False, True),
        # A row from before the migration has no attribute at all.
        (SimpleNamespace(id=1), False, True),
    ],
    ids=["granted", "not-asked", "declined", "withdrawn", "stale-grant", "none", "no-attrs"],
)
def test_predicate_and_prompt(user, consented, prompt):
    assert has_ai_consent(user) is consented
    assert ai_consent_needs_prompt(user) is prompt


def test_existing_users_are_not_grandfathered():
    """A User row as the migration leaves it (columns NULL) has no consent."""
    row = User(auth0_id="auth0|existing", email="e@example.test")
    assert row.ai_consent_status is None
    assert has_ai_consent(row) is False
    assert ai_consent_needs_prompt(row) is True


# ---------------------------------------------------------------------------
# The backstop
# ---------------------------------------------------------------------------


@pytest.mark.no_ai_scope
def test_egress_without_any_scope_is_refused_and_logged(caplog):
    with pytest.raises(AiConsentRequired) as exc:
        require_ai_egress("probe")
    assert exc.value.reason == "no consent scope"
    assert "no consent scope" in caplog.text
    assert "probe" in caplog.text


@pytest.mark.no_ai_scope
@pytest.mark.parametrize("user", [NOT_ASKED, DECLINED, WITHDRAWN, STALE_GRANT, None])
def test_egress_in_a_non_consenting_scope_is_refused(user):
    with ai_consent_scope(user) as allowed:
        assert allowed is False
        assert ai_egress_allowed("probe") is False
        with pytest.raises(AiConsentRequired) as exc:
            require_ai_egress("probe")
    assert exc.value.reason == "no AI consent"


@pytest.mark.no_ai_scope
def test_egress_in_a_consenting_scope_passes_and_scope_restores():
    with ai_consent_scope(GRANTED) as allowed:
        assert allowed is True
        require_ai_egress("probe")
        # A nested non-consenting scope wins while it is open…
        with ai_consent_scope(DECLINED):
            with pytest.raises(AiConsentRequired):
                require_ai_egress("probe")
        # …and the outer decision is back afterwards.
        require_ai_egress("probe")
    with pytest.raises(AiConsentRequired):
        require_ai_egress("probe")


@pytest.mark.no_ai_scope
def test_operator_scope_allows_and_unscoped_optional_step_warns(caplog):
    assert ai_egress_allowed("optional-probe") is False
    assert "optional-probe" in caplog.text
    with operator_ai_scope("probe"):
        require_ai_egress("probe")
        assert ai_egress_allowed("probe") is True


@pytest.mark.no_ai_scope
def test_scope_follows_work_into_asyncio_run():
    """The import task runs the URL extractor under `asyncio.run`."""

    async def inner():
        return ai_egress_allowed("probe")

    with ai_consent_scope(GRANTED):
        assert asyncio.run(inner()) is True
    with ai_consent_scope(DECLINED):
        assert asyncio.run(inner()) is False


# ---------------------------------------------------------------------------
# Every utils egress refuses without consent — and never touches the client
# ---------------------------------------------------------------------------


def _client():
    """A provider client double that records every call."""
    return MagicMock(name="openai_client")


@pytest.mark.no_ai_scope
@pytest.mark.parametrize("scope_user", [None, DECLINED], ids=["unscoped", "declined"])
def test_extractor_egresses_refuse_without_consent(scope_user):
    from utils.services.recipe_extractors.ai_extractor import AIExtractor
    from utils.services.recipe_extractors.ingredient_parse import parse_ingredient_strings
    from utils.services.recipe_extractors.text_extractor import extract_recipe_from_text
    from utils.services.recipe_extractors.vision_extractor import extract_recipe_from_image

    client = _client()
    calls = [
        lambda: AIExtractor(client).extract("<html>" + "recipe text " * 50 + "</html>"),
        lambda: extract_recipe_from_text("2 cups flour, 1 egg. Mix and bake.", client),
        lambda: extract_recipe_from_image(b"\x89PNG fake", openai_client=client),
        lambda: parse_ingredient_strings(["1 clove garlic"], client),
    ]

    def run_all():
        for call in calls:
            with pytest.raises(AiConsentRequired):
                call()

    if scope_user is None:
        run_all()
    else:
        with ai_consent_scope(scope_user):
            run_all()

    assert client.mock_calls == []


@pytest.mark.no_ai_scope
@pytest.mark.parametrize("scope_user", [None, DECLINED], ids=["unscoped", "declined"])
def test_transcription_refuses_without_consent(tmp_path, scope_user):
    from utils.services.recipe_extractors.audio_extractor import transcribe_audio

    audio = tmp_path / "clip.m4a"
    audio.write_bytes(b"not really audio")
    with patch("openai.OpenAI") as sdk:
        with ai_consent_scope(scope_user):
            with pytest.raises(AiConsentRequired):
                transcribe_audio(str(audio))
    sdk.assert_not_called()


@pytest.mark.no_ai_scope
def test_pdf_boundary_detection_falls_back_to_one_recipe_without_consent():
    from utils.services.recipe_extractors.pdf_extractor import detect_recipe_boundaries

    long_text = "Ingredients: flour, sugar. Bake at 350. " * 200
    with patch("openai.OpenAI") as sdk:
        with ai_consent_scope(DECLINED):
            chunks = detect_recipe_boundaries(long_text)
    sdk.assert_not_called()
    assert chunks == [{"title": "Recipe", "text": long_text}]

    # Consent present: unchanged behaviour, the boundary call is made.
    sdk_client = MagicMock()
    sdk_client.chat.completions.create.return_value = SimpleNamespace(
        choices=[SimpleNamespace(message=SimpleNamespace(content=json.dumps(
            {"recipes": [{"title": "A", "text": "a"}, {"title": "B", "text": "b"}]}
        )))]
    )
    with patch("openai.OpenAI", return_value=sdk_client):
        with ai_consent_scope(GRANTED):
            chunks = detect_recipe_boundaries(long_text)
    sdk_client.chat.completions.create.assert_called_once()
    assert [c["title"] for c in chunks] == ["A", "B"]


# ---------------------------------------------------------------------------
# The URL extractor registry: JSON-LD works without AI; nothing else does
# ---------------------------------------------------------------------------


def _jsonld_page(ingredients):
    data = {
        "@context": "https://schema.org",
        "@type": "Recipe",
        "name": "Garlic Toast",
        "recipeIngredient": ingredients,
        "recipeInstructions": "Toast it.",
    }
    return (
        '<html><head><script type="application/ld+json">'
        f"{json.dumps(data)}</script></head><body></body></html>"
    )


_PLAIN_PAGE = "<html><body><p>" + ("Grandma's soup: carrots and broth. " * 20) + "</p></body></html>"


@pytest.fixture
def fresh_registry(monkeypatch):
    monkeypatch.setattr("utils.services.recipe_extractors._default_registry", None)
    monkeypatch.setattr(
        "utils.services.recipe_extractors.log_ingredient_field_coverage", lambda **_: None
    )
    yield
    monkeypatch.setattr("utils.services.recipe_extractors._default_registry", None)


@pytest.mark.no_ai_scope
def test_json_ld_page_imports_without_consent_and_skips_the_parse_pass(fresh_registry):
    from utils.services.recipe_extractors import extract_recipe_from_html

    client = _client()
    with ai_consent_scope(DECLINED):
        result = extract_recipe_from_html(
            _jsonld_page(["1 clove garlic", "2 slices bread"]), url="https://x.test/r",
            openai_client=client,
        )
    assert result.success
    assert [i.text for i in result.recipe.ingredients] == ["1 clove garlic", "2 slices bread"]
    # Text-only rows: the parse pass that would have structured them did not run.
    assert all(i.quantity is None and i.name is None for i in result.recipe.ingredients)
    assert client.mock_calls == []


@pytest.mark.no_ai_scope
def test_page_without_structured_data_needs_consent(fresh_registry):
    from utils.services.recipe_extractors import extract_recipe_from_html

    client = _client()
    with ai_consent_scope(DECLINED):
        result = extract_recipe_from_html(_PLAIN_PAGE, url="https://x.test/p", openai_client=client)
    assert result.success is False
    assert result.error_code == AI_CONSENT_REQUIRED_CODE
    assert client.mock_calls == []


@pytest.mark.no_ai_scope
def test_json_ld_parse_pass_runs_with_consent(fresh_registry):
    """Consent present: unchanged behaviour — the parse pass calls the model."""
    from utils.services.recipe_extractors import extract_recipe_from_html

    client = _client()
    client.chat.completions.create.return_value = SimpleNamespace(
        choices=[SimpleNamespace(message=SimpleNamespace(content=json.dumps({"ingredients": [
            {"quantity": 1, "unit": "clove", "name": "garlic", "notes": None},
        ]})))],
        usage=SimpleNamespace(total_tokens=10),
    )
    with ai_consent_scope(GRANTED):
        result = extract_recipe_from_html(
            _jsonld_page(["1 clove garlic"]), url="https://x.test/r", openai_client=client
        )
    client.chat.completions.create.assert_called_once()
    assert result.recipe.ingredients[0].name == "garlic"


# ---------------------------------------------------------------------------
# ExtractRecipeTask: consent is the job owner's, read at execution time
# ---------------------------------------------------------------------------


class _TaskDb:
    """The slice of the task database handle `_extract_single_item` uses."""

    def __init__(self, item, owner):
        self.item = item
        self.owner = owner
        self.job = SimpleNamespace(
            id=item.import_job_id,
            user_id=owner.id if owner is not None else uuid.uuid4(),
            total_items=1, processed_items=0, failed_items=0, succeeded_items=0,
            pending_review_items=0, status="processing", total_ai_cost_cents=0,
            recipe_book_id=uuid.uuid4(),
        )
        self.db = MagicMock()
        self.db.scalars.return_value.all.return_value = [item]
        self.db.query.return_value.filter.return_value.group_by.return_value.all.return_value = [
            ("failed", 1)
        ]

    def find_by(self, model, **_):
        if model is ImportItem:
            return self.item
        if model is ImportJob:
            return self.job
        if model is User:
            return self.owner
        return None

    def create(self, row):
        return row


def _item(source_type, **kw):
    item = ImportItem(
        import_job_id=uuid.uuid4(), source_type=source_type, status="pending",
        ai_cost_cents=0, retry_count=0, raw_data=kw.pop("raw_data", {}), **kw,
    )
    item.id = uuid.uuid4()
    item.parsed_recipe = None
    item.last_successful_stage = None
    return item


def _extract(item, owner):
    from utils.tasks.import_tasks.extract_recipe_task import ExtractRecipeTask

    task = ExtractRecipeTask()
    task.database = _TaskDb(item, owner)
    aws = SimpleNamespace(read_object=MagicMock(return_value=b"\xff\xd8bytes"))
    with patch.object(task, "_aws_service", return_value=aws), \
         patch("utils.tasks.import_tasks.extract_recipe_task.log_stage_transition"), \
         patch("utils.services.import_notifications.notify_import_failed"):
        task._extract_single_item(str(item.id))
    return aws


AI_ONLY_ITEMS = [
    ("photo", {"raw_data": {"text": "2 cups flour, 1 egg, mix and bake at 350F"}}),
    ("image", {"s3_key": "imports/u/photo.jpg"}),
    ("video", {"source_url": "https://www.tiktok.com/@chef/video/123"}),
]


@pytest.mark.no_ai_scope
@pytest.mark.parametrize("owner", [NOT_ASKED, DECLINED, WITHDRAWN, None],
                         ids=["not-asked", "declined", "withdrawn", "owner-gone"])
@pytest.mark.parametrize(("source_type", "kw"), AI_ONLY_ITEMS, ids=[s for s, _ in AI_ONLY_ITEMS])
def test_ai_only_import_items_fail_closed_without_consent(source_type, kw, owner):
    item = _item(source_type, **kw)
    with patch("openai.OpenAI") as sdk, \
         patch("utils.services.recipe_extractors.video_extractor.VideoMetadataExtractor") as yt:
        aws = _extract(item, owner)
    sdk.assert_not_called()
    yt.assert_not_called()
    aws.read_object.assert_not_called()  # the photo's bytes are not even read
    assert item.status == "failed"
    assert item.error_code == AI_CONSENT_REQUIRED_CODE


@pytest.mark.no_ai_scope
def test_withdrawal_stops_an_item_queued_while_consented():
    owner = _user()
    item = _item("photo", raw_data={"text": "2 cups flour, 1 egg, mix and bake at 350F"})
    # Queued while consented; the user withdraws before the worker runs it.
    owner.ai_consent_status = AI_CONSENT_WITHDRAWN
    with patch("openai.OpenAI") as sdk:
        _extract(item, owner)
    sdk.assert_not_called()
    assert item.error_code == AI_CONSENT_REQUIRED_CODE


@pytest.mark.no_ai_scope
def test_photo_item_with_consent_reaches_the_model_inside_the_task_scope():
    """Consent present: unchanged behaviour. No test scope here, so the call
    only succeeds if the task opened the owner's scope itself."""
    client = MagicMock()
    client.chat.completions.create.return_value = SimpleNamespace(
        choices=[SimpleNamespace(message=SimpleNamespace(content=json.dumps({
            "name": "Pancakes", "ingredients": [{"text": "2 cups flour"}], "instructions": "Mix.",
        })))],
        usage=SimpleNamespace(total_tokens=100),
    )
    item = _item("photo", raw_data={"text": "Pancakes: 2 cups flour, 1 egg. Mix and fry."})
    with patch("openai.OpenAI", return_value=client):
        _extract(item, _user())
    client.chat.completions.create.assert_called_once()
    assert item.status == "awaiting_review"
    assert item.parsed_recipe["name"] == "Pancakes"


@pytest.mark.no_ai_scope
@pytest.mark.parametrize(("owner", "parse_pass_calls"), [(DECLINED, 0), (GRANTED, 1)],
                         ids=["declined", "granted"])
def test_web_url_item_imports_either_way_and_only_the_consenting_one_uses_ai(
    fresh_registry, owner, parse_pass_calls
):
    client = MagicMock()
    client.chat.completions.create.return_value = SimpleNamespace(
        choices=[SimpleNamespace(message=SimpleNamespace(content=json.dumps({"ingredients": [
            {"quantity": 1, "unit": "clove", "name": "garlic", "notes": None},
        ]})))],
        usage=SimpleNamespace(total_tokens=10),
    )

    async def fake_fetch(url, timeout=30.0):
        return _jsonld_page(["1 clove garlic"])

    item = _item("url", source_url="https://recipes.example/garlic-toast")
    with patch("openai.OpenAI", return_value=client), \
         patch("utils.services.recipe_extractors.fetch_url_content", fake_fetch):
        _extract(item, owner)
    assert item.status == "awaiting_review"
    assert item.parsed_recipe["name"] == "Garlic Toast"
    assert client.chat.completions.create.call_count == parse_pass_calls


# ---------------------------------------------------------------------------
# ParseSourceTask: transcription and PDF splitting
# ---------------------------------------------------------------------------


def _parse(job_source_type, owner, file_bytes=b"bytes", item_kw=None):
    from utils.tasks.import_tasks.parse_source_task import ParseSourceTask

    job = SimpleNamespace(
        id=uuid.uuid4(), source_type=job_source_type,
        user_id=owner.id if owner is not None else uuid.uuid4(),
        total_items=1, total_ai_cost_cents=0, status="pending", started_at=None,
    )
    seed = _item(job_source_type, s3_key=f"imports/{job.user_id}/f",
                 raw_data={"original_filename": "f.m4a"}, **(item_kw or {}))
    seed.import_job_id = job.id
    db = MagicMock()
    db.find_by.side_effect = lambda model, **_: {ImportJob: job, User: owner}.get(model)
    db.db.query.return_value.filter.return_value.all.return_value = [seed]
    task = ParseSourceTask()
    task.database = db
    aws = SimpleNamespace(read_object=MagicMock(return_value=file_bytes))
    with patch.object(task, "_aws_service", return_value=aws), \
         patch.object(task, "_dispatch_extraction_tasks") as dispatch:
        task.execute(str(job.id))
    return job, seed, aws, dispatch


@pytest.mark.no_ai_scope
@pytest.mark.parametrize("source_type", ["audio", "video_file"])
@pytest.mark.parametrize("owner", [NOT_ASKED, DECLINED, None], ids=["not-asked", "declined", "owner-gone"])
def test_audio_and_video_are_not_transcribed_without_consent(source_type, owner):
    with patch("openai.OpenAI") as sdk:
        job, seed, aws, _ = _parse(source_type, owner)
    sdk.assert_not_called()
    aws.read_object.assert_not_called()
    assert seed.status == "failed"
    assert seed.error_code == AI_CONSENT_REQUIRED_CODE
    assert job.status == "failed"


@pytest.mark.no_ai_scope
def test_audio_is_transcribed_with_consent_inside_the_task_scope():
    client = MagicMock()
    client.audio.transcriptions.create.return_value = SimpleNamespace(text="two cups flour")
    with patch("openai.OpenAI", return_value=client):
        _, seed, aws, dispatch = _parse("audio", _user())
    client.audio.transcriptions.create.assert_called_once()
    assert seed.raw_data["text"] == "two cups flour"
    dispatch.assert_called_once()


@pytest.mark.no_ai_scope
def test_long_text_pdf_imports_as_one_item_without_consent():
    long_text = "Ingredients: flour. Bake. " * 300
    with patch("openai.OpenAI") as sdk, \
         patch("utils.services.recipe_extractors.pdf_extractor.classify_pdf",
               return_value=(SimpleNamespace(value="text"), 3)), \
         patch("utils.services.recipe_extractors.pdf_extractor.extract_text_from_pdf",
               return_value=long_text):
        job, seed, _, dispatch = _parse("pdf", DECLINED)
    sdk.assert_not_called()
    assert seed.raw_data["text"] == long_text
    assert job.total_items == 1
    dispatch.assert_called_once()
