---
hash: fbsaved1
type: debug
created: 2026-12-11T13:08:00-07:00
title: the feedback sheet says "Saved" when the offline queue write failed — the feedback is gone
from: test/test-scanmig1-2026-09-22T20:30-feature-services-onto-brace-scanner.md
status: ready
owner: null
branch: null
---

## Goal

`FeedbackCacheService.queueFeedback`
(`app/lib/features/profile/services/feedback_cache_service.dart:38`) catches
any failure, `debugPrint`s it (stripped in release) and returns normally.
Both callers in `app/lib/features/profile/widgets/feedback_sheet.dart`
(`:106` offline path, `:130` failed-send fallback) then call
`onComplete(false)`, and `profile_screen.dart` shows **"Saved — we'll send
it when you're back online."** So a failed queue write loses the user's
feedback behind a false confirmation. The user has no reason to retry, and
nothing reaches Crashlytics or `error_logs`.

**Why it matters now:** this sheet is where the shake-to-report workstream
(plan f89791, shk101–shk106) sends every non-admin user. Several phases of
that feature deliver users to a sheet that can claim it saved a message it lost.

Found by reading code during the scanmig1 allowlist audit, **not observed in
production**: a swallowed catch leaves no record to look for. It is reachable
when the SharedPreferences write throws (e.g. web storage refused). A corrupt
queue string would also make every later `queueFeedback` throw: the
`jsonDecode(...) as List` cast fails, and `getPendingFeedback` (`:53`)
returns `[]`, so the queue never flushes or self-heals. No current writer
produces one.

## Acceptance criteria

- [ ] The sheet tells the truth: a failed queue write is not reported to the
      user as "Saved". (Surface it: snackbar / keep the sheet open with the
      text intact.)
- [ ] The failure is reported (`ErrorReporter.report`), and the
      `feedback_cache_service.dart:38` allowlist entry in
      `tools/silent-catch-allowlist.txt` is deleted in the same commit. The
      guard fails a stale entry, so it will insist.
- [ ] A test drives a throwing cache through the sheet and asserts the user
      does not see "Saved".
- [ ] Decide `:53` (corrupt queue → `[]` forever) and `:64` (failed clear →
      re-sends) on their merits while in the file.

## Technical notes

- Do not "fix" this by only adding a report to the catch: that turns the
  silent-catch guard green while the false "Saved" stays. This is why
  scanmig1 left the entry listed with the finding written beside it.
- UI change → owes a version bump in the release that carries it (CLAUDE.md
  "A UI change is not shipped until it is on a phone").

## Status log
- 2026-12-11T13:08 — filed from the scanmig1 (#143) allowlist audit at the orchestrator's request.
