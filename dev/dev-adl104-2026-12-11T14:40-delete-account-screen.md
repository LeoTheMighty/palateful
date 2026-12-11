---
hash: adl104
type: dev
created: 2026-12-11T14:40:00-07:00
title: In-app delete-account flow
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
workstream: _devx/workstreams/account-deletion
phase: 4
status: in-progress
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/account-deletion
blocked_by: [adl103]
---

## Goal

Profile → Account → Delete account opens `/profile/delete-account`: what is deleted / stays / is kept, typed `DELETE`, single in-flight request, success signs out to login, failures keep the user signed in.

## Acceptance criteria

- [ ] E-6: `flutter test test/features/profile/delete_account_screen_test.dart` from `app/` passes.
- [ ] `flutter analyze --no-fatal-warnings --no-fatal-infos` has no errors; full `flutter test` green.
- [ ] Diff in `profile_screen.dart` and `app_router.dart` limited to the Account section, `_logout`'s body, one import and one `GoRoute` (shared with shake-to-report). No `pubspec.yaml` version bump; nothing under `app/android/` or `app/ios/`.

## Technical notes

- PRD `_devx/workstreams/account-deletion/prd/agent.md`, design `_devx/workstreams/account-deletion/design/agent.md`, plan `_devx/workstreams/account-deletion/plan/agent.md` (this phase's section is the file and task list); decisions D-1…D-7 in `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`.
- RED artifacts are Gate-4 locked: make the code pass them; a genuinely wrong eval is `devx revise`, not an edit.
- All five phases land as separate commits on `feat/account-deletion` in ONE PR against `main` (the dispatching request requires a single PR, not merged — plan Risks).

## Status log

- 2026-12-11T14:40 — emitted by `/devx-plan` RED stage for workstream 78df0d (plan phase 4). Gate 4: PASS. Claimed by the same session; implemented on `feat/account-deletion`.
