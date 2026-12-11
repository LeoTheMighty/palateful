---
hash: lndlk1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Landing page links to the live App Store listing
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
branch: feat/dev-lndlk1
---

## Goal

`app/web-landing/index.html:34,153` links `https://apps.apple.com/app/palateful/id000000000`,
a placeholder. Lines 35 and 154 link a Play package, `app.palateful`, which
is not the app's package (`com.palateful.palateful`). And `/` currently
serves the Flutter shell, not this landing page (probed 2026-12-11).

## Acceptance criteria

- [ ] The iOS button links the real App Store URL. Leo copies the app id
      from App Store Connect once the app is live; never write it from
      memory.
- [ ] The Android button is hidden or reads "coming soon" until Play is
      live (Android on hold). It must not link a wrong package.
- [ ] Record whether `app/web-landing/` is meant to be served at `/`, and if
      so, why it is not. Fixing the serving is in scope only if it is a
      one-line config change. Otherwise, file it.

## Blocked-by

`iship1`, and the app being live on the App Store.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` D6.
