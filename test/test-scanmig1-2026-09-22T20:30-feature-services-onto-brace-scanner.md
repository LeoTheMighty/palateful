---
hash: scanmig1
type: test
created: 2026-09-22T20:30:00-06:00
title: migrate the feature-services silent-catch section onto the brace-matched scanner
from: dev/dev-authrep1-2026-09-22T19:00-auth-path-error-reporting.md
status: done
owner: null
branch: fix/silent-catch-guard
---

## Goal

`tools/no-silent-catch-check.sh` now has two sections with two different
notions of "this catch reports". Section 1 (feature services) keeps the
original 40-line `sed` window; section 2 (`app/lib/core`, added by authrep1)
brace-matches the catch body via `tools/silent_catch_scan.py`.

The window accepts a safe token from a *neighbouring function*, so it passes
catches that swallow. Measured example, confirmed by palateful-4f and by the
scanner: `app/lib/features/shopping_cart/services/shopping_cart_service.dart:358`
is a pure `debugPrint` swallow of the whole WS message dispatch, and it
passes because `ErrorReporter.report(` appears at `:388` inside
`_handleError`. The allowlist's own header admits the cart case passes
"implicitly".

Not done inside authrep1 because switching section 1 turns today's passes
into failures, and each one needs a per-site decision (report it, surface
it, or allowlist it with a rationale) — that is a separate reviewable unit,
not a side effect of the auth work.

## Acceptance criteria

- [ ] Section 1 uses `tools/silent_catch_scan.py` instead of the `sed`
      window. Both sections then agree on what counts as reporting.
- [ ] Every catch the change newly reveals is resolved on its merits —
      reported, surfaced, or allowlisted with a rationale. Specifically
      `shopping_cart_service.dart:358`, the months-broken cart being one of
      Leo's three complaints.
- [ ] `tools/silent-catch-allowlist.txt` parsing is last-colon-anchored,
      like the core baseline reader: `IFS=:` breaks on any path containing a
      colon (see PR #47's `tools/stale-pointer-check.py` for the same bug).
      Today's entries are colon-free, so this is latent, not live.
- [ ] `tools/silent-catch-self-test.sh` gains a fixture per newly-covered
      shape.

## Technical notes

- The scanner already supports this: `--dir app/lib/features` plus a
  `--path-contains /services/` filter reproduces section 1's file set.
- Consider folding both sections into one baseline-style ratchet once they
  share a scanner; the allowlist's `file:lineno` entries rot on every
  refactor, which its own header documents.

## Status log
- 2026-09-22T20:30 — filed from authrep1 (out-of-scope work revealed while widening the guard to core). Blocked-by: —.
- 2026-12-11 — implemented on `fix/silent-catch-guard`. Section 1 now runs `silent_catch_scan.py` over the same file set (found relative to the root, with a 10-file floor); `SAFE_TOKENS` is gone from the shell. Negative control first: the self-test never ran the guard against a planted file, so it passed with the hole open; a new end-to-end section failed 2/2 against the old guard before any fix. Newly revealed catches: `shopping_cart_service.dart:358` and `recipe_book_sync_service.dart:96` both now report; `recipe_book_sync_service.dart:156` (allowlisted, same shape as :358) reports too and its entry is gone. Allowlist parse splits at the first `.dart:` (colon-safe on both sides), requires a rationale, and fails on stale entries. Audit: `feedback_cache_service.dart:38`'s rationale is wrong — the sheet says "Saved" after a failed queue write — kept listed with the finding written beside it, not fixed here.
- 2026-12-11T13:08 — merged as `82f67133` (#143). The finding that outlives it: **the proof suite was pointed at the wrong artifact.** It confirmed `silent_catch_scan.py`, which was already correct, while CI ran the 40-line window; its only runs of the actual guard were against a repo that passes by construction, checking the exit code alone. Recorded in LESSONS.md. Spawned `debug/debug-fbsaved1-…` (feedback sheet false "Saved") and `debug/debug-scanrem1-…` (the 73% of app/lib the guard does not scan, and non-catch handlers).
