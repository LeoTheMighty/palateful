---
hash: scanrem1
type: debug
created: 2026-12-11T13:08:00-07:00
title: the silent-catch guard catches what it claims to, over 27% of app/lib — 231 silent catches and every non-catch error handler sit outside it
from: test/test-scanmig1-2026-09-22T20:30-feature-services-onto-brace-scanner.md
status: ready
owner: null
branch: null
---

## Goal

After scanmig1 (#143, `82f67133`), `tools/no-silent-catch-check.sh` correctly
enforces what it claims: every catch block in `app/lib/features/**/services/`
and (by count ratchet) in `app/lib/core`, `features/auth` and `main.dart`
reports or surfaces its exception. The accurate claim is **"it catches what it
claims to, over 27% of app/lib."** This item is the other 73%, plus one class
no catch scanner can see at all — filed so it is someone's work instead of
something each session rediscovers.

## Measured (2026-12-11, origin/main `82f67133`)

`python3 tools/silent_catch_scan.py --root . --dir app/lib`:

- **284** `.dart` files in `app/lib`; the guard scans **77 (27.1%)**.
- **284** silent catches in all of `app/lib` (the equal counts are a
  coincidence; they are in 99 files). **53** are inside the guarded surface
  (allowlisted or baselined), **231 are outside it, in 81 files**.
- By area: `features/recipes` 97, `features/calendar` 27, `features/admin` 23,
  `features/activity` 18, `features/profile` 14, `features/home` 13.
- Worst files: `profile/profile_screen.dart` 9, `recipes/recipe_detail_screen.dart` 9,
  `calendar/calendar_members_screen.dart` 8, `recipes/add_recipe/bulk_url_import_screen.dart` 8,
  `recipes/add_recipe/import_item_review_screen.dart` 8.

**Error handlers that are not catch blocks** are invisible to any catch
scanner. A grep for `onError:` / `.catchError(` / `runZonedGuarded` finds 10
real handlers in `app/lib` (13 hits; 2 are `ColorScheme.onError` colours and 1 a
`DioExceptionType.connectionError` case). At least four drop errors with no report:

- `app/lib/features/recipe_books/services/recipe_book_sync_service.dart:91`:
  `onError: _handleError`, and `_handleError` sets the error state and
  reconnects without reporting. Every recipe-book WS stream error vanishes.
  Its twin `shopping_cart_service.dart:263` reports.
- `app/lib/main.dart:468`: share-intent stream `onError: (_) {}`.
- `app/lib/features/recipe_books/recipe_book_detail_screen.dart:138`:
  `.catchError((_) => null)`.
- `app/lib/features/recipes/archived_recipes_screen.dart:76`:
  `.catchError((_) => null)`.

The other handlers are untriaged: `core/shake/motion_source.dart:49`,
`core/services/jankstats_bridge.dart:42`, `metrickit_bridge.dart:43` and the
`api_client.dart:41` interceptor.

## Acceptance criteria

- [ ] Decide the surface: either widen the guard (a ratchet like core's,
      since 231 is too many to allowlist and an allowlist that size is the
      same hole with extra steps), or state in the guard's header and
      CLAUDE.md exactly what it does not cover. Silence about scope is how
      "the guard passed" gets read as "the app has no silent catches".
- [ ] Non-catch handlers get a check of their own (or a documented decision
      not to): `onError:` / `.catchError(` callbacks whose body reports nothing.
- [ ] `recipe_book_sync_service.dart:91` resolved on its merits. **Sequence
      before making it loud**: stream errors fire on every connectivity drop
      and every reconnect attempt (backoff capped at 60s), so measure the
      shopping-cart twin's `shopping.websocket/stream` volume in
      `error_logs` first (`audit_errors.py --service client`), then decide
      report / sample / dedupe.

## Technical notes

- Known scanner limits beyond scope: a token present but not reporting the
  caught error (`if (false) ErrorReporter.report(e, …)`, reporting an
  unrelated object) passes; a helper that does report (`_logAndReport(e, st)`)
  is flagged. The core ratchet counts per file, so swapping one silent catch
  for another in the same file passes.
- Any new check ships with an end-to-end proof case that runs the check's own
  bytes against a planted file, and is shown failing first — see LESSONS.md
  "A proof suite pointed at the wrong artifact".

## Status log
- 2026-12-11T13:08 — filed from scanmig1 (#143) at the orchestrator's request: the remainder measured during that work, so it is filed rather than left in a chat report.
