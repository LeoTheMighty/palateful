---
hash: stweb1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Real /support and /terms pages, contact email visible without JavaScript
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: in-progress
owner: claude-session_01Dd56uA6vbu4mnPn9S46WDC
branch: feat/dev-stweb1
---

## Goal

App Store Connect requires a Support URL, and Leo chose to publish a short
Terms page (Apple 1.2: published terms, no tolerance for objectionable
content). Today `https://palateful.app/support` and `/terms` return HTTP 200
but serve the Flutter SPA shell: the same 1343 bytes as `/`, titled
"palateful" (probed 2026-12-11). They are soft-404s, so a smoke check on
status code alone passes while the page is empty.

Separately, live `/privacy` has its four `mailto:` links rewritten by
Cloudflare Email Obfuscation into `/cdn-cgi/l/email-protection` plus
JavaScript. Anything reading the page without JS (store crawlers) sees
`[email protected]` instead of the contact address.

## Acceptance criteria

- [ ] `app/web/support.html`: what Palateful is, how to get help (email),
      how to delete your account (in-app path once `feat/account-deletion`
      lands; link to `/delete-account` from `pvpol1`), and links to
      `/privacy` and `/terms`. Same zero-JS static style as
      `app/web/privacy.html`.
- [ ] `app/web/terms.html`: short, plain English. Acceptable use; **no
      tolerance for objectionable content or abusive users**; Report and
      Block (from `ugcrb1`/`ugcrb2`); account termination; content ownership
      (yours); AI features run by third parties, with consent (`aicns1`);
      contact. Leave governing law and anything legal-strategic as a
      clearly marked `TODO(Leo)` — **Leo signs off the text before merge**.
- [ ] Every contact email on `privacy.html`, `support.html` and `terms.html`
      is wrapped in `<!--email_off-->…<!--/email_off-->`, Cloudflare's
      documented per-snippet opt-out, so it survives without JS. Verify on
      the deployed page with `curl -s https://palateful.app/privacy | grep -c 'leonid@'`
      returning ≥ 4 (or whatever address `INTERVIEW.md` DEC2 settles on).
- [ ] The `deploy-web` smoke in `.github/workflows/ci.yml` (the `/privacy`
      check near line 643) is extended to `/support` and `/terms`. Each check
      asserts **200 and a page-unique marker string**, not just 200, so an
      SPA-shell fallback fails the job.
- [ ] The negative control is shown in the PR: run the smoke against `/` (the
      SPA shell) and show that it fails.
- [ ] `tools/copy-grep-guard.sh` passes (it scans `app/web/`; terms text that
      mentions pricing must not trip it).

## Technical notes

- Cloudflare Pages auto-strips `.html` (see `app/web/_redirects` comment);
  `/support` will serve `support.html`. Do not add rewrite rules, which loop.
