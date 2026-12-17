---
hash: iship1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Cut the first public iOS release candidate
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: in-progress
owner: /devx (orchestrator-dispatched tab, worktree palateful-worktree-feat-dev-ugcrb1)
branch: feat/dev-iship1
---

## Goal

This story is the one version bump that carries the whole epic to a phone
(CLAUDE.md § "A UI change is not shipped until it is on a phone"). It
produces a TestFlight build containing every story in the epic, smoke-tests
it on a real iPhone, and hands Leo a build to submit. Submitting and
releasing stay Leo's.

## Acceptance criteria

Split 2026-12-17 into two parts (status log). Part A is the TestFlight build
and needs no web page or store listing. Part B is submission, and keeps the
Blocked-by entries that only submission needs.

### Part A: the TestFlight build and the device smoke

- [ ] Before the bump merges, `bff0ea2b`'s missing Xcode Cloud status is
      explained: `docs/APP_STORE_RELEASE.md` Q-A3, answered by Leo
      (`MANUAL.md`). If Xcode Cloud is not firing, the build goes through
      `bin/prod-ios-deploy` (Leo runs it), and the bump is still committed.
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

### Part B: submission

- [ ] Hand-off to Leo: the build number and the `docs/APP_STORE_LISTING.md`
      pack (`aslist`). Then Leo submits for review (`MANUAL.md`).

## Blocked-by

