---
hash: pvpol1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Privacy policy v1.1 matches the code, plus a /delete-account page
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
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

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` B2 + B4.
