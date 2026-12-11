---
hash: asshot
type: dev
created: 2026-12-11T13:00:00-07:00
title: iPhone App Store screenshots, reproducible from the repo
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
branch: feat/dev-asshot
---

## Goal

There are no App Store screenshots. Apple's spec page (retrieved 2026-12-11)
lists "iPhone with Dynamic Island (medium display)" (1206×2622 or
1179×2556) as required in its introduction, while its table scales smaller
sizes from the large display (1320×2868 or 1290×2796). Capture both to be
safe. iPhone-only (`ipadf1`) means no iPad set.

## Acceptance criteria

- [ ] Five portrait scenes from the pos-5 brief
      (`_bmad-output/implementation-artifacts/pos-5-app-store-and-play-console-listing-assets.md` §C),
      each at **1320×2868** and **1206×2622**, PNG, **no alpha channel**
      (`sips -g hasAlpha` prints `no`). Committed under
      `app/ios/store-assets/screenshots/`.
- [ ] **Captions contain no pricing** (Leo, 2026-12-11). Rewrite pos-5's
      "Free forever — unlimited." and scene 5's "Free forever.
      Founder-funded." so they keep the meaning without the price claim.
      Scene 5 can show a different surface if "Why we're free" cannot be
      captioned without it.
- [ ] Seeded with realistic demo content, never real users' data, and the
      same content the review demo account will have (`MANUAL.md`).
- [ ] A script or `integration_test` driver reproduces the captures. Its
      README records the device/simulator, the build, and the commands. A
      re-capture after a UI change is one command, not an afternoon.
- [ ] Captured from a release build that includes the final UI of
      `aicns2`/`ugcrb2` wherever those surfaces appear in a scene.

## Technical notes

- **The local iOS simulator build is broken** (memory: "Xcode 26.3 here finds
  no eligible sim destination on any branch; device build is the
  substitute"). Either fix the destination problem first or capture from a
  physical iPhone and resize. Say which in the PR.
- Overlay styling: pos-5 §C (brand brown `#8B5A3C`, ink `#1C1612`, tint
  `#F3EAE1`).

## Blocked-by

`ipadf1`.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` D3.
