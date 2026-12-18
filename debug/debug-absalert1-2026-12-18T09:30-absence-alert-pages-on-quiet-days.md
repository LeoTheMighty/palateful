---
hash: absalert1
type: debug
created: 2026-12-18T09:30:00-07:00
title: The absence alert pages when nobody is signed in, and missed its own baseline for three weeks
from: dev/dev-absal1-2026-09-22T19:00-absence-alert-expected-telemetry.md
status: in-progress
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/debug-absalert1
---

## Goal

`absence-alert.yml` pages only when the client error mirror's silence means
the mirror broke. When too few signed-in clients ran for silence to mean
anything, it says "can't judge" as a notice: not a page, and not a green
that claims the mirror works. Its log reads see every match in the window,
not one page of them.

## Acceptance criteria

- [x] Repro: the page of 2026-12-18 and the 40 green runs before it,
  explained from the workflow's logic and its run logs (see Evidence).
  Both are reproduced against `origin/main`'s workflow by
  `tools/absence-alert-self-test.sh` with `ABSENCE_ALERT_WORKFLOW=`.
- [x] Root cause documented with evidence: two defects, below.
- [x] Fix plus regression checks. The self-test covers the three verdicts
  (pages, can't judge, green), the two real days as fixtures, the
  CLI's real output formats, and five mutants that must each fail their
  case. All of it runs in CI `lint` on
  every PR.
- [ ] After merge, the orchestrator confirms in prod that the three log
  patterns match real lines (commands below). A session cannot read prod.

## Evidence

What fired: run 50270870329 (scheduled, 2026-12-18 09:55Z) published "[palateful]
client telemetry went silent" to `palateful-prod-alerts`. The orchestrator
read `/ecs/palateful-api-prod` the same day: `/v1/users/me/client-errors`
was called on one day in 25, 2026-11-25, 9 times, and never since.
Non-health `/v1/*` traffic is 2-26 requests a day, and the last 3 days held
essentially no signed-in use.

Every run's telemetry verdict, read from the GitHub run logs (no prod
read):

| Runs (step time, UTC) | Verdict printed | What was true |
|---|---|---|
| 11-20 11:59 … 11-25 13:18 (11 runs) | inert: "no hits in 25d either" | not checked |
| 11-25 23:44, 11-26 12:58, 11-26 23:57 | "Client mirror active" | true: the 11-25 hits are inside the 3-day window |
| 11-27 12:54 … 12-17 19:53 (40 runs) | inert: "no hits in 25d either" | **false**: every one of these 25-day windows contains 11-25 |
| 12-18 09:56 (run 50270870329) | paged: "seen in the last 25d but not in the last 3d" | the reading was true, but the verdict was wrong: nobody signed in |

The window arithmetic is correct. `$(( ($(date +%s) - N * 86400) * 1000 ))`
is N days back in milliseconds, and both windows sit inside the log
group's 30-day retention. The two defects:

1. **It read one page.** `count_hits` called `aws logs filter-log-events
   --limit 1 --no-paginate`, which makes one API call and returns one page.
   The FilterLogEvents API reference says: "A returned page might only be
   partially full, or even empty… Partially full or empty pages don't
   necessarily mean that pagination is finished." The 11-27 12:54 and
   23:39 runs even missed the hits inside their 3-day windows, which start
   11-24 12:54 and 11-24 23:39. The 11-26 23:57 run, whose window started
   earlier, found them. So whether one page reached them was not a
   function of the window. That is why 12-16 and 12-17 passed. On 12-18
   the first page happened to reach 11-25, the 3-day window really was
   empty, and the check paged.
2. **Silence was judged without traffic.** Even reading correctly, the old
   logic pages on every run from about 11-28 until the 11-25 hits leave the
   25-day window (about 12-20): roughly 45 pages. Its only inputs were
   "seen in 25 days" and "not seen in 3", and on an app with no signed-in
   use a working mirror is silent too. Fixing only the first defect would
   have turned 40 silent greens into about 45 pages.

## Fix

`.github/workflows/absence-alert.yml`:

- `count_events` follows `nextToken`. It drops `--no-paginate` and passes
  `--max-items <cap>`, so the CLI keeps paging and stops at the cap. It
  counts from `--output json` with `jq -s` over every document the CLI
  prints, never from `--query ... --output text`, which printed two lines
  on aws-cli 2.11.21 (see the status log entry for 11:20). No output, or
  output that is not a filter-log-events result, is `QUERY_FAILED`. The
  run log prints `aws --version`.
- When the mirror is silent after a baseline and the API is up, it counts
  **signed-in native app foregrounds** in the same 3-day window: `POST
  /v1/users/me/push-tokens` answered 200. Fewer than
  `MIN_PUSH_REGISTRATIONS` (3) gives the "can't judge" notice: not
  published, does not fail the job, and says it is not a claim that the
  mirror works. The verdict also goes to the step summary.
  - **Why this signal.** A signed-in native app with push allowed sends this
    request on every cold start and every return to the foreground
    (`app/lib/main.dart` → `PushNotificationService.ensureRegistered` →
    `_registerTokenWithBackend`, not deduplicated). The same call logs four
    breadcrumbs around it (entered, status, granted, completed), and
    `ErrorReporter.log` mirrors each one (`error_reporter.dart`, the
    `nav.` filter aside). So with a working mirror, each registration comes
    with four mirror POSTs whether or not anything failed.
  - **Web cannot count toward it.** Web never registers (push is
    native-only), and the route needs a token, so neither web use nor
    anonymous traffic can add to this count.
  - **`GET /v1/users/me` is context only.** The count of 200s there (all
    signed-in fetches, any platform) is printed but decides nothing.
    Counting it instead is the "web would page" mutant below.
  - **Why 3.** The breadcrumb POSTs are fire-and-forget with a 3 s timeout,
    while the registration is awaited. One foreground on a bad network can
    lose all four, but losing all twelve across three foregrounds is not a
    blip. 11-25's 9 mirror POSTs are about two foregrounds. Today's count
    is about 0.
