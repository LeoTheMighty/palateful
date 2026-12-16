---
hash: iship1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Cut the first public iOS release candidate
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
branch: feat/dev-iship1
---

## Goal

This story is the one version bump that carries the whole epic to a phone
(CLAUDE.md § "A UI change is not shipped until it is on a phone"). It
produces a TestFlight build containing every story in the epic, smoke-tests
it on a real iPhone, and hands Leo a build to submit. Submitting and
releasing stay Leo's.

## Acceptance criteria

- [ ] Before bumping, `bff0ea2b`'s missing Xcode Cloud status is explained:
      `docs/APP_STORE_RELEASE.md` Q-A3, answered by Leo (`MANUAL.md`). If
      Xcode Cloud is not firing, the build goes through `bin/prod-ios-deploy`
      (Leo runs it), and the bump is still committed.
- [ ] `app/pubspec.yaml` bumps the **version name** (not just the build
      number) above every App Store Connect version, and the build number
      above App Store Connect's highest. Leo reads both from App Store
      Connect. Never write them from memory.
- [ ] The merged bump produces a TestFlight build. Confirm it with
      `gh api repos/LeoTheMighty/palateful/commits/<sha>/status` and in App
      Store Connect → TestFlight.
- [ ] A smoke test on a real iPhone covers: sign up (Google, Apple, other);
      the AI consent screen with both answers; an import with consent and
      one without; chat gated; Report and Block; **account deletion end to
      end**, then signing in again and getting a fresh account; the share
      extension (`SHARE.md` §2–§4); and push notification permission. Record
      each result in the status log. The memory rule "say which environment
      a result came from" applies.
- [ ] The backend that build talks to is deployed with every backend story in
      the epic (prod deploys on merge with no approval prompt, `§8.2`).
      Verify the deployed image SHA, not the merge.
- [ ] Hand-off to Leo: the build number and the `docs/APP_STORE_LISTING.md`
      pack (`aslist`). Then Leo submits for review (`MANUAL.md`).

## Blocked-by

`ipadf1`, `iospm1`, `stweb1`, `aicns2`, `ugcrb2`, `pvpol1`, `pvnote1`,
`aslist`, `asshot`, `iosrel`, `feat/account-deletion`, and `deployord1` (store
sign-ups must not land in the deploy window before a migration runs).

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` Phase E.
- 2026-12-11T21:00 — pvpol1: added `pvnote1` (in-app privacy-policy update notice) as a blocker. Leo chose an in-app notice for policy §9, so this release must carry it, and privacy policy v1.1 goes live with this release.
- 2026-12-16T10:30 — blocked-by `deployord1` added by the account-deletion session at the orchestrating session's request: a merge rolls the API before its migration, and first sign-ins 500 in that window.
