---
hash: delreq1
type: dev
created: 2026-12-16T10:30:00-07:00
title: Account deletion requested by email, verified by a link to the address on record
from: docs/admin-request-pipeline.md (Part II §15, §19)
status: blocked
owner: null
branch: feat/dev-delreq1
---

## Goal

Someone who can no longer use the app can still delete their account. They
prove they own it by controlling the mailbox on record. The deletion then
runs the same code as the in-app button (`DELETE /v1/users/me`, PR #152).
There is never a second implementation: `delete_user.py`, debug-dlshared1,
shows how one drifts.

## Acceptance criteria

- [ ] **Path (a) first.** On a dev or local stack, never production, a
  signed-in user of the Flutter web build reaches Profile → Delete account
  and completes it. Record the environment. If it cannot be done, file
  why, and `/delete-account` must not offer path (a) until it can.
- [ ] **The request endpoint.** `POST /v1/account-deletion-requests` is
  public and unauthenticated.
  - It answers identically whether or not an account exists.
  - It is rate-limited per address and per IP.
  - It sends a link only when `users.email` is set and `email_verified` is
    true, and the account is not an admin's.
- [ ] **The token.** It is single-use and short-lived, bound to the user id
  and to a hash of the address at send time. A changed address voids it.
  The request row stores the user id, never the address.
- [ ] **The confirm page.**
  - It repeats the in-app screen's description of what is deleted.
  - It requires typing DELETE.
  - It then runs the shared deletion function: erasure, then the Auth0
    delete, then the commit, then the media purge. A test asserts it is the
    same function `delete_account.py` calls.
- [ ] **After confirmation, per Leo's answer** (design §15.4; recorded
  below):
  - **Unattended:** the deletion runs at once, then a text-free push goes to
    admins.
  - **Leo's yes:** the row moves to `awaiting_leo`, a push goes out, Leo
    approves in the panel, and the deletion runs. The 30-day promise in
    policy v1.1 bounds the wait.
- [ ] **Outbound email.** Leo provisions the sender: domain verification
  and credentials, through `MANUAL.md`. Until it exists the endpoint returns
  503 and sends nothing.
- [ ] **Pages and policy.**
  - `app/web/delete-account.html` names path (a) first and path (b) second.
  - `app/web/privacy.html` §7 and `docs/PRIVACY_POLICY_CLAIMS.md` describe
    the email path.
  - `ANDROID.md`'s deletion-URL block matches.
- [ ] **No address in any record.** No log line, push or event record
  carries the email address. A test uses a canary address and checks the
  captured logs and pushes.

## Blocked-by

- Leo's answer to design §15.4 (asked 2026-12-16 in the modtool1 session).
- PR #152 on `main`.
- An outbound email sender, which does not exist today (design §14,
  row 15).

## Status log

- 2026-12-16T10:30 — filed by modtool1 (design: `docs/admin-request-pipeline.md` Part II). Blocked on Leo's answer about autonomy, which was asked in the session.
