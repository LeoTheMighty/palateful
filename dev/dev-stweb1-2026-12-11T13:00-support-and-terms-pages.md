---
hash: stweb1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Real /support and /terms pages, contact email visible without JavaScript
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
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
