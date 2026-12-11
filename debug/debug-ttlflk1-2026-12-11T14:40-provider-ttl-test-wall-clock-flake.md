---
hash: ttlflk1
type: debug
created: 2026-12-11T14:40:00-07:00
title: "provider_ttl_test: `timer fires revalidate on every maxAge interval` flakes under load (wall-clock timing)"
from: dev/dev-ipadf1-2026-12-11T13:00-iphone-only-device-family.md
spawned: []
status: ready
owner: null
branch: null
---

## Goal

`app/test/core/state/provider_ttl_test.dart` ("timer fires `revalidate` on
every maxAge interval", line 57) passes deterministically regardless of
machine load.

Observed 2026-12-11 in the `ipadf1` worktree during a full `flutter test`
run (1806 passed, this one failed; no Dart file was changed by that story):

```
Expected: a value greater than or equal to <3>
  Actual: <1>
three revalidation ticks should have fired in 80ms with a 20ms maxAge
test/core/state/provider_ttl_test.dart 77:7
```

Re-run alone immediately afterwards: `+5: All tests passed!`. The test
schedules a real 20 ms periodic timer and then `await Future.delayed(80 ms)`
on the wall clock, so a loaded host (the full suite runs test files in
parallel; an Xcode build had just finished on the same machine) can starve
it to one tick.

## Acceptance criteria

1. The test drives time with `fake_async` (`FakeAsync().run` + `elapse`) or
   `tester.pump` with a fake clock, not `Future.delayed` on the wall clock —
   or, if the timer under test cannot be faked, the test is tagged so it is
   excluded from the parallel run and says why.
2. The negative control still fails: with the periodic timer disabled the
   assertion goes red (prove the check still bites).
3. Ten consecutive full `flutter test` runs on a loaded machine are green on
   this file.

## Technical notes

- `keepAliveWithTtl` lives in `app/lib/core/state/` (see
  `app/lib/core/state/README.md`). Check whether it takes an injectable
  timer factory; if not, adding one is the smallest fix.
- Sibling tests in the same file (`maxAge must be positive`, etc.) are not
  timing-based and are unaffected.

## Status log
- 2026-12-11T14:40 — filed from `ipadf1` phase 5 (local gate): one
  wall-clock flake in an unrelated file; passed on isolated re-run.
