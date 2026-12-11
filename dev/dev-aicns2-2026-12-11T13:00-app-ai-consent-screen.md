---
hash: aicns2
type: dev
created: 2026-12-11T13:00:00-07:00
title: App — one AI-consent screen, a settings toggle, and gated AI entry points
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: done
owner: /devx-session_01Dd56uBTcaFzdbXjq8eoG6c
branch: feat/dev-aicns2
---

## Goal

This is the user-facing half of `aicns1`. It shows **one** screen that names
who gets the data (OpenAI, Anthropic), what they get (recipe text and photos
you import, chat messages, recipe text for search), and why. The user
explicitly chooses Allow or Not now. New users see it in onboarding;
existing users see it once at first launch after the update. Settings can
change the choice later.

## Acceptance criteria

- [x] New users: a consent step in the onboarding flow
      (`app/lib/features/onboarding/`, routed from
      `app/lib/core/router/app_router.dart` — `/onboarding/ai-consent`, after
      the notifications step). Existing users who have
      not been asked: shown once at launch, and never again after any answer
      (`resolveAuthRedirect`, driven by the server's `needs_prompt`).
- [x] Both buttons are equally prominent: no pre-checked box, no "continue
      means yes". The copy names OpenAI and Anthropic and links `/privacy`.
- [x] Declining leaves the app usable. Every AI entry point (chat, the AI
      import paths `aicns1` lists, smart search) shows a short explanation
      with a path to Settings instead of failing. Use the
      typed error from `aicns1`. No generic "something went wrong".
      Inventory: `docs/AI_CONSENT.md` § The app.
- [x] A Settings toggle (profile screen) shows the current state and lets the
      user withdraw or grant consent.
- [x] Widget tests for: the onboarding step, the existing-user prompt
      appearing exactly once, the declined state at each gated entry point,
      and the toggle. (`app/test/features/ai_consent/`,
      `app/test/core/ai_consent/`, `app/test/core/router/ai_consent_redirect_test.dart`.)
- [ ] Tested on a real iPhone (TestFlight) as part of `iship1`'s smoke.
      Consent UI is exactly what App Review will tap.
- [x] No `app/pubspec.yaml` change (ships with `iship1`).

## Technical notes

- **Rebase warning:** shake-to-report (workstream f89791) is mid-flight in
  `app/lib/main.dart` and `app/lib/core/router/app_router.dart`. Expect to
  rebase.
- Reuse the existing onboarding screen structure
  (`onboarding_notification_permission_screen.dart` is the closest pattern);
  do not build a new modal framework.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` B5.
- 2026-12-11T18:10 — claimed by /devx-session_01Dd56uBTcaFzdbXjq8eoG6c in worktree `palateful-worktree-feat-dev-aicns2`, branch `feat/dev-aicns2` based on `feat/dev-aicns1` (PR #153) so the endpoint and typed errors exist. Claim recorded in-branch, not pushed to `origin/main` (every main push deploys; Leo merges).
- 2026-12-11T18:10 — phase 2: spec ACs direct (v2 native); 7 ACs; workstream=none; red-artifacts=none. Read `docs/AI_CONSENT.md` (aicns1's inventory) and epic locked decision 4; one screen, not a flow.
- 2026-12-11T20:30 — phase 3: `app/lib/core/ai_consent/ai_consent.dart` (state model, typed 320/321 decoding, `kAiConsentDisclosureVersion = "2026-12-11"`); AuthService carries `aiConsent` from `/me` (3 read sites in `main.dart`); `resolveAuthRedirect` gains `aiConsentNeedsPrompt` → `/ai-consent?return=…`; routes `/onboarding/ai-consent` (after notifications) and `/ai-consent`; `features/ai_consent/` = screen, controller (PUT), gate helpers, Settings tile. Gated: profile AI-assistant tile, chat send (+ SSE `code`), photo/audio/video screens (banner + pre-check + typed 403), receive landing (new `ReceiveErrorCode.aiConsentRequired`, coordinator maps 320), url/share/bulk link imports (403 up front; item `error_code` after), Imports-tab Retry (snackbar), search notice. E2E: `grantAiConsentIfPrompted` in `helpers.dart`, called in all 8 flows. `tools/copy-grep-allowlist.txt` renumbered (profile_screen 872→887). Tests: 68 new (model, redirect rule, screen ×3 modes, once-only with a fake server + negative control, each gated surface, toggle). Mutation check: dropping the `needsPrompt` term in the redirect fails 8 tests; dropping the controller's state write fails 7.
- 2026-12-11T20:30 — observed, pre-existing, NOT fixed here: `integration_test/07_ai_chat_test.dart` taps a Home tooltip "AI Assistant" that commit 5e74b953 (bugs-home-1) removed; the only chat entry left is the admin-only Profile tile, and the e2e user is not admin. 07 fails before consent matters. The consent helper is in place for when it is re-pointed.
- 2026-12-11T21:05 — phase 4: single-pass adversarial review of the diff against the 7 ACs (no subagent tool in this session), plus the two mutation checks above. 6 findings (0 HIGH, 3 MED, 3 LOW), ALL fixed in place — most load-bearing: the consent screen's buttons sat below the 800×600 test viewport, so every tap in the first test run missed and 12 "green-looking" assertions were really testing nothing (fixed with `ensureVisible` before tap, and the tests then failed for real reasons until the code matched). Others: `PhotoCaptureScreen` asserts when `recipeBookId` is not in the fetched books (test data aligned, not production); an unused import I had added to the video screen; three analyzer infos in the test support file; receive-card copy "Importing this uses AI" → "This import uses AI"; snackbar assertions raced the 300 ms route transition (two Scaffolds show one SnackBar — settle longer). Re-review clean.
- 2026-12-11T21:05 — phase 5 (local, this worktree): `flutter test` whole suite **1877 passed, exit 0**; `flutter analyze` 165 findings, none in new code and none new in touched code (one pre-existing `use_build_context_synchronously` at profile_screen.dart:586 is in `_exportCollection`, not this diff); `bash tools/no-silent-catch-check.sh` OK; `copy-grep-guard.sh` OK after renumbering; `stale-pointer-check.py` OK; `no-cook-chat-check.sh` OK. No `app/pubspec.yaml`, `app/android/`, `app/ios/` change. Not run: e2e (`07` is pre-existing broken, above) and a device build.

- 2026-12-11T21:20 — phase 7: PR https://github.com/LeoTheMighty/palateful/pull/155 opened against main from `feat/dev-aicns2` (based on `feat/dev-aicns1`). Hold in the body: land with or right after #153, rebase onto main after #153 squash-merges. NOT merged by this session (Leo merges palateful PRs).
- 2026-12-11T21:50 — phase 7: CI success at head `0cc5142d` — devx-ci (run 48885406762), CI & Deploy (run 48885406787); PR #155 `mergeable: MERGEABLE`. Hold stands: merge with or right after #153, rebase after its squash.
- 2026-12-11 — merged to `main` as `e8ae8b37` via PR #155. Status flipped here by the orchestrator, not the owning session: `devx devx-helper claim`'s done-step pushes to `origin/main`, which is a production deploy, so every session correctly refused to run it.
