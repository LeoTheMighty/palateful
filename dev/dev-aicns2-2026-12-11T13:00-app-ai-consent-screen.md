---
hash: aicns2
type: dev
created: 2026-12-11T13:00:00-07:00
title: App — one AI-consent screen, a settings toggle, and gated AI entry points
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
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

- [ ] New users: a consent step in the onboarding flow
      (`app/lib/features/onboarding/`, routed from
      `app/lib/core/router/app_router.dart:187-209`). Existing users who have
      not been asked: shown once at launch, and never again after any answer.
- [ ] Both buttons are equally prominent: no pre-checked box, no "continue
      means yes". The copy names OpenAI and Anthropic and links `/privacy`.
- [ ] Declining leaves the app usable. Every AI entry point (chat, the AI
      import paths `aicns1` lists, smart search) shows a short explanation
      with a path to Settings instead of failing. Use the
      typed error from `aicns1`. No generic "something went wrong".
- [ ] A Settings toggle (profile screen) shows the current state and lets the
      user withdraw or grant consent.
- [ ] Widget tests for: the onboarding step, the existing-user prompt
      appearing exactly once, the declined state at each gated entry point,
      and the toggle.
- [ ] Tested on a real iPhone (TestFlight) as part of `iship1`'s smoke.
      Consent UI is exactly what App Review will tap.
- [ ] No `app/pubspec.yaml` change (ships with `iship1`).

## Technical notes

- **Rebase warning:** shake-to-report (workstream f89791) is mid-flight in
  `app/lib/main.dart` and `app/lib/core/router/app_router.dart`. Expect to
  rebase.
- Reuse the existing onboarding screen structure
  (`onboarding_notification_permission_screen.dart` is the closest pattern);
  do not build a new modal framework.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` B5.
