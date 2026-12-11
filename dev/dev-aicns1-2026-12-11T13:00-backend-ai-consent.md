---
hash: aicns1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Backend — record AI consent and refuse AI work without it
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
branch: feat/dev-aicns1
---

## Goal

Apple 5.1.2(i): "You must clearly disclose where personal data will be shared
with third parties, **including with third-party AI**, and obtain explicit
permission before doing so." Palateful sends user content to OpenAI and
Anthropic in at least these places, with no consent recorded anywhere:

- Chat: `services/api/src/routers/v1/chat_router.py:81` →
  `services/api/src/api/v1/chat/agent_loop.py`.
- Imports: `libraries/utils/utils/services/recipe_extractors/`
  (`ai_extractor.py`, `vision_extractor.py`, `pdf_extractor.py`,
  `text_extractor.py`, `audio_extractor.py` via Whisper).
- Search embeddings: `services/api/src/api/v1/search/generate_recipe_embedding.py`,
  called from `recipe/create_recipe.py` and `recipe/update_recipe.py`, and
  `search/unified_search.py`.

Leo's decision (2026-12-11): **one consent covers every AI feature.**
Declining disables AI-backed imports, chat and smart search. This story is
the server half, which is the half that makes the consent true rather than
decorative. The screen is `aicns2`.

## Acceptance criteria

- [ ] The user record stores consent: when it was granted and which
      disclosure version, or that it was declined or withdrawn. Alembic
      migration through the migrator project, not ad hoc DDL.
- [ ] `GET /v1/users/me` returns the consent state. A new endpoint sets or
      withdraws it, and every change writes an audit row (`service="audit"`,
      the `CLAUDE.md` ops convention).
- [ ] **Without consent, nothing user-derived leaves for an AI provider.**
      Chat endpoints refuse with a typed error the app can render. Import
      paths that need an LLM refuse or fall back to a non-AI extractor;
      **first enumerate which extractors work without an LLM** (e.g.
      structured recipe metadata on a web page) and record the list in the
      PR. Embedding generation is skipped, and search falls back to
      non-vector matching.
- [ ] **Existing users start as "not yet asked"**, not as consented: no
      silent grandfathering. Decide whether AI work queued *before* the
      prompt is answered waits or is skipped, and say so in the PR.
- [ ] Tests for each gate: consent absent → no provider call (assert on the
      client mock); consent present → unchanged behaviour. The api coverage
      pin (100%) holds. Use `tools/api-pytest-targeted.py` for targeted runs.
- [ ] Withdrawal stops new AI work immediately. Whether it deletes past chat
      threads is an explicit decision recorded in the spec.

## Technical notes

- Wrap, don't duplicate: put one predicate next to the user model and call
  it from each AI entry point, rather than re-deriving consent at every call
  site.
- Background tasks (imports, embeddings) run in the worker without a request
  user. They must read consent from the owning user at execution time.
- The privacy policy wording is `pvpol1`; the store label is `aslist`.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` B5 after Leo
  chose "one consent screen covering all AI features".
