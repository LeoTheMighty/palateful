# Privacy-policy update notice (pvnote1, policy §9)

Privacy policy v1.1 §9 promises: "When we make a material change — collecting a
new kind of data, sharing it with a new company, or using it in a new way — the
app tells you the next time you open it, with a link to this page." Leo chose
an in-app notice over email on 2026-12-11; Palateful's servers cannot send
email (`docs/PRIVACY_POLICY_CLAIMS.md` row 2.14). This is the mechanism, and
v1.1 is its first use: people on v1.0 who update the app see it once.

## Where "told" is recorded — decided

**Server-side, on the user.** Two nullable columns on `users`
(migration `pvnotice01` ← `userblocks01`, `services/migrator/migrations/versions/20261211210000_add_user_privacy_policy_notice.py`):

| Column | Meaning |
|---|---|
| `privacy_policy_version_notified` | the `Version X.Y` the user was last told about; NULL = never |
| `privacy_policy_notified_at` | when |

Why server-side and not a device flag: it holds across devices and reinstalls,
and it is evidence that notice was given — a `service="audit"`,
`error_type="PrivacyPolicyNotice"` `error_logs` row is written with every
change, so there is a history (ids and versions only; the row outlives a
deleted user). The device keeps no "have we told them?" state at all, for the
reason aicns2 gives for the AI-consent prompt: a write the server did not keep
is shown again, which is the once-only guarantee being a record and not a
memory. The device-only flag the spec allowed as a fallback was not needed.

**A new account is recorded as told at creation, without the notice.** The
model gives both columns Python-side defaults (`PRIVACY_POLICY_VERSION`, now).
Every creation path builds `User(...)` and inserts it (`find_or_create_by` on
first login, the E2E and MCP users), and SQLAlchemy applies a column default to
any insert that does not carry the column — so the stamp needs no code at the
call sites. `libraries/utils/test/test_privacy_policy_notice.py` asserts the
defaults; the API suite's default user is "told", as every new account is.

**Existing accounts are NULL after the migration.** No backfill: NULL is what
makes them due exactly one notice, on the first open after the release that
carries this.

## One version, three places, one check

| Where | Name |
|---|---|
| `app/web/privacy.html` | `· Version X.Y` header line and `Privacy Policy vX.Y` footer |
| `app/lib/core/privacy_policy/privacy_policy.dart` | `kPrivacyPolicyVersion`, with `kPrivacyPolicyWhatChanged` (the notice's two lines) |
| `libraries/utils/utils/models/user.py` | `PRIVACY_POLICY_VERSION` |

`tools/privacy-policy-version-check.py` fails CI (`ci.yml` → `lint` job) when
they disagree, exits 2 when it cannot find one of them, and runs its own
`--self-test` first: scratch copies with the page bumped, a constant lagging,
the footer out of step with the header, or a pin missing, each driven to the
expected exit. The self-test prints the disagreement case's output, so what a
red step looks like is on every green run. A widget test
(`app/test/core/privacy_policy/privacy_policy_test.dart`) pins the Dart
constant to both the page and the server constant for a local `flutter test`.

**To change the policy materially:** edit the page, bump all three values and
rewrite `kPrivacyPolicyWhatChanged` in the same PR. The bump is what makes
every existing user due for one notice; new accounts created after the server
deploys are stamped with the new version and never see it.

## The wire

- `GET /v1/users/me` → `privacy_policy: {current_version, notified_version,
  notified_at, needs_notice}`. `needs_notice` is server-computed
  (`privacy_policy_needs_notice`): never told, or told about an older version
  (numeric compare, so `1.10 > 1.9`); a newer record — a rollback — is not
  re-notified; an unparseable record reads as never told.
- `PUT /v1/users/me/privacy-policy-notice {version}` → the same block.
  Refuses any version but the current one with 409
  `PRIVACY_POLICY_VERSION_MISMATCH` (322), so an app whose constant lags the
  server cannot record notice of a change it never described. Idempotent.
  Endpoint: `services/api/src/api/v1/user/acknowledge_privacy_policy.py`.

## The app

- `main.dart` stores the block in `AuthService` from every `/me` read at boot
  (the same three sites as `ai_consent`).
- `PrivacyPolicyNoticeHost` (`app/lib/features/privacy_policy/privacy_policy_notice.dart`)
  is mounted once, in `ScaffoldWithBottomNav`, in both layouts, below the
  content and above the bottom bar — so every tab shows it, no full-screen
  route (login, onboarding, the AI-consent screen) can, and no screen's own
  app bar moves. It is a banner, not a redirect: the deep link the user opened
  stays where it is.
- **Shown when** `shouldShowPrivacyPolicyNotice` (a pure function in
  `core/privacy_policy/privacy_policy.dart`) says so: the server's
  `needs_notice` is true, the server's `current_version` equals this build's
  `kPrivacyPolicyVersion` (otherwise the "what changed" copy would be about a
  different page, and the build that carries the right copy tells them), and
  the AI-consent prompt is not due.
- **Does not stack with AI consent.** If both are due, aicns2's
  `resolveAuthRedirect` sends the user to the full-screen consent screen, where
  the host is not mounted; when `needs_prompt` flips on their answer the
  router returns them to the shell and the notice shows. The pure rule also
  refuses while `needs_prompt` is true, for the frame between a `/me` read
  and the redirect. Both layers are asserted on their own.
- **"Got it"** and **"Read the policy"** (opens `https://palateful.app/privacy`
  externally) both record the notice. The banner goes at the tap — the user
  has read it — and the server's answer replaces the record in `AuthService`.
  A failed PUT is reported through `ErrorReporter` (never swallowed) and not
  patched over: the next cold start reads `/me` and shows the notice again.
- Web gets the same notice at no extra cost.

## Tests

- `app/test/features/privacy_policy/privacy_policy_notice_once_test.dart` —
  through the real `resolveAuthRedirect`, the real consent route, the real
  host and a fake server: told once across three cold starts (each action);
  a new account never; an older-version record once more; a build behind the
  page says nothing; consent first, then the notice; **negative control**: a
  write the server did not keep is shown again; a failed PUT hides it for the
  session only; no `/me` and a pre-pvnote1 server show nothing; a deep link
  is kept.
- `app/test/core/router/privacy_notice_in_shell_test.dart` — the real
  `appRouter` into the real shell, both layouts: a due record puts the notice
  on Home; with consent also due the consent screen is what shows.
- `app/test/core/privacy_policy/privacy_policy_test.dart` — wire parsing, the
  pure rule, the version contract.
- `services/api/tests/test_privacy_policy_notice.py`,
  `libraries/utils/test/test_privacy_policy_notice.py` — state, acknowledge,
  409, idempotence, audit row, predicate, column defaults.

## Release

A UI change: it reaches nobody until a mobile release carries it, so `iship1`
must include it, and pvpol1's v1.1 page must not go live before that release
(CLAUDE.md "A UI change is not shipped until it is on a phone").
