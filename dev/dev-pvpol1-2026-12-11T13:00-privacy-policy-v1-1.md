---
hash: pvpol1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Privacy policy v1.1 matches the code, plus a /delete-account page
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: in-progress
owner: claude-session-01Dd56uBXUVKWHLTN4QQsXGQ
branch: feat/dev-pvpol1
---

## Goal

App Review compares the privacy policy with the App Privacy label and with
what the app does. `app/web/privacy.html` (v1.0, 2026-04-18) contradicts the
code in four places (`docs/APP_STORE_RELEASE.md` §3.3):

| Policy says | Code says |
|---|---|
| AI chat is not persisted beyond the request (`privacy.html:224`) | `chats` table stores every message (`libraries/utils/utils/models/chat.py:19-23`) |
| Performance data is "aggregate, not per-person" (`privacy.html:173`) | `client_latencies.user_id` (`client_latency.py:92`); client errors and feedback carry `user_id` |
| Deletion = email (`privacy.html:348-356`) | In-app deletion from `feat/account-deletion` |
| Recipe content is only used for core features | Imported text, photos, PDFs and audio go to OpenAI (`recipe_extractors/`); recipe text goes to OpenAI for embeddings |

## Acceptance criteria

- [ ] v1.1 fixes all four rows above. It adds: the AI consent from
      `aicns1` (what is shared with whom, how to withdraw); reports and
      blocks from `ugcrb1` (what is stored); and **what survives deletion**,
      using `feat/account-deletion`'s actual behaviour. `CLAUDE.md` §
      `delete_user.py` measured 761 of 768 referencing rows surviving on a
      `SET NULL` FK and `error_logs` with no FK. The policy must not promise
      "all your data is deleted" if that is not what the code does.
- [ ] Every factual sentence about data handling cites, in the PR
      description, the code path that makes it true. A reviewer can check
      each one.
- [ ] `app/web/delete-account.html`: how to delete in the app (exact path),
      how to request deletion without the app (email), what is deleted, what
      is kept and for how long, and the response SLA. Google requires this
      page later; Apple users benefit now.
- [ ] `deploy-web` smoke covers `/delete-account` with the same "200 +
      unique marker" assertion as `stweb1`.
- [ ] `ANDROID.md` Data-safety blocks 3/4/6/7 and its consistency table are
      updated to match. Android is on hold, but stale paste blocks are a
      trap for later.
