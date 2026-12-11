---
hash: iosrel
type: dev
created: 2026-12-11T13:00:00-07:00
title: App Store release runbook and a released-version guard
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
branch: feat/dev-iosrel
---

## Goal

Two gaps in the iOS release mechanics (`docs/APP_STORE_RELEASE.md` §6.1):

1. **Nothing documents the App Store step.** `docs/DEPLOYMENT.md` § iOS stops
   at TestFlight. Submitting for review, choosing manual or phased release,
   and rolling back are all undocumented.
2. **The repo's bump habit breaks after the first release.** The repo bumps
   only the build number (`1.0.64+89` … `+92`). Once a version is live, App
   Store Connect closes that version train and rejects new builds that reuse
   the version name. Nothing in the repo knows which versions have shipped.

## Acceptance criteria

- [ ] `docs/DEPLOYMENT.md` gains an "App Store (public) release" section. It
      covers: from a TestFlight build to submission; manual vs. automatic
      release (manual for v1, so the backend can be watched); phased release
      for updates; what to do on rejection; how to pull a release; and the
      version-train rule.
- [ ] A committed record of released App Store versions (for example
      `app/ios/RELEASED_VERSIONS`, one version name per line, written by
      Leo's release step) plus a CI check. The check fails a PR to `main`
      that changes `app/pubspec.yaml` while its version name is already
      released.
- [ ] The check ships with its negative control as a CI step (memory: "Prove
      the check still bites"): a fixture where the version name *is*
      released must fail.
- [ ] `docs/DEPLOYMENT.md`'s stale lines are fixed in the same PR:
      `deploy.yml` (`:14-16`) does not exist, and "approve in GitHub when
      prompted" (`:23`) has no prompt behind it (`docs/APP_STORE_RELEASE.md`
      §8.2). Keep it to what is true; the decision on adding a real gate is
      `dgate1`.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` §6.1 + §6.4.
