---
hash: fbpurl1
type: debug
created: 2026-12-11T19:30:00-07:00
title: Firebase Performance receives full request URLs, including search text
from: dev/dev-pvpol1-2026-12-11T13:00-privacy-policy-v1-1.md
status: done
owner: unassigned
branch: unassigned
---

## Goal

The HTTP traces the app sends to Firebase Performance carry the same
templated path as Palateful's own latency samples (`/v1/recipes/:id`), with
no query string — not the literal URL.

## Acceptance criteria

- [ ] Repro: a test on `FirebaseHttpMetricInterceptor` that sends a request
  to `/v1/search?q=chicken%20curry` and to `/v1/recipes/<uuid>`, and asserts
  the URL handed to `newHttpMetric` — today it is `options.uri.toString()`
  (`app/lib/core/services/firebase_http_metric_interceptor.dart:49`), the full
  URL with the query and the record id.
- [ ] Fix: build the metric URL from `redactRoute(options.path)` (already used
  by `perf_timing_interceptor.dart:76`) on the API's origin, with no query
  string. Firebase requires an absolute URL, so keep scheme and host.
- [ ] Privacy policy §2 "Firebase Performance" and `ANDROID.md` Block 7 then
  say "with record IDs replaced and no search text"; update
  `docs/PRIVACY_POLICY_CLAIMS.md` row 2.25 in the same PR.

## Technical notes

Found while writing privacy policy v1.1 (`pvpol1`). v1.0 claimed Firebase
received URLs "with the same redaction"; it never did. v1.1 says what the
code does instead (search text included), so the fix narrows a disclosed
behaviour rather than closing an undisclosed one. A UI change: it reaches
users only with a mobile release.

## Status log

- 2026-12-11T19:30 — filed by pvpol1 (privacy policy v1.1).
- 2026-12-18 — moot, closed by pvpol1: deps1 (#172, `a33a8433`; Leo 2026-12-17) removed Firebase Performance from the app. `git grep -i firebase_performance origin/main -- app/` is empty and `firebase_http_metric_interceptor.dart` is gone. Builds already installed keep sending until iship1's build replaces them.