- **A log-format canary.** Before trusting a low count, it checks for
  `"GET /v1/health HTTP/1.1" 200 OK` in the last hour (the ALB checks every
  60 s). If none is found while the API answers, the access log changed
  shape, and the run fails as "could not run". Otherwise a blind count
  would read as a quiet day.
- **Drills.** `simulate-silence` keeps its promise: it pages. It now
  simulates traffic at the floor too. The new `simulate-mirror-silent`
  pretends only the mirror is silent and uses the REAL traffic and canary
  reads, so it shows what verdict today's prod would get.
- **Job timeout.** `timeout-minutes: 15`, because reads now page.
- **Route pins** in `tools/absence-alert-self-test.sh`. They assert that the
  counted paths exist in the API router and in the app's `ApiClient`, that
  `ErrorReporter.log` still mirrors, and that `ensureRegistered` still logs.
  If any of those changes, a count reads 0 forever, which means "can't
  judge" forever. A throwaway copy with the push-token route renamed fails
  the pin.

The counted line shapes come from uvicorn 0.34.3's real `AccessFormatter`,
rendered from the api venv: `INFO:     <ip>:<port> - "POST
/v1/users/me/push-tokens HTTP/1.1" 200 OK`. A 401, another status, or a
sub-path does not match. CloudWatch ANDs the quoted terms, and each must
match exactly (Filter pattern syntax, "Match exact phrases").

## Verification after merge (orchestrator; reads prod)

The one assumption no session can check is that prod's log lines have
uvicorn's default shape. Each of these is read-only:

```bash
aws --version          # record it: the text-mode output of this CLI changed the answer once
G=/ecs/palateful-api-prod
ago() { echo $(( ($(date +%s) - $1) * 1000 )); }
# Same form as the workflow's count_events: JSON out, counted by jq over every
# document. NOT `--query ... --output text`: with --max-items, aws-cli 2.11.21
# printed "240\n0" (count, then 0 for the NextToken stub).
n() { aws logs filter-log-events --log-group-name $G --start-time "$1" \
        --filter-pattern "$2" --max-items "$3" --output json \
      | jq -s '[.[] | (.events // [])[]] | length'; }
n "$(ago 3600)"    '"GET /v1/health HTTP/1.1" "200 OK"' 1                   # canary: expect 1
n "$(ago 259200)"  '"POST /v1/users/me/push-tokens HTTP/1.1" "200 OK"' 1000  # native, 3 days
n "$(ago 259200)"  '"GET /v1/users/me HTTP/1.1" "200 OK"' 1000              # signed-in, 3 days
n "$(ago 2160000)" '"/v1/users/me/client-errors"' 1                        # 25-day baseline, all pages: expect 1 until ~12-20
```
Each line must print exactly one number.

The native and signed-in counts should agree with an independent count of
the same lines (Logs Insights or the console). If the canary prints 0, the
patterns are wrong for prod; do not merge until that is understood.

Then `gh workflow run absence-alert.yml -f simulate-mirror-silent=true`.
Expect a "can't judge" notice carrying the real counts and a green job.
Nothing should go to SNS unless the native count is 3 or more (then it
pages: that is the drill). If the canary is 0 it will say "could not run"
and publish that.

Scheduled runs after merge: "can't judge" until the 11-25 hits leave the
25-day window (about 12-20), then "inert — no baseline", unless a native
client calls the mirror.

## Status log

- 2026-12-18T09:30 — filed from the orchestrator's relay of run 50270870329.
  Run-log verdicts for all 55 runs since 11-20 read from GitHub. Fix,
  self-test (38 checks: 25 cases, 9 route pins, 4 mutants; all pass) and the `origin/main`
  comparison (fails 10, including both real-day fixtures) on
  `feat/debug-absalert1`.
- 2026-12-18T09:55 — PR https://github.com/LeoTheMighty/palateful/pull/175 opened on `feat/debug-absalert1`. Held for the coordinator; prod line-shape check (§ Verification) is the orchestrator's.
- 2026-12-18T11:20 — The orchestrator's §4 prod check returned canary 0, so the PR is
  NOT merged. The patterns matched (241 health lines in an hour). The
  counting form was wrong: `--max-items` with `--query ... --output text`
  printed "1\n0" / "240\n0" on aws-cli 2.11.21, so every count was
  QUERY_FAILED. The stub fake had echoed a bare number whatever the flags
  were, which is why CI passed. Fixed: `count_events` takes `--output json`
  and counts with `jq -s` over every document, and the run log prints
  `aws --version`. The fake now emits the real formats (the measured
  two-line text bytes are asserted, and JSON comes merged or split), and a
  fifth mutant reverts to the text form and fails GREEN. Self-test 45/45;
  #175's previous workflow fails 20 cases with the new fake.
