---
hash: clmlog1
type: debug
created: 2026-12-11T19:31:00-07:00
title: The API logs every access token's claims at INFO, on every authenticated request
from: dev/dev-pvpol1-2026-12-11T13:00-privacy-policy-v1-1.md
status: ready
owner: unassigned
branch: unassigned
---

## Goal

Authentication does not write the token's claims to CloudWatch. If a log
line is needed for debugging, it names the internal user id only, at DEBUG.

## Acceptance criteria

- [ ] Repro: a test that authenticates through `get_current_user` and
  `get_current_user_async` with `caplog` at INFO and asserts no record contains
  the token's `sub` — today `services/api/src/dependencies.py:145` and `:363`
  log `f"Claims: {claims}"` at INFO, and prod runs at `LOGGING_LEVEL=INFO`
  (`terraform/modules/ecs/main.tf:303`), so every authenticated request puts
  the Auth0 `sub` (and any profile claims the token carries) in the API log
  group for 30 days (`terraform/modules/ecs/main.tf:236-238`).
- [ ] Fix: drop the line, or log the internal user id at DEBUG after lookup.
- [ ] Privacy policy §2 "Server logs" and `docs/PRIVACY_POLICY_CLAIMS.md` row
  2.26 updated in the same PR (they describe today's behaviour).

## Technical notes

Found while writing privacy policy v1.1 (`pvpol1`), which discloses it
rather than hiding it. It also means a deleted user's Auth0 id stays in
CloudWatch for up to 30 days after deletion — the policy says so. Keep the
100% api coverage pin in mind (`project_api_coverage_100`).

## Status log

- 2026-12-11T19:31 — filed by pvpol1 (privacy policy v1.1).