- [ ] Effective date and version bumped. Policy §9 promises that material
      changes are announced "in the app and/or via email". The PR says how
      that promise is kept (Leo's call; `MANUAL.md`).
- [ ] **Leo signs off the text before merge** (`MANUAL.md`).
- [ ] `tools/copy-grep-guard.sh` passes.

## Blocked-by

`feat/account-deletion` (retention facts), `aicns1` (consent semantics),
`ugcrb1` (report storage). Drafting can start earlier; merging cannot.

Added by Leo's decisions, 2026-12-11: PR #160 (30-day expiry of earlier
photo versions, which makes §4 true; discharged: merged `991c2b74`, applied
2026-12-16), `debug-dlshared1` (so an email
deletion does what the page says), `pvnote1` (the in-app notice §9
promises; v1.1 goes live with the release that ships it), and #147
(stweb1), which this branch is stacked on.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` B2 + B4.
- 2026-12-11T19:40 — phase 1: claimed in this PR's own commit, NOT via `devx devx-helper claim` — the helper pushes to `origin/main`, and every push to `main` deploys to production; this run was told never to touch production or merge. `main`'s DEV.md reads `ready` until this PR merges. Branch stacked on `feat/dev-stweb1` (PR #147) at `0056514c` by a merge commit: the `/delete-account` row belongs in stweb1's `tools/web-pages-check.py`.
- 2026-12-11T19:40 — phase 2: spec ACs direct (v2 native); 8 ACs; workstream=none; red-artifacts=`_devx/workstreams/account-deletion/evals/E-7_privacy_claims.sh` (feat/account-deletion; RED on v1.0: 3 missing + 2 contradictions, re-run here as a control).
- 2026-12-11T19:40 — phase 3: privacy.html v1.1 rewritten from the measured facts (AI_CONSENT.md @ aicns1 `51b7bf8f`, BLOCK_AND_REPORT.md @ ugcrb1 `30cdc4d4`, account-deletion @ `39665638`) and from code read at the line; `app/web/delete-account.html`; `docs/PRIVACY_POLICY_CLAIMS.md` (every sentence → code path; promises and third-party facts marked); `/delete-account` added to `tools/web-pages-check.py` PAGES + 2 self-test cases (page count now derived from PAGES); deploy-web step names; ANDROID.md table + Data-safety blocks 1–7; copy-grep allowlist renumbered (privacy.html 384/389 → 673/678). Found and disclosed rather than hidden: members of shared lists/calendars see each other's email; a list's `member_joined` event keeps name+email after deletion; Firebase Performance gets full URLs incl. search text (filed debug-fbpurl1); API logs token claims at INFO (filed debug-clmlog1); parser buckets keep deleted photos' prior versions forever (TODO(Leo)); request_latencies.user_id is never set. Four `TODO(Leo)` boxes + two `TODO(release)` dates hold the merge mechanically (stweb1's static check).
- 2026-12-11T20:30 — phase 4: 1-agent single-pass adversarial review (no subagent tool in this session; read the rendered text sentence by sentence against the code); 12 findings (4 HIGH, 6 MED, 2 LOW); ALL fixed in-place — HIGH: my own draft said a shared list's history keeps a deleted user's name + email, but nothing calls `log_member_joined` (removed); said every upload expires at 30 days, but photos for text reading go to `parser_inputs`, which has no prod lifecycle (corrected); said server request timings are account-linked, but `request.state.user` is never set (corrected); implied Firebase Performance is account-linked (corrected). MED: "searches" do not send other members' recipes (removed); server access logs carry query strings (added); in-app "delete conversations" — the assistant's only entry is admin-only (removed from §6); invite links + invitations-to-you wording; "keep working" → "not affected" for non-AI imports (the text-import defect in AI_CONSENT.md); vibes added to the declined list. LOW: Firebase SDK installation id (3p); dropped unverifiable claim examples. Re-review clean.
- 2026-12-11T20:30 — phase 5: E-7 GREEN on v1.1 (control: RED on main's v1.0, 3 missing + 2 contradictions); `tools/web-pages-check-self-test.py` 30/30 (2 new cases bite on a missing /delete-account); `tools/web-pages-check.py static` exit 1 with exactly 14 problems, all unsigned `TODO(` (8 stweb1's, 6 mine) — the intended merge hold, nothing else; `tools/copy-grep-guard.sh` OK (allowlist renumbered from the live line numbers); `tools/stale-pointer-check.py` exit 0; ci.yml parses; HTML tags balanced. No api/app code touched, so no pytest/flutter gate applies.
- 2026-12-11T21:10 — PR https://github.com/LeoTheMighty/palateful/pull/158 opened. Correction to the phase-3 line and to the first PR body and commit message: there were **three** `TODO(Leo)` boxes, not four, plus three `TODO(release)` dates.
- 2026-12-11T21:10 — Leo's decisions (AskUserQuestion): §9 → **in-app notice** (filed `pvnote1`; §9 now promises it; iship1 carries it); earlier photo versions → **30-day noncurrent expiry** (PR https://github.com/LeoTheMighty/palateful/pull/160, Terraform, Leo merges = prod apply; §4/§7 now say 30 days); email deletion → **30 days, dlshared1 fixed first** (page now says it is the same deletion as in the app); the leaks (Firebase Performance URLs, token claims in logs, member emails) → **publish as written, fix later**. All three `TODO(Leo)` boxes resolved; the three `TODO(release)` dates remain by design. aicns1's backend landed on `main` inside #155 (`e8ae8b37`).
- 2026-12-11T17:45 — The account-deletion session cross-checked its Delete account screen against this ledger and sent four corrections (session leonidbelyi-f5 relayed them). All four were confirmed in code, and all were fixed: (1) the app no longer links to `/delete-account`, since AD `8e45e027` cut `kAccountDeletionWebUrl`; the page comment, ANDROID.md, row 7.2 and the "deletion isn't available" sentences were changed. (2) Firebase keeps crash reports "90 days before starting the process of removing" them (firebase.google.com/support/privacy, read today), so "within/up to 90 days" became "90 days, then starts deleting". The same discipline turned the bare 30/7 days for jobs and AWS services that run late into "about". (3) The tense of "30 days" and "same deletion as in the app" is now a mechanical hold: `TODO(#160)` comments ×2 in privacy.html and ×1 in delete-account.html, plus `TODO(dlshared1)` ×1 in delete-account.html, all failing `web-pages-check static` until the condition is met. The policy keeps 30 days, per Leo's decision; the screen stays conservative because a binary cannot know whether #160 was applied. (4) The photos. Checking them found three errors of mine that the cross-check had not named. Nothing deletes an S3 object in normal use, the purge misses photos of recipes in books deleted earlier, and a failed purge is never retried. Also, nine in-app deletes are soft with no purge, so "until you delete them" was false for conversations and content. All three are disclosed now, and filed as `debug-s3orph1` and `debug-softdel1`. The file copies moved from "Deleted straight away" to "Kept for a while", and the meal-plan recipe loss is added from the screen's table. Checks: E-7 GREEN; copy-grep OK (allowlist 670/675 → 699/704); web-pages-check self-test 30/30; static exit 1 with 15 problems, all unsigned `TODO(` (8 stweb1, 3 release, 4 new holds).
- 2026-12-16 — #158 went CONFLICTING on `DEV.md` after #159 (`ec7e555f`) marked five App Store stories done. Merged `origin/main` (`fe6d53d0`) in rather than rebasing: #161 (`feat/dev-pvnote1`) contains this branch's `2e184e04`, so a rebase would have force-pushed history it depends on. Resolution: main's rows for every row #159 changed; the `stweb1` row as #147 has it (this branch carries #147); this branch's pvpol1 and pvnote1 rows, and `pvnote1` in iship1's Blocked-by. The merge brought ugcrb1 (#154, `fe6d53d0`) onto main. Every file the ledger cites at UG `30cdc4d4` is identical there, so no policy text changed; the ledger's UG row records the re-check.
- 2026-12-18 — taken over from the blocked owning session (orchestrator's assignment; that session was told). Merged `origin/main` (`a33a8433`: #160, #152, #162, #164, #166–#172) at `fe49d615`, not rebased (#161 is built on this branch); DEV.md and the iship1 spec resolved as the union, no Blocked-by dropped. Merged #147 at `682962ec` (`15469e96`): support.html, terms.html (Leo's filled boxes), stweb1's spec and DEV.md row now identical to #147; pvpol1's deltas re-applied three-way against the old `0056514c` snapshot. Deleted the three `TODO(#160)` holds (#160 merged `991c2b74`; run 49871175253's `terraform-prod` job: success) after re-checking each path: success → delete marker → noncurrent → 30 days; a raised or per-key purge failure leaves a current version, which the pages already list as "no set date". Removed Firebase Performance (deps1 #172) from §2, §3, ANDROID.md Block 7 and the ledger; closed `debug-fbpurl1` as moot. IP sentences re-derived: only Google Fonts (2.30) remains, still true. Checks: `web-pages-check.py static` exit 1 with exactly 7 holds (6 `TODO(release)`, 1 `TODO(dlshared1)`); its self-test 30/30; `terms-version-check.py` and `--self-test` 0; `copy-grep-guard.sh` 0 after moving two privacy.html allowlist lines (it was 1 before the move); `stale-pointer-check.py` 0; E-7 GREEN here and RED on `main`'s v1.0 (control).
- 2026-12-18 — merged #147 at `142080c0` (its merge of `origin/main` `1c56002a`, through #173). #173 re-keyed `tools/copy-grep-allowlist.txt` by content, and this branch's only allowlist change was moving privacy.html's two rows (699/704 → 688/693), which main now keys as "maintain a premium tier awaiting activation" and "fails on common paywall language". Each still names exactly one line here (688, 693), so main's file is taken as is. `copy-grep-guard.sh` OK (305 files, 17 entries), `copy-grep-self-test.sh` 20/20. `web-pages-check.py static`: the same 7 holds (6 `TODO(release)`, 1 `TODO(dlshared1)`); its self-test, `terms-version-check.py` (+ `--self-test`), `stale-pointer-check.py` and E-7 exit 0. support.html, terms.html and stweb1's spec are identical to #147.