- `/delete-account` is deliberately **not** in this story. Its content
  depends on what account deletion keeps, so it lives in `pvpol1`.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` B3 + L12; Terms
  added because Leo chose "build minimal report + block" (Apple 1.2).
- 2026-12-11T13:20 — claimed by session_01Dd56uA6vbu4mnPn9S46WDC (worktree
  `palateful-worktree-feat-dev-stweb1`). No claim commit on `main`: `devx
  devx-helper claim` pushes to `origin/main`, which is a production deploy.
  The claim rides in PR #147, so `DEV.md` on `main` reads `ready` until it merges.
- phase 2: spec ACs direct (v2 native); 6 ACs; workstream=none; red-artifacts=none
- 2026-12-11 — Leo (AskUserQuestion): public contact = `support@palateful.app`
  (INTERVIEW resolved; MANUAL: enable Email Routing — `dig MX palateful.app`
  was empty). Timing = release wording, **merge held until `ugcrb2`, `aicns2`
  and `feat/account-deletion` are on `main`**. The `/delete-account` link also
  needs `pvpol1` (the static check fails until `delete-account.html` exists).
- phase 3: measured live first: `/support`, `/terms`, `/no-such-page` → 200,
  byte-identical to `/` (1343 B); live `/privacy` has 0 plain-text addresses,
  4 `__cf_email__`; the old smoke's curl returns 200 for a nonexistent path.
  Built support.html + terms.html (TODO(Leo) boxes), marker + email_off on
  privacy.html, `tools/web-pages-check.py` (static/live) + 28-case self-test,
  `ci.yml` lint + deploy-web steps (live check + negative control), ANDROID.md
  pin → alias.
- phase 4: single-pass adversarial review (diff >500 lines called for the
  3-agent shape; this session has no subagent tool); 6 findings (2 HIGH, 2 MED,
  2 LOW); ALL fixed in-place — HIGH: a header comment quoting the email_off
  marker closed early and would have rendered as page text (fixed + static
  rule); HIGH: fetch via urllib risked a Cloudflare challenge from runners →
  curl, the client the old step proved; MED: propagation retries 3 → 6 (the old
  step never exercised propagation: it passed 0.2 s after deploy on old
  content); MED: unreadable file crashed as exit 1 (red) → exit 2 (no verdict);
  LOW: invented "we review every report" moved into TODO(Leo); LOW: a `TODO(`
  mention in terms' own header comment could never clear. Re-review clean.
- phase 5: self-test 28/28; copy-grep-guard OK after renumbering 2 allowlist
  entries the privacy marker shifted; stale-pointer OK; ruff clean; ci.yml
  parses; `flutter build web --release` exit 0, the 3 pages byte-identical in
  build/web, built index.html carries 0 markers. Static check on the real tree
  FAILS by design (8 `TODO(` + `/delete-account`) until sign-off.
- phase 7: PR https://github.com/LeoTheMighty/palateful/pull/147 (draft;
  merge held per Leo). Review tour not built (fail-soft).
- 2026-12-16: rebased onto origin/main `fe6d53d0` (#148 #157 #156 #155 #159
  #154 landed). Only conflict: the DEV.md row (main had flipped five rows to
  done); kept main's rows plus this row. Re-ran locally after the rebase:
  self-test 28/28, copy-grep guard OK, static check still the same 9 expected
  problems. aicns2 landed (`e8ae8b37`), and terms §6 agrees with it: the
  consent screen names OpenAI and Anthropic and says "You can change this any
  time in Settings", and the toggle sits under Profile → Settings. Still
  held on: ugcrb2, account deletion (#152), Leo's sign-off and Email Routing.
- 2026-12-16: Terms decisions filled in. Relayed by the orchestrator: the
  individual operator, the 24-hour report review, the acceptance wording and
  Colorado law with the standard free-app clause; no lawyer review. Answered
  by Leo in this tab: §9 in-app notice (pvnote1 must be extended to the Terms
  before the first material change; it fires only on a privacy-policy version
  change today) and the name "Leonid Belyi". The §5 promise was checked
  against ugcrb1: every report reaches Leo (`store_feedback` enqueues the
  registered `notify_admins_new_feedback` task, plus the admin inbox), but
  removing content and disabling an account are manual steps with no app or
  API tool. Added to §5 that shared spaces stay shared after a block (true per
  docs/BLOCK_AND_REPORT.md). Static check: 9 → 4 problems, all by design (3
  `TODO(release)` + the `/delete-account` link). Self-test 28/28, copy-grep
  guard OK.
- 2026-12-18 — merged `origin/main` (`1c56002a`, through #173) — a merge, not a rebase (#158 and #161 build on this branch). #173 re-keyed `tools/copy-grep-allowlist.txt` by content; this branch's only allowlist change was line numbers for rows main re-keyed, so main's file is taken as is. `copy-grep-self-test.sh` 20/20 and `copy-grep-guard.sh` OK (17 entries, each one flagged line). `web-pages-check.py static` exit 1 with exactly 4: 3 `TODO(release)` (support.html footer, terms.html header and footer) and the `/delete-account` link, which #158's page clears. Self-test, `terms-version-check.py` (+ `--self-test`) and `stale-pointer-check.py` exit 0.
