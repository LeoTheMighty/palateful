---
hash: aicns1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Backend — record AI consent and refuse AI work without it
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: done
owner: /devx-session_01Dd56uB71qZf1ecTCaQ81CG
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

- [x] The user record stores consent: when it was granted and which
      disclosure version, or that it was declined or withdrawn. Alembic
      migration through the migrator project, not ad hoc DDL.
- [x] `GET /v1/users/me` returns the consent state. A new endpoint sets or
      withdraws it, and every change writes an audit row (`service="audit"`,
      the `CLAUDE.md` ops convention).
- [x] **Without consent, nothing user-derived leaves for an AI provider.**
      Chat endpoints refuse with a typed error the app can render. Import
      paths that need an LLM refuse or fall back to a non-AI extractor;
      **first enumerate which extractors work without an LLM** (e.g.
      structured recipe metadata on a web page) and record the list in the
      PR. Embedding generation is skipped, and search falls back to
      non-vector matching.
- [x] **Existing users start as "not yet asked"**, not as consented: no
      silent grandfathering. Decide whether AI work queued *before* the
      prompt is answered waits or is skipped, and say so in the PR.
- [x] Tests for each gate: consent absent → no provider call (assert on the
      client mock); consent present → unchanged behaviour. The api coverage
      pin (100%) holds. Use `tools/api-pytest-targeted.py` for targeted runs.
- [x] Withdrawal stops new AI work immediately. Whether it deletes past chat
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
- 2026-12-11T13:20 — claimed by /devx in session /devx-session_01Dd56uB71qZf1ecTCaQ81CG on branch `feat/dev-aicns1` (worktree `palateful-worktree-feat-dev-aicns1`). `devx devx-helper claim` NOT run: it pushes a claim commit to `origin/main`, and this run is under "open a PR, do not merge" with `main` = production deploy. Claim recorded here, in the PR; `DEV.md` row left for the merge.
- 2026-12-11T13:25 — phase 2: spec ACs direct (v2 native); 6 ACs; workstream=none; red-artifacts=none. Epic locked decision 4 (one consent, all AI features) read, not relitigated.
- 2026-12-11T14:30 — phase 3: provider call paths enumerated from the code, not the spec: 17 user-data paths in `docs/AI_CONSENT.md` § Inventory, 9 of them not named here (MCP `suggest_recipe`, suggestion agent, in-request Whisper + PDF splitting in `StartImport`, worker PDF splitting, the JSON-LD ingredient parse pass, recipe vibes, the MCP surface, `scripts/backfill_vibes.py`). Two layers: `has_ai_consent(user)` (`utils/models/user.py`) at every entry point; `require_ai_egress()` backstop in every provider call (fails closed outside a consent scope). Migration `aiconsent01`; `PUT /v1/users/me/ai-consent`; `GET /v1/users/me` → `ai_consent`; ErrorCodes 320/321.
- 2026-12-11T14:30 — DECISIONS (recorded per AC; detail in `docs/AI_CONSENT.md` § Decisions): (1) existing users = not asked = AI off, no grandfathering; the backend does not wait for the app, so merge `aicns2` right after this. (2) AI work queued before an answer is **skipped, not held**: consent is read at execution time; the item fails `AI_CONSENT_REQUIRED` and Retry re-runs it after a grant. (3) Withdrawal stops the next unit of work, queued work included; **past chat threads are NOT deleted** (sent data can't be recalled by deleting our copy; user can delete threads or the account). (4) Consent is the acting user's; shared-book content reachable through another member's chat is a disclosure item for `pvpol1`. (5) Non-AI extractors: JSON-LD only (ingredients as text lines) plus raw structured rows.
- 2026-12-11T15:40 — phase 4: single-pass adversarial review (the 3-agent shape needs a subagent tool this session does not have) plus mutation testing: 20 deliberate gate removals across utils/agent/api, each run against the new tests. 5 findings (0 HIGH, 3 MED, 2 LOW), ALL fixed in place. Most load-bearing: 3 API tests (create recipe, update recipe, search) passed with their entry gate deleted, because the backstop still blocked egress and the tests only asserted "no SDK call". They now also assert the AI helper is never entered, and each catches its mutation. Others: the chat loop docstring claimed a fresh consent read it does not do (corrected; test renamed); Retry of a consent-failed item re-queued work bound to fail (now a typed 403 for the owner); operator-scope log noise; the file-granular limit of the inventory test documented. Re-review clean.
- 2026-12-11T15:40 — observed, out of scope, NOT filed: text import items (paste, audio/video transcripts, PDF chunks, spreadsheet rows) become "Untitled Recipe" with no ingredients. Reproduced locally through `ExtractRecipeTask` for a consenting owner; it predates this change; prod impact NOT VERIFIED (query in `docs/AI_CONSENT.md`). Surfaced in the PR and the orchestrator report for Leo to triage.
- 2026-12-11T16:45 — phase 5 (local, this worktree, against a throwaway local DB `aicns1_check` migrated to `aiconsent01`, never the shared `test` DB): api full suite with coverage **2952 passed, 100.00% (pin holds)**; 4 failed with `TooManyConnectionsError` / db-health on the shared local Postgres and pass in isolation (28/28). utils 942 passed, 12 failed `No module named 'alembic'` in migration-seed tests this diff does not touch (local venv). agent 51 passed; eval 316 passed. Lint: api/agent/eval/migrator clean; utils 4 pre-existing UP042/UP046 on untouched classes, touched files clean under pinned ruff 0.11.13. Migration upgrade/downgrade/upgrade + `alembic check` clean. Silent-catch and stale-pointer guards pass.
- 2026-12-11T16:45 — phase 7.5: tour skipped (fail-soft): the installed `devx` CLI has no `tour` command.
- 2026-12-11T17:05 — phase 7: PR https://github.com/LeoTheMighty/palateful/pull/153 opened against main (squashed to one commit, rebased on origin/main). NOT merged, per run instructions (merge to main = production deploy); merge order: with or just before `aicns2`.
- 2026-12-11 — merged to `main` as `e8ae8b37` via PR #155. Status flipped here by the orchestrator, not the owning session: `devx devx-helper claim`'s done-step pushes to `origin/main`, which is a production deploy, so every session correctly refused to run it.
