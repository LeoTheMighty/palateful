---
hash: ugcrb2
type: dev
created: 2026-12-11T13:00:00-07:00
title: App — Report and Block on other users' surfaces
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: in-progress
owner: /devx (orchestrator-dispatched tab, worktree palateful-worktree-feat-dev-ugcrb1)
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
- 2026-12-16 — claimed (in the PR, not pushed to `main`: a push to
  `main` deploys). Blocked-by ugcrb1 discharged: #154 merged as
  `fe6d53d0` and its routes answer in prod (see ugcrb1's status log).
  Branch `feat/dev-ugcrb2` off `fe6d53d0`.
- phase 2: spec ACs direct (v2 native); 5 ACs; workstream=none;
  red-artifacts=none. Surfaces enumerated from `app/lib` before coding:
  the app has no friend list, friend profile or friend-request screen
  (`friend_request` pushes route to `/profile`, which shows neither), so
  two of the AC's named surfaces do not exist; a shared book's member
  list was owner-only (`recipe_book_detail_screen.dart`).
- phase 3: implemented. `app/lib/features/safety/` (service, report sheet,
  Report/Block menu + block confirmation, Blocked users screen + provider);
  `UserBlocked`/`UserUnblocked` bus events; entry points on search (people
  and public recipes), received invitations, invite-link preview, book and
  calendar member lists, recipe detail (book owned by someone else), and
  Profile → Blocked users (`/profile/blocked-users`). The Members icon on a
  shared book is now shown to every member (it was owner-only — non-owners
  had no way to reach another member). Report does not reuse
  `FeedbackSheet`: its offline-queue fallback can lose a message silently
  (`feedback_cache_service.dart:38`), so reports post directly and fail
  loudly. Neither open INTERVIEW question (shared-space pushes, block rate
  limit) is forced by this UI: the copy says shared spaces stay shared and a
  429 says "daily limit reached".
- phase 4: single-pass adversarial review (this session cannot start
  subagents, so not the 3-agent shape a ~2.5k-line diff calls for);
  6 findings (2 HIGH, 2 MED, 2 LOW), all fixed — HIGH: a block/report
  failure after its row unmounted showed nothing (`ScaffoldMessenger.maybeOf`
  from the messenger's own context finds no ancestor; fixed with an
  optional `messenger:` on `showMutationFailureSnackbar`); HIGH: the
  invitations row overflowed 99px at 320pt (buttons now `Wrap`); MED:
  recipe detail read `recipeBooksProvider` without anyone watching it for
  a viewer, so Report never showed (now watched in build); MED: calendar
  "self" came from a role heuristic that picks the first editor (now the
  profile id); LOW: redundant details trimming in the service hid the
  sheet's (removed); LOW: the fake client hid the wire format (wire test
  through the real `ApiClient` added). Mutation sweep: 39 mutations, one
  check deleted at a time, all RED against the new tests (first sweep
  missed 2 — the two LOWs above).
- phase 5: local gates — `flutter test` 1928 passed (exit 0);
  `flutter analyze` 165 issues on branch and on `main` (`fe6d53d0`), none
  new; `flutter build web --release` ok; `no-silent-catch-check`,
  `copy-grep-guard` (allowlist line renumbered 887→896 for the new Profile
  tile), `no-direct-get-recipe-books-check`, `no-direct-pantry-mutation-check`
  all pass. Not run on a device (local simulator build broken).
- 2026-12-16: merged origin/main (`bad939de`, #152 + #160) at `da1b5f22`.
  One conflict, `tools/copy-grep-allowlist.txt`: main had the profile
  "Why we're free" entry at 878, this branch at 896. Recomputed on the merged
  tree: line 887 (#152 removed 9 lines above it, ugcrb2 added 9).
  `copy-grep-guard` passes with 887 and fails with 878 and with 896.
  Correction to the phase 5 line: the branch had one new analyzer warning
  (an unused `perf_navigator_observer.dart` import in
  `blocked_users_route_test.dart`); 166 issues at `86b123ae` against 165 at
  `e30d477e`. Import removed; the merged tree's issue set now equals
  origin/main's (165). `flutter test` 1939 passed (exit 0);
  `flutter build web --release` ok; silent-catch, no-direct-get-recipe-books,
  no-direct-pantry-mutation, no-cook-chat, terms-version and stale-pointer
  checks pass.
