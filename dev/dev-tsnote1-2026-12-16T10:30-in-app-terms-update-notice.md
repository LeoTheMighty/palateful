---
hash: tsnote1
type: dev
created: 2026-12-16T10:30:00-07:00
title: The app tells people when the Terms of Use change materially
from: dev/dev-stweb1-2026-12-11T13:00-support-and-terms-pages.md
status: ready
owner: null
branch: feat/dev-tsnote1
---

## Goal

`app/web/terms.html` §9 (stweb1, PR #147) promises: "When we make a
material change, the app tells you the next time you open it, with a link
to this page." Nothing in the app does this. The notice that exists
(pvnote1, PR #161) fires on a privacy-policy version change only; it knows
nothing about the Terms.

Leo decided on 2026-12-16, asked by stweb1: make the promise now, at Terms
v1.0, and build the mechanism before the Terms first change. Nothing is due
at v1.0 — nobody has accepted an earlier version, so there is nothing to
announce. The debt falls due the first time `terms.html`'s version or
effective date moves.

Until then the precondition is mechanical, not a note:
`tools/terms-version-check.py` (lint job, every PR) fails when the page's
version or effective date, header or footer, differs from
`tools/terms-notice-pin.txt` (v1.0, unreleased). Its `--self-test` drives
it red on scratch copies first, so the green step is one that could have
been red. The day someone edits the Terms without this story, CI stops
them and names this file.

## Acceptance criteria

- [ ] One Terms version the app knows about (`kTermsVersion`, next to
      `kPrivacyPolicyVersion` in `app/lib/core/`) and one on the server
      (`TERMS_VERSION`, next to `PRIVACY_POLICY_VERSION` in
      `libraries/utils/utils/models/user.py`). `tools/terms-version-check.py`
      reads those two constants instead of the pin, exactly as
      `tools/privacy-policy-version-check.py` reads its constants; this story
      deletes `tools/terms-notice-pin.txt`. The self-test keeps its negative
      control — page moved, constants not → exit 1, output printed — and CI
      keeps running it before the check.
- [ ] "Told" is recorded server-side on the user, mirroring pvnote1
      (`terms_version_notified`, `terms_notified_at`; migration; the model's
      column defaults stamp a brand-new account at creation so it never sees
      the notice; existing rows are NULL and are told once). `GET /v1/users/me`
      carries a `terms` block with `needs_notice`;
      `PUT /v1/users/me/terms-notice` records it, refuses any other version
      with a 409 and a new `ErrorCode`, writes an audit row, and is
      idempotent. No device flag: a lost write is shown again (negative
      control test, as pvnote1's). Point `down_revision` at the head of
      `main` at push and say what it was.
- [ ] A signed-in user who has not been told about the current Terms
      version sees, once, a non-blocking notice: "We updated our Terms of
      Use", what changed in one or two lines, and a link that opens
      `https://palateful.app/terms`. Dismissing it, or opening the link,
      records that they were told. Reuse `PrivacyPolicyNoticeHost` rather
      than mounting a second banner: one host, one document at a time.
- [ ] Ordering is decided and written down in `docs/PRIVACY_POLICY_NOTICE.md`
      (extend it; do not start a second design doc): AI consent first
      (aicns2), then the privacy notice, then the Terms notice — never two
      banners at once. If a release changes both documents, decide whether
      that is one banner with two links or two banners in sequence, and
      test the choice.
- [ ] Widget tests mirroring pvnote1's: told once across three cold starts
      for each action; a new account never; an older recorded version once
      more; a mismatched build silent; consent first; the lost-write
      negative control; a failed PUT hides for the session only; the link
      target pinned to `https://palateful.app/terms`; the real `appRouter`
      mounts it in both shell layouts. API tests at the 100% coverage pin;
      utils tests for the predicate and the column defaults.
- [ ] `flutter test` whole suite green, `flutter analyze` no new findings,
      `bash tools/no-silent-catch-check.sh` exit 0 (fix catches, do not
      allowlist).
- [ ] Wherever stweb1 records the Terms' claims against the code (as
      `docs/PRIVACY_POLICY_CLAIMS.md` does for the policy), §9 moves from
      promise to code, citing this. If no such ledger exists, the §9 row goes
      in `docs/PRIVACY_POLICY_NOTICE.md`.

## Technical notes

- Blocked-by stweb1 (the page) and pvnote1 (the mechanism to extend). Base
  the branch on `main` once both have merged; until then it would stack on
  two held PRs.
- A UI change: it reaches nobody until a mobile release carries it
  (CLAUDE.md "A UI change is not shipped until it is on a phone"). Not due
  at v1.0, so not in iship1's Blocked-by. The release that first changes
  the Terms must carry this story, and the guard enforces that order: a
  Terms bump cannot merge while the pin stands.
- The guard's one legitimate move before this story: the go-live PR gives
  v1.0 its first effective date (replacing stweb1's `TODO(release)` marker,
  which the guard reads as `unreleased`) and sets `effective=` in the pin
  to the same date in the same PR. The check's failure message says exactly
  that when it sees that shape, and says "build tsnote1 first" for any
  other move.
- Files to mirror from pvnote1: `app/lib/core/privacy_policy/privacy_policy.dart`
  (constants, state, pure rule), `app/lib/features/privacy_policy/privacy_policy_notice.dart`
  (host), `services/api/src/api/v1/_privacy_policy.py` and
  `services/api/src/api/v1/user/acknowledge_privacy_policy.py` (state +
  endpoint), `services/migrator/migrations/versions/20261211210000_add_user_privacy_policy_notice.py`,
  `tools/privacy-policy-version-check.py` (guard shape + self-test),
  `app/test/features/privacy_policy/privacy_policy_notice_once_test.dart`
  and `app/test/core/router/privacy_notice_in_shell_test.dart` (tests).
- Contended files: `app/lib/main.dart`, `app/lib/core/router/app_router.dart`,
  `app/lib/shared/widgets/scaffold_with_bottom_nav.dart`,
  `app/lib/core/services/auth_service.dart`. Keep diffs tight;
  `tools/copy-grep-allowlist.txt` is keyed by content (cgkey1), so an
  edit above an allowed line costs nothing; only changed copy needs a
  re-keyed entry.
- Do not change `app/pubspec.yaml` (the release that carries this owns the
  bump), `app/android/`, `app/ios/`.

## Status log

- 2026-12-16T10:30 — filed by pvnote1's session from Leo's decision (2026-12-16, AskUserQuestion in stweb1's session, relayed by the orchestrator): the §9 promise ships at v1.0 and the mechanism is built before the Terms first change. The guard (`tools/terms-version-check.py`, `tools/terms-notice-pin.txt`, two lint-job steps) ships now on branch `chore/tsnote1-terms-notice-guard` off `main`, held for Leo; self-test 11/11 with the page absent (main) and the red cases printed; also run against stweb1's real `terms.html` at `682962ec`: 1.0/unreleased agrees, a version bump goes red.
