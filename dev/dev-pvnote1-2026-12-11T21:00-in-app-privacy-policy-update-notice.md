---
hash: pvnote1
type: dev
created: 2026-12-11T21:00:00-07:00
title: The app tells people when the privacy policy changes materially
from: dev/dev-pvpol1-2026-12-11T13:00-privacy-policy-v1-1.md
status: in-progress
owner: claude-session-01Dd56u9ThUR7CERxkFhTcJ6
branch: feat/dev-pvnote1
---

## Goal

Privacy policy v1.1 §9 (PR #158) promises: "When we make a material change
— collecting a new kind of data, sharing it with a new company, or using it
in a new way — the app tells you the next time you open it, with a link to
this page." Leo chose an in-app notice over email on 2026-12-11. Palateful's
servers cannot send email (no sending code anywhere;
`docs/PRIVACY_POLICY_CLAIMS.md` row 2.14). Nothing in the app does this
today. This story builds it, and v1.1 itself is its first use: people on
v1.0 who update the app see it once.

## Acceptance criteria

- [x] One policy version the app knows about (for example
      `kPrivacyPolicyVersion = '1.1'`), and a CI check that it equals the
      `Version X.Y` on `app/web/privacy.html`. A check that cannot fail is
      not one: ship its negative control.
- [x] A signed-in user who has not yet been told about the current version
      sees, once, a non-blocking notice: "We updated our Privacy Policy",
      the "What changed in X.Y" points in one or two lines, and a link that
      opens `https://palateful.app/privacy`. Dismissing it, or opening the
      link, records that they were told.
- [x] Where "told" is recorded is decided and written down. Recommended:
      server-side on the user (e.g. `privacy_policy_version_notified`), so
      it holds across devices and is evidence of notice; a device-only flag
      is the fallback. A brand-new account is recorded as told about the
      current version at creation, without the notice.
- [x] It does not stack with the AI-consent prompt (aicns2,
      `resolveAuthRedirect`): if both are due, consent goes first and the
      notice shows after it.
- [x] Widget tests: shown once per version; not shown to a new account;
      shown again after a version bump; the link target. If server-side, API
      tests at the 100% coverage pin.
- [x] `docs/PRIVACY_POLICY_CLAIMS.md` row for §9 moves from **promise** to
      **code**, citing this.

## Technical notes

- A UI change. It reaches nobody until a mobile release carries it, so
  `iship1` must include it (CLAUDE.md "A UI change is not shipped until it
  is on a phone"). Pvpol1's v1.1 must not go live before the release that
  ships this, or §9 is untrue on day one.
- Web gets the same notice; it costs nothing extra there.
- Rebase warning: `app_router.dart` is shared with aicns2 and shake-to-report.

## Status log

- 2026-12-11T21:00 — filed by pvpol1 from Leo's §9 decision ("In-app notice", AskUserQuestion 2026-12-11).
- 2026-12-11T22:05 — phase 1: claimed in-branch (feat/dev-pvnote1, based on feat/dev-pvpol1 for privacy.html v1.1); the claim rides in the PR, not on main (orchestrator: no push to main). Alembic head on origin/main at claim: aiconsent01; userblocks01 (#154) and deletedids01 (#152) both open and both pointing at it.
- 2026-12-11T22:15 — phase 2: spec ACs direct (v2 native); 6 ACs; workstream=none; red-artifacts=none. Design decided: "told" is recorded server-side on the user (`privacy_policy_version_notified`, `privacy_policy_notified_at`; migration `pvnotice01`), new accounts stamped at creation by the model's column defaults, existing rows NULL → told once; the notice is a banner in the bottom-nav shell, not a redirect; consent-first comes from aicns2's redirect plus the pure rule. Written down in docs/PRIVACY_POLICY_NOTICE.md.
- 2026-12-11T23:40 — phase 3: implemented. Server: `PRIVACY_POLICY_VERSION`, `privacy_policy_needs_notice`, two columns + defaults (utils/models/user.py), ErrorCode 322, `/me.privacy_policy`, `PUT /v1/users/me/privacy-policy-notice` (409 on another version, audit row, idempotent), migration pvnotice01 ← aiconsent01. App: core/privacy_policy (version, copy, state, pure rule), `PrivacyPolicyNoticeHost` mounted in both shell layouts, AuthService/ApiClient/main.dart wiring (3 lines in main). CI: tools/privacy-policy-version-check.py + --self-test (8 cases incl. the disagreeing fixture, output printed) wired into the lint job. Docs: PRIVACY_POLICY_NOTICE.md; CLAIMS 9.2 promise → code (PN). Tests: 12 once/stacking/negative-control widget tests, 4 real-router shell tests (both layouts), 12 core tests, 10 API tests, 11 utils tests.
- 2026-12-12T00:20 — phase 4: single-pass adversarial review of the full diff (28 files); 6 findings (0 HIGH, 3 MED, 3 LOW); ALL fixed in-place — MED: a throwing `launchUrl` in "Read the policy" escaped the button callback and skipped the record (now reported and the PUT still runs; test added); MED: `ScaffoldWithBottomNav` widget tests boot the shell with no `AuthService` registered and the host threw a red error box (first full-suite run: 2 red in `test/widget_test.dart`) — host now tolerates a missing `AuthService` and shows only its child; MED: the banner rode on top of the keyboard on the Search tab — hidden while `View.of(context).viewInsets.bottom > 0`, via a `WidgetsBindingObserver` because the Scaffold strips the inset from its body's MediaQuery (test added); LOW: the show rule lived twice (AuthService getter + host) — host now reads `AuthService.privacyPolicyNoticeDue`; LOW: the link target was asserted only through the fake — pinned to `https://palateful.app/privacy`; LOW: CLAIMS cite line number. Mutation checks (restored from the index): static "device flag" in the host → 6 widget tests red incl. the negative control; consent check dropped from the pure rule → the core "consent goes first" test red (the once-test stays green because the router layer still holds — each layer is asserted alone). Server mutation (scratch copy of the package on PYTHONPATH, tree untouched): the older-version branch dropped from `privacy_policy_needs_notice` → 1 utils test and 1 API test red. Re-review of the changed hunks clean. `flutter analyze` 165 findings before and after, none in a touched file; `no-silent-catch-check` exit 0.
- 2026-12-12T00:50 — phase 5/6: local gates green on the merged tree — flutter test whole suite 1908 passed (pre-merge; re-running post-merge), analyze 165 before/after, no-silent-catch 0, copy-grep OK, stale-pointer 0, version check OK + self-test 8/8, api full suite 2966 passed at 100.00% coverage (pre-merge), utils suite green. Pre-push head check found `userblocks01` (#154) merged mid-run: `origin/main` merged in (DEV.md conflict → main's flips kept), `pvnotice01.down_revision` re-pointed `aiconsent01` → `userblocks01`, chain re-verified from an empty scratch DB. `deletedids01` (#152) still points at `aiconsent01` — whichever of #152 and this merges second re-points.
- 2026-12-12T01:05 — phase 7: pushed feat/dev-pvnote1 (6147aff6); PR https://github.com/LeoTheMighty/palateful/pull/161 against main, hold in the body (Leo merges). Post-merge flutter test whole suite: 1908 passed, exit 0. Remote CI: devx-ci + CI & Deploy running at push. Expected red on this PR, not mine to clear: the lint job's stweb1 static check fails on unsigned TODO( markers in app/web/terms.html (7), privacy.html (2), delete-account.html (1) that this branch inherits from feat/dev-pvpol1 (PR #158, awaiting Leo's sign-off); origin/main has none.
- 2026-12-12T01:55 — phase 7: CI at 01c83fa6 — devx-ci success (run 48913026553); CI & Deploy (run 48913026611): test, flutter-test, check-models, android-build, ios-version-train, terraform all success; lint failure on one step only, the stweb1 static page check (11 unsigned TODO( markers inherited from feat/dev-pvpol1 — Leo signs those pages in #158). Both pvnote1 steps ran and passed in that job (moved ahead of the stweb1 step after the first run skipped them). Post-merge api full suite: 3014 passed at 100.00% coverage. Phase 8: not merged by instruction — hold in the PR body, Leo merges.
- 2026-12-16 sync: merged `origin/feat/dev-pvpol1` at `a38f717b` (pvpol1 had merged `origin/main` `fe6d53d0`) → `efbd6b09`; one DEV.md conflict, resolved with pvpol1's rows and this row kept in-progress. Re-ran after the merge: version check OK (1.1 in all four sources) + self-test 8/8; stale-pointer 0; copy-grep OK; no-silent-catch OK; `alembic heads` one head (`pvnotice01` → `userblocks01`); privacy_policy + shell tests 17 passed. Not rebased: this branch carries stweb1's pre-rebase head `0056514c`, left as is.
- 2026-12-16T12:00 sync: merged `origin/main` at `bad939de` (#162 Terms guard, #160, #152 account deletion) → `77e18321`. Two conflicts, both resolved as the union: `DEV.md` iship1 row and the iship1 spec's Blocked-by keep `pvnote1` and gain `deployord1` (#152's record that the API rolls before its migration applies); both status-log lines kept in date order. #152 landed first, so `pvnotice01.down_revision` re-pointed `userblocks01` → `deletedids01` (`fdabb19f`); chain verified from an empty scratch DB: one head, `alembic check` clean, downgrade one and re-upgrade run. On the merged tree: flutter test 1919 passed; analyze 165 before/after; api full suite 3067 passed at 100.00%; utils 983 passed; privacy version check OK + self-test 8/8; terms guard OK (1.0/unreleased, page now present on this branch) + self-test 11/11; stale-pointer 0; copy-grep OK; no-silent-catch OK. Not rebased. Next sync due when #158 moves (this branch carries pvpol1 at a38f717b).
- 2026-12-18 — synced by the policy-pages session (orchestrator's assignment). Merged `feat/dev-pvpol1` twice, no rewrite: `8e842721` (70392206: main through #172, #147's filled Terms, the #160 holds discharged) and `735c8a2e` (4d1f8216: main through #173, copy-grep allowlist keyed by content). DEV.md: pvpol1's rows, this story's own row kept. `pvnotice01` still follows `deletedids01`; the revision graph has one head (68 revisions; main added none since `bad939de`). deps1 (#172) moved every import of `package:flutter/material.dart` to `material_ui`, but this branch's three new files still used the old library, so a MaterialApp from one library and an AppBar from the other could not see each other's MaterialLocalizations. Locally, with ~/flutter-sdks/3.50.3: 3 failures (`privacy_notice_in_shell_test` phone + wide, `privacy_policy_notice_once_test` "does not stack with the AI-consent prompt"). Control: main's ai_consent tests passed, 45/45. Fixed with deps1's own `dart fix --apply --code=migrate_design_widgets` (one import line per file): 129/129 across test/features/ai_consent, test/core/router, test/features/privacy_policy, test/core/privacy_policy and test/shared; analyze 0 material.dart deprecations. Page checks: `web-pages-check.py static` the same 7 holds as #158; privacy-policy-version check and its self-test, copy-grep guard and self-test, terms-version check, stale-pointer and E-7 all exit 0.
