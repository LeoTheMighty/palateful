---
hash: 78df0d
type: plan
created: 2026-12-11T12:39:27-07:00
title: Account Deletion
status: in-progress
stage: executing
entered_at: prd
gate_status:
  prd_validated: true
  design_verified: true
  plan_verified: true
  evals_red: true
  evals_locked: true
  red_eval_ids:
    E-1: services/api/tests/test_account_deletion_reprovision.py
    E-2: services/api/tests/test_account_deletion_endpoint.py
    E-3: services/api/tests/test_account_deletion_endpoint.py
    E-4: services/api/tests/test_account_erasure.py
    E-5: services/api/tests/test_account_erasure.py
    E-6: app/test/features/profile/delete_account_screen_test.dart
    E-7: _devx/workstreams/account-deletion/evals/E-7_privacy_claims.sh
    E-8: services/api/tests/test_account_deletion_endpoint.py
    E-9: services/api/tests/test_account_deletion_reprovision.py
  red_eval_shas:
    services/api/tests/test_account_deletion_reprovision.py: a7f7d899291d8e3361edea30912987fe891924f924f04f3473703dfd5417c7b8
    services/api/tests/test_account_deletion_endpoint.py: f821aaa7874727321286002c5efdcea99bb0d2f4797541b648a3fe1de511fb0a
    services/api/tests/test_account_erasure.py: b2502874f4c52fd3a062298a6f6726e177f51047e6f323c76e0625301f2f1264
    app/test/features/profile/delete_account_screen_test.dart: 6fe9aa8cb2ea8cebda2ed8cd925aed9b70ed6e4d1d34c680306e061b7c319208
    _devx/workstreams/account-deletion/evals/E-7_privacy_claims.sh: f0200b1835b1adc26d085ddfbef01af23087d78e056b87959f4d2292f5669df5
outcome:
  status: null
  measure_by: null
workstream: _devx/workstreams/account-deletion
gate_verdicts:
  prd: CONCERNS
  design: CONCERNS
  plan: PASS
  evals: PASS
---

## Goal

Workstream 'Account Deletion' — PRD stage next. Artifacts live in `_devx/workstreams/account-deletion/`.

## Status log

- 2026-12-11T12:39 — workstream scaffolded by `devx workstream new account-deletion`.
- 2026-12-11T13:05 — prd stage: routed here by `/devx` (free text, multi-surface feature with product decisions → workstream, not execute). `devx gate prd 78df0d` → CONCERNS, advanced: G-1…G-3 are post-release prod outcomes with no runnable `Measure:` (Q-1…Q-3). Research done by this session directly (no subagent tool): FK graph computed from `Base.metadata` (blocking FKs: `cooking_logs.recipe_id`/`pantry_id`, `meal_recipes.recipe_id`, `meal_events.calendar_id`, `meal_recurrence_rules.calendar_id`, `ingredients.submitted_by_id`; owner CASCADE on `shopping_lists`/`calendars`), three user-creating auth paths (`dependencies.py:148,366`, `mcp_server/auth.py:159`), S3 key prefixes, retention beat tasks, privacy.html contradictions confirmed. Auth0 facts from Auth0 docs/community (access tokens survive user deletion; refresh-token revocation eventually consistent). Product decisions D-1…D-7 delegated by the request and recorded in `decisions/2026-12-11-product-decisions.md`. Critique skipped (send-it). Artifacts: `prd/agent.md`, `prd/human.md`, `expectations.md` (E-1…E-9; P0: E-1…E-4, E-6).
- 2026-12-11T13:40 — design stage: `devx gate coverage 78df0d` (design) → CONCERNS, advanced: G-2 partial (store approval also needs Leo's M2M secret, a deployed backend, a release and the Apple-revocation check); hygiene `ungrounded` (no research.md at gate time — written afterwards as `design/research.md`, RQ1–RQ6; the design-mode re-run then refused because the stage had advanced). Coverage table self-judged (no subagent tool): `decisions/2026-12-11-design-coverage-table.json`. Artifacts: `design/agent.md`, `design/human.md`, `design/research.md`.
- 2026-12-11T13:50 — plan stage: 5 phases (guard → erasure → endpoint → app → privacy/docs), serial graph with 4 ∥ 5. `devx gate coverage 78df0d` (plan) → PASS, graph clean. Riskiest phase 2 (erasure is irreversible in prod). Deviation from D-12, recorded in plan Risks: the dispatching request requires ONE PR against main for the whole feature, so phases land as separate commits on `feat/account-deletion`. Critique skipped (send-it; no subagent tool). Artifacts: `plan/agent.md`, `plan/human.md`, `decisions/2026-12-11-plan-coverage-table.json`.
- 2026-12-11T14:40 — revise: writing E-4's fixture against the real schema found three facts the design had wrong or missing — `ck_cooking_logs_target` forbids nulling a cooking log's recipe/meal (so those logs are deleted, and the `meal_id SET NULL` cascade is itself blocking), `uq_calendar_users_one_owner_active` allows one active owner, and the existing calendar transfer leaves `calendars.owner_id` on the creator. PRD FR-4 + design Erasure 2–3 + research RQ2 corrected; `devx revise 78df0d --touched prd`; Gate 1 CONCERNS (Q-1…Q-3 unchanged), Gate 2 CONCERNS (G-2 partial), Gate 3 PASS.
- 2026-12-11T14:40 — RED stage: `devx gate evals 78df0d` → PASS, 9 of 9 expectations RED for the right reason (0 deferred): E-1 users re-provisioned on all 3 paths incl. the commit-at-lookup interleaving (controls pass); E-9 no tombstone table; E-2/E-3/E-8 and E-4/E-5 modules missing (household seed builds cleanly first); E-6 the real `appRouter` renders Profile with no "Delete account" (harness asserts Profile rendered, so a render failure cannot pass as RED); E-7 3 phrases missing + 2 contradictions present. Real-DB evals use a throwaway Postgres (`services/api/tests/account_deletion_harness.py`), local run against the compose `db` service. Found while writing E-1: the sync `get_current_user` cannot provision ANY new user (`_ensure_default_calendar` commits inside `begin_nested()`) — pre-existing, filed as debug-syncprov1 in phase 5; E-9 therefore covers async + MCP. api RED files registered in `tools/red-artifacts.txt` (each GREEN commit removes its entry). Emitted adl101…adl105 + DEV.md section (inserted before rotation-self-heal, not EOF) + todo pointers. `devx plan-helper validate-emit account-deletion`: 5 `branch-mismatch` errors, deliberate — every spec records the real branch `feat/account-deletion`, not `feat/dev-adlNNN`, because the request mandates one PR. Retro story not emitted (`emit-retro-story` refuses in a linked worktree).