**Part A (the TestFlight build):** `ipadf1`, `iospm1`, `aicns2`, `ugcrb2`,
`iosrel`, `feat/account-deletion`, then `uiscn1` (#169 `084bd848`) and
`deps1` (#172 `a33a8433`). All merged; this story's bump merges last, so
build 1 carries them (status log, 2026-12-17).

**Part B (submission):** Part A, plus `stweb1`, `pvpol1` and `asshot`
(`asshot` needs Part A's build on a device). `aslist` (#166) and `deployord1`
(#167, store sign-ups must not land in the deploy window before a migration
runs) have merged.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` Phase E.
- 2026-12-16T10:30 — blocked-by `deployord1` added by the account-deletion session at the orchestrating session's request: a merge rolls the API before its migration, and first sign-ins 500 in that window.
- 2026-12-17 — claimed on `feat/dev-iship1`. The claim rides in the PR, not
  in a push to `main`, because every push to `main` deploys.
- 2026-12-17 — split into Part A (the TestFlight build and the device smoke)
  and Part B (submission), at the orchestrating session's request. Reason:
  `asshot` needs the app on a device, and the only way onto a device is this
  story's TestFlight build, so the Blocked-by list was a cycle. `stweb1`,
  `pvpol1` and `aslist` are needed at submission, not to build, and so is
  `deployord1` (store sign-ups). Those five stay on Part B.
- 2026-12-17 — Part A's Blocked-by verified merged into `origin/main` with
  `gh pr view` and `git merge-base --is-ancestor`: ipadf1 #148 `113f250b`,
  iospm1 #157 `30b33ef8`, iosrel #156 `cd6d8787`, aicns2 #155 `e8ae8b37`,
  ugcrb2 #164 `b6cafc5b`, account deletion #152 `bad939de`.
- 2026-12-17 — Xcode Cloud evidence (GitHub API, read-only). The last
  `palateful | Prod Deploy` status is on `c1d17843` (2026-09-25, success,
  plus an `xcode-cloud` check-run). The two `app/pubspec.yaml` commits since,
  `bff0ea2b` and `e31f386c`, have no status, only an empty `xcode-cloud`
  check suite stuck at "queued". So the GitHub App is still installed, but
  no build reported back. On the five builds that did report, the first
  `pending` status arrived 5–9 s after the push, and builds took 4–83 min.
  Relayed by the orchestrator, NOT VERIFIED here: Leo read App Store Connect,
  and builds are listed and recent ones succeeded. If so, the likely cause is
  that reporting to GitHub broke, and the post-merge watch can end SILENT
  even when the build succeeds. Leo's read of Xcode Cloud → Builds settles it.
- 2026-12-17 — backend (Part A, last AC): CI & Deploy run 49880293074 on
  `bad939de`. Its `deploy-services` job log shows `palateful-api-prod` and
  `palateful-worker-prod` task definitions on `:bad939defc33…` images, and
  `services-stable` reached. Every backend story in the epic is an ancestor
  of `bad939de`. The run on `b6cafc5b` (#164, app only) skipped the backend
  deploy. What is running in prod now is NOT VERIFIED: that needs a prod
  read, which is Leo's.
- 2026-12-17 — bump `1.0.64+92` → `1.0.65+93`. `ios-version-train` passes
  (the record is empty). Negative controls with a copied record:
  `REFUSE train-closed` with `1.0.65` recorded, and `REFUSE below-released`
  with `1.0.66` recorded. App Store Connect's highest version name and build
  number are NOT VERIFIED: Leo reads them before the merge (Part A, AC 2).
  `1.0.65` has never been in `app/pubspec.yaml`'s history. The repo's
  highest build number is `+92`.
- phase 2: spec ACs direct (v2 native); 6 ACs (5 in Part A, 1 in Part B);
  workstream=none; red-artifacts=none.
- phase 4: single-pass adversarial review of a 3-file diff (the version
  line, this spec, iship1's DEV.md row); 2 findings, both fixed in place.
  The split date was first written as the previous day. The test plan's
  menu labels were paraphrased, now the exact strings ("Report @…",
  "Block @…", "Smart search is off — showing exact matches only.").
  Re-review clean.
- phase 5: local gates. `ios-version-train` PASS, its self-test passes, and
  both negative controls refuse. `stale-pointer-check` passes.
  `flutter build ios --release --no-codesign` (Xcode 26.3, this Mac) exits 0.
  The built `Info.plist` of Runner and `PalatefulShare.appex` reads
  `1.0.65` / `93`, with `UIDeviceFamily` 1 and no
  `UIApplicationSceneManifest` (the legacy lifecycle, so the Xcode 27 pin
  matters). `git status` after the build shows only this PR's three files.
  The Xcode Cloud watch passes 8/8 known-answer cases (PR body). Not run on
  a device.
- 2026-12-17 — order changed (Leo, relayed by the orchestrating session):
  Xcode Cloud will not be pinned to 26.x, so the first TestFlight build is
  made with Xcode 27. This bump therefore merges after `deps1` and then
  `uiscn1`. Without `uiscn1` an Xcode 27 build installs and quits on launch.
  The PR rebases once both land and depends on them only through that
  rebase. After it, the local no-codesign build should show a
  `UIApplicationSceneManifest` in the built `Info.plist`; today there is
  none. Added `deps1` and `uiscn1` to Part A's Blocked-by. The PR's
  TestFlight test plan now carries their device checks too.
- 2026-12-17 — PR #165 opened against `main` at `57e39aa6`. Not merged:
  the orchestrator merges it after `deps1` and `uiscn1`, once this branch is
  rebased onto them.
- 2026-12-17 — merged `origin/main` (`a33a8433`: uiscn1 #169, deps1 #172,
  #168, #170, #171); clean, no conflicts. Part A's Blocked-by is now fully
  merged. Rebase checks:
  - `flutter build ios --release --no-codesign` with Flutter 3.50.3 (on
    PATH for this command only) and Xcode 26.3: exit 0, no UIScene warning.
  - The built `Info.plist` of Runner and `PalatefulShare.appex` reads
    `1.0.65` / `93`. `UIApplicationSceneManifest` is present
    (`Runner.SceneDelegate`). There is no microphone or speech key, and
    `UIDeviceFamily` is `[1]`.
  - `git status` after the build shows only this story's two bookkeeping
    files.
  - `ios-version-train`, `ios-uiscene-check` and `stale-pointer-check` pass.
- 2026-12-17 — SPM fallback checked. Flutter 3.50.3 rejects the old
  `disable-swift-package-manager: true` key: `flutter pub get` exits 1, which
  would break Xcode Cloud's post-clone step. The working key is
  `flutter: config: enable-swift-package-manager: false`. In a throwaway copy
  of this branch with that key, `pod install --repo-update` (this Mac's CDN
  index predated Firebase 12.19.3) and the 3.50.3 release build both exit 0,
  and the app reads 1.0.65 (93) with the share extension and the scene
  manifest. The fallback rewrites `Podfile.lock` and `project.pbxproj`
  (CocoaPods' `[CP] Copy Pods Resources` phase) and deletes both
  `Package.resolved` files, so it ships as a five-file PR. Recorded in PR
  #165's body.
- 2026-12-17 — test plan rebuilt as one list: 24 steps that fold uiscn1's
  `docs/UISCENE_DEVICE_CHECKLIST.md` rows (a)–(g) and deps1's 11-step
  checklist (#172) into this story's smoke, with duplicates merged. deps1
  step 11 (the Next Meal widget) can't be run, because PalatefulWidgets has
  no Xcode target (`NOTIFICATIONS.md` §7, #170).
