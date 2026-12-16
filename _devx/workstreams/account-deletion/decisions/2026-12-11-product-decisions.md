# Product decisions — account deletion (2026-12-11)

The dispatching request delegated these decisions to the authoring session
("state the decision, don't leave it implicit"). Each is recorded with its
reason so Leo can overturn it in review; none is silently defaulted.

## D-1: Immediate hard delete, no grace period

Deletion happens in the request. No undo window.

- A grace period needs a scheduled sweeper, a "pending deletion" account
  state every auth path must honour, and copy explaining both; this repo has
  no precedent for either, and Apple only requires that deletion be
  *initiated* in-app.
- The accident guard is the confirmation screen (type `DELETE`, a disabled
  button until then, one request per confirmation) plus a pointer to Export
  Collection before it.
- Cost: a user who regrets it cannot recover. The copy says so plainly.

## D-2: Shared spaces survive and are handed over

A recipe book, pantry, shopping list or calendar with another active member
stays; the earliest-joined other active member becomes owner. The user's
meal plans in a surviving calendar are reassigned to its owner. Spaces with
no other active member are deleted with everything in them.

- Matches the operator scripts' rule that content other members can see is
  not the deleting user's alone (`qa_cleanup.py` refuses a recipe in a book
  with other members).
- Required anyway: `calendars.owner_id` and `shopping_lists.owner_id` are
  `ON DELETE CASCADE`, so without a handover deleting the user destroys a
  shared list for everyone, and a shared calendar either vanishes or the
  delete fails on `meal_events.calendar_id RESTRICT`.
- Without it, a solo recipe book would survive as an orphan holding every
  recipe — the opposite of deletion — because books have no owner FK.

## D-3: Telemetry is unlinked, not deleted; the policy says so

Latency rows lose `user_id` by their `SET NULL` FKs; `error_logs.user_id` is
nulled explicitly (no FK). Both tables are purged after 30 days by existing
beat tasks (`cleanup_latency_samples`, `cleanup_error_logs`). The policy
promises "disconnected from your account and deleted within 30 days", which
is what the code does. Crashlytics (keyed by the account's internal id via
`ErrorReporter.setUserIdentifier`) is Firebase-held for up to 90 days; the
policy says so rather than promising deletion.

## D-4: Admins are refused, as the ops script refuses them

Self-service deletion answers 403 for `is_admin`. A stolen admin session
should not be able to erase the operator account, and the ops script's
rule ("no override, by design") already sets the precedent. An admin who
really wants out is demoted first (`promote_admin.py --demote`).

## D-5: Fail closed without Auth0 Management credentials

No credentials → 503, nothing touched. Deleting rows while the identity can
still sign in is the self-undoing deletion `delete_user.py` documents; the
tombstone alone cannot stop a fresh login after its window.

## D-6: Tombstone guard window of one hour, keyed by a hash

`refuse_tokens_issued_before` = commit time + 1 h. Covers clock skew and
Auth0's eventually consistent refresh-token revocation (a refresh landing
seconds after the delete could mint a new token). A same-identity re-signup
inside the hour is refused; after it, it gets a new empty account. The
tombstone stores SHA-256(`sub`), not the raw id.

## D-7: Privacy policy scope

In scope: every passage about what is stored, linked, deleted or kept —
§2 AI chat, §2 diagnostics, §2 crash data, §4 retention, §7 deletion. Out of
scope: "OpenAI processes recipe content" (APP_STORE_RELEASE B4 row 4) and the
AI-consent prompt (B5) — not deletion, and they need their own decisions.

**D-7 superseded (2026-12-11, later the same day).** The orchestrating session
relayed that story `pvpol1` owns `app/web/privacy.html` and the public
`/delete-account` page, and that the public contact address is moving to an
alias that cannot receive mail yet. So this workstream does not edit the
policy: it hands `pvpol1` the facts (design/research.md RQ5–RQ6 and the
in-app copy) and E-7 as the acceptance check, and the in-app 503 fallback
points at `palateful.app/delete-account` instead of naming a mailbox.

## D-8: The screen says what the code does — conservative now, not conditional

Added 2026-12-11, after `pvpol1` checked the screen against the code while
writing the privacy policy. It found three overclaims:
- "including photos" was in the deleted list;
- cooking history was listed as deleted, but in shared spaces it stays;
- the 503 pointer led to the email path, which runs `delete_user.py`.

Re-checking every sentence found more:
- The photo bucket is versioned, so the purge's plain delete keeps even the
  latest version as a hidden copy. The API role cannot delete versions.
- "Nothing was deleted" was shown on a timeout or a 500, either of which can
  follow a commit.
- Others' notifications keep the user's name, and invitations keep their
  email. Neither was mentioned.

**Decision: say the conservative version now, never copy conditional on
infra.** An app release cannot know whether PR #160's lifecycle rule has been
applied, so a conditional sentence would be guessed. The storage sentence
says copies are kept with no set date. That stays true until #160 is applied
and then understates deletion, never overstates it. The 503 fallback pointer
is **cut**: nothing can make it true until `debug-dlshared1` is fixed. Failure
copy says "nothing was deleted" only where the server refused before any
change or rolled back. A 401 `ACCOUNT_DELETED` on retry counts as success.
Claim-by-claim paths: `2026-12-11-screen-copy-claims.md`.

## D-9: The task-definition lines ride in this PR; prod has no dark stage

Added 2026-12-16. Leo created the Auth0 M2M app and added `mgmt_client_id`,
`mgmt_client_secret` and `mgmt_domain` to `palateful-auth0-prod` in the
console. The orchestrating session checked it without printing a value: all six
keys present, a client-credentials grant returns 200, the token's only scope is
`delete:users`, and `mgmt_domain` is the `*.auth0.com` tenant domain. This
session did not touch prod; it relies on that check.

The reason for keeping the three `AUTH0_MGMT_*` lines out of the PR was that a
task definition naming a missing key cannot start. That reason no longer holds.
**Decision: add them to `terraform/modules/ecs/main.tf` here**, so the merge's
`terraform-prod` deploys the endpoint live. The 503 path (D-5, FR-7) stays for
any environment without the credentials. Terraform does not own the secret's
value (`ignore_changes = [secret_string]` in `modules/secrets`), so an apply
cannot remove Leo's keys.
