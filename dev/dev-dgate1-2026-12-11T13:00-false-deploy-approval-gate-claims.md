---
hash: dgate1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Deploy comments claim an approval gate that does not exist
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
branch: feat/dev-dgate1
---

## Goal

`gh api repos/LeoTheMighty/palateful/environments/production` returns
`"protection_rules": []` (re-read 2026-12-11). Several files say otherwise:

- `.github/workflows/ci.yml:8-10`: "every deploy-touching job sets
  `environment: production`, so GitHub's required-reviewer gate on that
  environment applies — nothing reaches AWS without approval."
- `.github/workflows/force-deploy.yml:11-13`: the same claim.

The five `ci.yml` deploy jobs (`deploy-web`, `deploy-images`,
`terraform-prod`, `run-migrator`, `deploy-services`) run on every push to
`main` with no approval. A comment that asserts a gate which does not exist
is worse than no comment, because readers check it instead of the
environment.

## Decision needed first (`INTERVIEW.md`)

Adding a reviewer to `production` is **not** the fix: `MANUAL.md` §
"Re-check the `production` environment before adding any reviewer to it"
explains it would stall `deploy-freshness`. The options:

- **A** — give deploy jobs their own environment with Leo as required
  reviewer, leaving `production` ungated for `deploy-freshness`;
- **B** — keep deploys unattended and make every comment say so.

## Acceptance criteria

- [ ] Whichever option Leo picks, no file in the repo claims a gate that the
      GitHub API does not show. A CI check compares each workflow's gate
      claim with the environment's actual `protection_rules` (read-only API)
      and fails on a mismatch, with a negative control.
- [ ] Option A only: the deploy environment exists with the required
      reviewer (Leo creates it; `MANUAL.md`), and the deploy jobs use it.
      `deploy-freshness.yml` still runs unattended; prove it with one
      scheduled run.
- [ ] `promote-android.yml:13-15` makes the same claim. It is **out of
      scope** while Android is on hold; leave a pointer in the Android
      section of `docs/APP_STORE_RELEASE.md`.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` §8.2
  (orchestrator-confirmed 2026-12-11).
