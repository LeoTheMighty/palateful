---
hash: 78df0d
type: plan
created: 2026-12-11T12:39:27-07:00
title: Account Deletion
status: in-progress
stage: design
entered_at: prd
gate_status:
  prd_validated: true
  design_verified: false
  plan_verified: false
  evals_red: false
outcome:
  status: null
  measure_by: null
workstream: _devx/workstreams/account-deletion
gate_verdicts:
  prd: CONCERNS
---

## Goal

Workstream 'Account Deletion' — PRD stage next. Artifacts live in `_devx/workstreams/account-deletion/`.

## Status log

- 2026-12-11T12:39 — workstream scaffolded by `devx workstream new account-deletion`.
- 2026-12-11T13:05 — prd stage: routed here by `/devx` (free text, multi-surface feature with product decisions → workstream, not execute). `devx gate prd 78df0d` → CONCERNS, advanced: G-1…G-3 are post-release prod outcomes with no runnable `Measure:` (Q-1…Q-3). Research done by this session directly (no subagent tool): FK graph computed from `Base.metadata` (blocking FKs: `cooking_logs.recipe_id`/`pantry_id`, `meal_recipes.recipe_id`, `meal_events.calendar_id`, `meal_recurrence_rules.calendar_id`, `ingredients.submitted_by_id`; owner CASCADE on `shopping_lists`/`calendars`), three user-creating auth paths (`dependencies.py:148,366`, `mcp_server/auth.py:159`), S3 key prefixes, retention beat tasks, privacy.html contradictions confirmed. Auth0 facts from Auth0 docs/community (access tokens survive user deletion; refresh-token revocation eventually consistent). Product decisions D-1…D-7 delegated by the request and recorded in `decisions/2026-12-11-product-decisions.md`. Critique skipped (send-it). Artifacts: `prd/agent.md`, `prd/human.md`, `expectations.md` (E-1…E-9; P0: E-1…E-4, E-6).
