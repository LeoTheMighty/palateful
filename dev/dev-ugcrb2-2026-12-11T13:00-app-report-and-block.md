---
hash: ugcrb2
type: dev
created: 2026-12-11T13:00:00-07:00
title: App — Report and Block on other users' surfaces
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
branch: feat/dev-ugcrb2
---

## Goal

This is the user-facing half of `ugcrb1`. Anywhere you see another person or
their content, there is a reachable **Report** and **Block**. That is what an
App Review tester looks for under 1.2.

## Acceptance criteria

- [ ] Report + Block are reachable from: a friend's profile or friend row, a
      user search result, an incoming friend request, a pending invitation,
      and a shared recipe book's member list. Report is also reachable from a
      recipe shared by someone else.
- [ ] Block asks for confirmation, then removes the person from the current
      list without a refresh (MutationBus convention,
      `app/lib/core/state/README.md`). A "Blocked users" list in Settings
      allows unblocking.
- [ ] Report collects a reason (short fixed list + optional text) and
      confirms it was sent. Failures use `showMutationFailureSnackbar`, not a
      silent catch (`tools/no-silent-catch-check.sh`).
- [ ] Widget tests for each entry point, using `pumpWithMutation` for the
      reactivity cases.
- [ ] No `app/pubspec.yaml` change (ships with `iship1`).

## Technical notes

- **Rebase warning:** shake-to-report (workstream f89791) is mid-flight in
  `app/lib/main.dart` and `app/lib/core/router/app_router.dart`. A new
  Settings route lands in the latter, so expect to rebase.
- The existing feedback sheet (`app/lib/features/profile/widgets/feedback_sheet.dart`)
  is a natural pattern for the report sheet. Reuse it rather than building a
  parallel one.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` §7 #5.
