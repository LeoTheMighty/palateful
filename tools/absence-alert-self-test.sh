#!/usr/bin/env bash
#
# Self-test for .github/workflows/absence-alert.yml (absal1 / U3, absalert1).
#
# WHY THIS EXISTS
# ---------------
# An absence alert is the one kind of check whose healthy state and whose
# broken state look identical from the outside: both are silence. "It ran and
# said nothing" is indistinguishable from "it would never have said anything".
# The only way to trust it is to drive it into every verdict on purpose.
#
# It asserts DELIVERY, not just exit codes. The premise this check was first
# built on was wrong — GitHub Actions email is switched off for this account,
# so a red run reaches nobody (PR #55) — and a test that only checked exit
# codes would have passed happily against that mistake. So each case also
# asserts what was published, and to which topic.
#
# The bash body is EXTRACTED FROM THE WORKFLOW YAML at run time, never copied,
# so this cannot pass against logic the workflow no longer ships. Same
# mechanism as tools/deploy-freshness-self-test.sh.
#
# THE FAKE MODELS WHAT BROKE (absalert1)
#   The fake `aws logs filter-log-events` answers by filter pattern AND by
#   window. An unexpected window is an error, so "the traffic counts come
#   from the same window as the silence" is asserted, not assumed. It also
#   models pagination: with FAKE_FIRST_PAGE_EMPTY=1 a caller that reads one
#   page (--no-paginate) gets 0. That is what AWS allows and what prod did on
#   40 runs, 2026-11-27 to 12-17. A caller that follows nextToken gets the
#   real count.
#   It answers in the FORMAT asked for, as the real CLI does. Until
#   2026-12-18 it echoed a bare number whatever the flags were, and that is
#   how `--query ... --output text` passed here while the real aws-cli
#   2.11.21 printed "240\n0" against prod (the orchestrator's read-only
#   check, od -c). Now text output with --query reproduces those bytes,
#   asserted below, and JSON output is a real filter-log-events document:
#   one merged object, or with FAKE_JSON_DOCS=split the events spread over
#   two objects plus a NextToken stub, as a CLI that streams pages might
#   print. A combination it does not model is an error, not a guess.
#
# NEGATIVE CONTROLS (run every time, after the cases)
#   Five mutants of the extracted step, each the "incomplete fix": reading
#   one page again, counting from --query text output again, dropping the
#   traffic floor, gating on any signed-in traffic instead of native
#   traffic, dropping the log-format canary. Each mutation must apply
#   exactly once, and each mutant must FAIL the case written for it. A
#   mutant that passes means that case does not test what it claims.
#
# Usage: bash tools/absence-alert-self-test.sh
#        ABSENCE_ALERT_WORKFLOW=<other.yml> bash tools/absence-alert-self-test.sh
#          (runs the cases against another version of the workflow, e.g. the
#          one on origin/main, to show which cases it fails)
# Exit:  0 all cases and controls pass, 1 otherwise.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKFLOW="${ABSENCE_ALERT_WORKFLOW:-$REPO_ROOT/.github/workflows/absence-alert.yml}"
STEP_NAME="Check expected telemetry and the alert channel"

[ -f "$WORKFLOW" ] || { echo "FAIL: $WORKFLOW not found"; exit 1; }

SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT

python3 "$REPO_ROOT/tools/deploy-freshness-extract.py" \
  "$WORKFLOW" "$STEP_NAME" "$SANDBOX/check.sh"

# Thresholds come from the workflow, so a case can never assert against a
# value the workflow stopped using.
read_env() { sed -n "s/^  $1: *//p" "$WORKFLOW" | head -1; }
LOG_GROUP="$(read_env LOG_GROUP)"
MIRROR_PATH="$(read_env MIRROR_PATH)"
HEALTH_URL="$(read_env HEALTH_URL)"
TOPIC_NAME="$(read_env TOPIC_NAME)"
HEARTBEAT_TOPIC_NAME="$(read_env HEARTBEAT_TOPIC_NAME)"
MAX_SILENCE_DAYS="$(read_env MAX_SILENCE_DAYS)"
BASELINE_DAYS="$(read_env BASELINE_DAYS)"
FLOOR="$(read_env MIN_PUSH_REGISTRATIONS)"
for v in LOG_GROUP MIRROR_PATH HEALTH_URL TOPIC_NAME HEARTBEAT_TOPIC_NAME \
         MAX_SILENCE_DAYS BASELINE_DAYS FLOOR; do
  [ -n "${!v}" ] || { echo "FAIL: could not read $v from workflow env"; exit 1; }
done
[ "$FLOOR" -ge 2 ] || { echo "FAIL: MIN_PUSH_REGISTRATIONS=$FLOOR leaves no room below the floor to test"; exit 1; }
echo "workflow: $WORKFLOW"
echo "workflow env: MAX_SILENCE_DAYS=$MAX_SILENCE_DAYS BASELINE_DAYS=$BASELINE_DAYS MIN_PUSH_REGISTRATIONS=$FLOOR TOPIC_NAME=$TOPIC_NAME HEARTBEAT=$HEARTBEAT_TOPIC_NAME"

ALERTS_ARN="arn:aws:sns:us-east-1:000000000000:$TOPIC_NAME"
HB_ARN="arn:aws:sns:us-east-1:000000000000:$HEARTBEAT_TOPIC_NAME"

# ── Fakes ────────────────────────────────────────────────────────────────
mkdir -p "$SANDBOX/bin"
cat > "$SANDBOX/bin/aws" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$AWS_CALLS"
if [ "${1:-}" = "--version" ]; then echo "aws-cli/2.11.21-fake Python/3.11 (absence-alert self-test)"; exit 0; fi
case "$1 $2" in
  "logs filter-log-events")
    shift 2
    pattern=""; start=""; max_items=""; limit=""; one_page=0; query=""; output="json"
    while [ $# -gt 0 ]; do
      case "$1" in
        --filter-pattern) pattern="$2"; shift 2 ;;
        --start-time)     start="$2"; shift 2 ;;
        --max-items)      max_items="$2"; shift 2 ;;
        --limit)          limit="$2"; shift 2 ;;
        --no-paginate)    one_page=1; shift ;;
        --query)          query="$2"; shift 2 ;;
        --output)         output="$2"; shift 2 ;;
        *)                shift ;;
      esac
    done
    [ -n "$start" ] || { echo "fake aws: no --start-time" >&2; exit 64; }
    age=$(( $(date +%s) - start / 1000 ))
    near() { [ "$age" -ge $(( $1 - 300 )) ] && [ "$age" -le $(( $1 + 300 )) ]; }
    recent=$(( MAX_SILENCE_DAYS * 86400 )); base=$(( BASELINE_DAYS * 86400 ))
    case "$pattern" in
      "\"$MIRROR_PATH\"")
        if near "$recent"; then v="${FAKE_LOGS:-0}"
        elif near "$base"; then v="${FAKE_BASELINE:-0}"
        else echo "fake aws: mirror query over an unexpected window (${age}s)" >&2; exit 64; fi ;;
      '"POST /v1/users/me/push-tokens HTTP/1.1" "200 OK"')
        near "$recent" || { echo "fake aws: native count over ${age}s, not the ${recent}s silence window" >&2; exit 64; }
        echo "traffic" >> "$AWS_CALLS.kinds"
        v="${FAKE_NATIVE:-0}" ;;
      '"GET /v1/users/me HTTP/1.1" "200 OK"')
        near "$recent" || { echo "fake aws: signed-in count over ${age}s, not the ${recent}s silence window" >&2; exit 64; }
        echo "traffic" >> "$AWS_CALLS.kinds"
        v="${FAKE_SIGNED_IN:-0}" ;;
      '"GET /v1/health HTTP/1.1" "200 OK"')
        near 3600 || { echo "fake aws: format canary over ${age}s, not the last hour" >&2; exit 64; }
        v="${FAKE_CANARY:-60}" ;;
      *)
        echo "fake aws: unexpected filter pattern: $pattern" >&2; exit 64 ;;
    esac
    [ "$v" = "fail" ] && exit 1
    if [ "$one_page" = 1 ]; then
      # One page only: AWS may hand back an empty first page with a
      # nextToken, and a caller that does not follow it sees nothing.
      [ "${FAKE_FIRST_PAGE_EMPTY:-0}" = 1 ] && v=0
      [ -n "$limit" ] && [ "$v" -gt "$limit" ] && v="$limit"
    else
      [ -n "$max_items" ] && [ "$v" -gt "$max_items" ] && v="$max_items"
    fi
    [ "${FAKE_EMPTY_OUTPUT:-0}" = 1 ] && exit 0   # a CLI that printed nothing
    if [ "$output" = "text" ]; then
      [ -n "$query" ] || { echo "fake aws: text output without --query is not modelled" >&2; exit 64; }
      # aws-cli 2.11.21 against prod (2026-12-18, od -c): a paginated read
      # with --query in text mode printed the count, then "0" for the
      # trailing NextToken stub ("1\n0\n", "240\n0\n"). A one-page read
      # printed one line, which is how the old check worked when it did.
      echo "$v"
      [ "$one_page" = 1 ] || echo "0"
    elif [ "$output" = "json" ]; then
      [ -z "$query" ] || { echo "fake aws: --query with json output is not modelled" >&2; exit 64; }
      events() {  # events <from> <to>: JSON array members, messages numbered
        local i sep=""
        for ((i = $1; i < $2; i++)); do printf '%s{"message": "line %d"}' "$sep" "$i"; sep=", "; done
      }
      if [ "${FAKE_JSON_DOCS:-merged}" = "split" ]; then
        half=$(( v / 2 ))
        printf '{"events": [%s], "searchedLogStreams": []}\n' "$(events 0 "$half")"
        printf '{"events": [%s], "searchedLogStreams": []}\n' "$(events "$half" "$v")"
        printf '{"NextToken": "fake-token"}\n'
      else
        printf '{"events": [%s], "searchedLogStreams": [], "NextToken": "fake-token"}\n' "$(events 0 "$v")"
      fi
    else
      echo "fake aws: --output $output is not modelled" >&2; exit 64
    fi
    ;;
  "sns list-topics")
    case "$*" in
      *"$HEARTBEAT_TOPIC_NAME"*) echo "${FAKE_HB_ARN:-None}" ;;
      *)                         echo "${FAKE_TOPIC_ARN:-$ALERTS_ARN}" ;;
    esac
    ;;
  "sns list-subscriptions-by-topic")
    [ "${FAKE_CONFIRMED:-}" = "fail" ] && exit 1
    echo "${FAKE_CONFIRMED:-1}"
    ;;
  "sns get-topic-attributes")
    echo "${FAKE_PENDING:-0}"
    ;;
  "sns publish")
    exit 0
    ;;
  *)
    echo "unexpected aws call: $*" >&2; exit 64
    ;;
esac
FAKE
cat > "$SANDBOX/bin/curl" <<'FAKE'
#!/usr/bin/env bash
[ "${FAKE_HEALTH:-ok}" = "unreachable" ] && exit 7
if [ "${FAKE_HEALTH:-ok}" = "ok" ]; then
  echo '{"status":"ok","db":"OK"}'
else
  echo '{"status":"degraded"}'
fi
FAKE
chmod +x "$SANDBOX/bin/aws" "$SANDBOX/bin/curl"

pass=0; fail=0
SCRIPT="$SANDBOX/check.sh"
QUIET=0

# run <case> <expected-exit> <expected-text> <alerts-publish: yes|no> <heartbeat: yes|no> [<forbidden-text>]
# Returns 0 when every expectation holds. Prints the verdict line it saw, so
# the log shows each case going the way it should, red ones included.
run() {
  local name="$1" want_exit="$2" want_text="$3" want_pub="$4" want_hb="$5" forbid="${6:-}"
  local out rc problems="" summary_file="$SANDBOX/summary.md"
  export AWS_CALLS="$SANDBOX/calls.txt"
  : > "$AWS_CALLS"; : > "$AWS_CALLS.kinds"; : > "$summary_file"
  set +e
  out="$(PATH="$SANDBOX/bin:$PATH" \
        AWS_CALLS="$AWS_CALLS" ALERTS_ARN="$ALERTS_ARN" \
        LOG_GROUP="$LOG_GROUP" MIRROR_PATH="$MIRROR_PATH" \
        HEALTH_URL="$HEALTH_URL" TOPIC_NAME="$TOPIC_NAME" \
        HEARTBEAT_TOPIC_NAME="$HEARTBEAT_TOPIC_NAME" \
        MAX_SILENCE_DAYS="$MAX_SILENCE_DAYS" BASELINE_DAYS="$BASELINE_DAYS" \
        MIN_PUSH_REGISTRATIONS="$FLOOR" \
        GITHUB_SERVER_URL="https://github.test" GITHUB_REPOSITORY="o/r" GITHUB_RUN_ID="1" \
        GITHUB_STEP_SUMMARY="$summary_file" \
        FAKE_LOGS="${FAKE_LOGS:-}" FAKE_BASELINE="${FAKE_BASELINE:-}" \
        FAKE_NATIVE="${FAKE_NATIVE:-}" FAKE_SIGNED_IN="${FAKE_SIGNED_IN:-}" FAKE_CANARY="${FAKE_CANARY:-}" \
        FAKE_FIRST_PAGE_EMPTY="${FAKE_FIRST_PAGE_EMPTY:-0}" \
        FAKE_JSON_DOCS="${FAKE_JSON_DOCS:-merged}" FAKE_EMPTY_OUTPUT="${FAKE_EMPTY_OUTPUT:-0}" \
        FAKE_CONFIRMED="${FAKE_CONFIRMED:-}" FAKE_PENDING="${FAKE_PENDING:-}" \
        FAKE_HEALTH="${FAKE_HEALTH:-}" FAKE_TOPIC_ARN="${FAKE_TOPIC_ARN:-}" \
        FAKE_HB_ARN="${FAKE_HB_ARN:-}" \
        SIMULATE_SILENCE="${SIMULATE_SILENCE:-false}" \
        SIMULATE_MIRROR_SILENT="${SIMULATE_MIRROR_SILENT:-false}" \
        SIMULATE_NO_SUBSCRIPTIONS="${SIMULATE_NO_SUBSCRIPTIONS:-false}" \
        bash "$SCRIPT" 2>&1)"
  rc=$?
  set -e

  [ "$rc" = "$want_exit" ] || problems="$problems exit=$rc(want $want_exit)"
  if [ "$want_text" != "EMPTY" ] && ! grep -qF -- "$want_text" <<<"$out"; then
    problems="$problems missing-text[$want_text]"
  fi
  if [ -n "$forbid" ] && grep -qF -- "$forbid" <<<"$out"; then
    problems="$problems forbidden-text[$forbid]"
  fi
  if grep -q "^fake aws:" <<<"$out"; then
    problems="$problems $(grep -m1 '^fake aws:' <<<"$out" | tr ' ' '_')"
  fi

  local pub=no hb=no
  grep -q "sns publish --topic-arn $ALERTS_ARN" "$AWS_CALLS" && pub=yes
  grep -q "sns publish --topic-arn $HB_ARN" "$AWS_CALLS" && hb=yes
  [ "$pub" = "$want_pub" ] || problems="$problems alerts-publish=$pub(want $want_pub)"
  [ "$hb" = "$want_hb" ] || problems="$problems heartbeat=$hb(want $want_hb)"

  # The telemetry verdict, as the run log shows it (annotation title or the
  # plain "active" line).
  local verdict
  verdict="$(grep -m1 -oE '::(error|warning|notice) title=(Expected telemetry went silent|Client mirror: insufficient signed-in traffic — can.t judge|Absence check could not run|Absence check is inert — no baseline|Telemetry silent, API not healthy)|Client mirror active' <<<"$out" | sed -E 's/^::([a-z]+) title=/\1: /')" || true
  [ -n "$verdict" ] || verdict="(no telemetry verdict)"

  if [ -z "$problems" ]; then
    [ "$QUIET" = 1 ] || echo "  [ok] $name"
    [ "$QUIET" = 1 ] || echo "       exit $rc, published=$pub, heartbeat=$hb — $verdict"
    return 0
  fi
  if [ "$QUIET" = 1 ]; then
    echo "       mutant: exit $rc, published=$pub — $verdict;$problems"
  else
    echo "  [FAIL] $name:$problems"
    echo "       got: exit $rc, published=$pub, heartbeat=$hb — $verdict"
    sed 's/^/        /' <<<"$out"
  fi
  return 1
}

check() { if run "$@"; then pass=$((pass+1)); else fail=$((fail+1)); fi; }

# Every case below sets every input it depends on, so a mutant run reuses it
# unchanged. Names say what the case asserts.

# ── The three verdicts absalert1 asks for ────────────────────────────────
case_pages() {
  FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=$((FLOOR * 2)) FAKE_SIGNED_IN=40 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "PAGES: mirror absent while native signed-in traffic is above the floor ($((FLOOR * 2)) registrations)" 1 "Expected telemetry went silent" yes yes
}
case_cant_judge() {
  FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=1 FAKE_SIGNED_IN=3 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "CAN'T JUDGE: mirror absent, but 1 native registration (below $FLOOR) — a notice, not a page, not a green claim" 0 "insufficient signed-in traffic — can't judge" no yes "Client mirror active"
}
case_green() {
  FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_NATIVE=0 FAKE_SIGNED_IN=0 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "GREEN: mirror present" 0 "Client mirror active" no yes "Expected telemetry went silent"
}

# ── The two real days that caused absalert1 ──────────────────────────────
# 2026-12-18 09:55Z (run 50270870329) as the orchestrator measured it: the
# mirror was called 9 times on 11-25 and never since, and the last 3 days
# held essentially no signed-in use. The old check paged; it must not.
case_dec18() {
  FAKE_LOGS=0 FAKE_BASELINE=9 FAKE_NATIVE=0 FAKE_SIGNED_IN=0 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "2026-12-18 fixture: 9 hits on 11-25, no signed-in use since — can't judge, not a page" 0 "can't judge" no yes "Expected telemetry went silent"
}
# 2026-11-27 to 12-17: the hits sat inside the window, but the first page of
# filter-log-events came back empty. A one-page read reports "no baseline";
# a paginating read sees the baseline and, given traffic, pages.
case_paginates_baseline() {
  FAKE_FIRST_PAGE_EMPTY=1 FAKE_LOGS=0 FAKE_BASELINE=9 FAKE_NATIVE=$((FLOOR * 2)) FAKE_SIGNED_IN=40 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "11-27..12-17 fixture: baseline hits past an empty first page are still found" 1 "Expected telemetry went silent" yes yes "no baseline"
}
case_paginates_recent() {
  FAKE_FIRST_PAGE_EMPTY=1 FAKE_LOGS=4 FAKE_BASELINE=40 FAKE_NATIVE=0 FAKE_SIGNED_IN=0 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "recent hits past an empty first page still count as active" 0 "Client mirror active" no yes "no baseline"
}

# ── Web, the floor's edges and the canary ────────────────────────────────
# Plenty of signed-in traffic, none of it native: web never mirrors unless
# something fails, so this silence proves nothing either.
case_web_only() {
  FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=0 FAKE_SIGNED_IN=200 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "web only: 200 signed-in fetches, 0 native registrations — can't judge" 0 "can't judge" no yes "Expected telemetry went silent"
}
case_floor_minus_one() {
  FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=$((FLOOR - 1)) FAKE_SIGNED_IN=40 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "floor - 1 ($((FLOOR - 1)) registrations): can't judge" 0 "can't judge" no yes
}
case_floor_exact() {
  FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=$FLOOR FAKE_SIGNED_IN=0 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "floor exactly ($FLOOR registrations): pages" 1 "Expected telemetry went silent" yes yes
}
case_canary_blind() {
  FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=0 FAKE_SIGNED_IN=0 FAKE_CANARY=0 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "log no longer has the counted line shape: blind, not a quiet day" 1 "no longer has the shape" yes yes "can't judge"
}
case_native_query_failed() {
  FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=fail FAKE_SIGNED_IN=0 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
    "$1" "native traffic query failed: could not run" 1 "query that counts signed-in traffic failed" yes yes "can't judge"
}

# ── The fake reproduces what the real CLI printed ────────────────────────
# Bytes from aws-cli 2.11.21 against prod (orchestrator, 2026-12-18, od -c)
# for the exact form #175 first shipped: 241 health lines, --max-items 1,
# printed "1\n0\n"; 240 lines with --max-items 1000 printed "240\n0\n".
echo "fake fidelity:"
fixture_bytes() {  # fixture_bytes <lines-in-window> <max-items> <want, printf format>
  local got_file="$SANDBOX/fx.out" want_file="$SANDBOX/fx.want"
  AWS_CALLS="$SANDBOX/fx.calls" MIRROR_PATH="$MIRROR_PATH" \
    MAX_SILENCE_DAYS="$MAX_SILENCE_DAYS" BASELINE_DAYS="$BASELINE_DAYS" FAKE_CANARY="$1" \
    "$SANDBOX/bin/aws" logs filter-log-events --log-group-name "$LOG_GROUP" \
      --start-time "$(( ($(date +%s) - 3600) * 1000 ))" \
      --filter-pattern '"GET /v1/health HTTP/1.1" "200 OK"' --max-items "$2" \
      --query 'length(events || `[]`)' --output text > "$got_file"
  # shellcheck disable=SC2059
  printf "$3" > "$want_file"
  if cmp -s "$got_file" "$want_file"; then
    echo "  [ok] text + --query, $1 lines, --max-items $2: $(od -An -c "$got_file" | tr -s ' ')"; pass=$((pass+1))
  else
    echo "  [FAIL] text + --query, $1 lines, --max-items $2: got$(od -An -c "$got_file" | tr -s ' '), want$(od -An -c "$want_file" | tr -s ' ')"; fail=$((fail+1))
  fi
}
fixture_bytes 241 1 '1\n0\n'
fixture_bytes 240 1000 '240\n0\n'

echo "cases:"
case_pages check
case_cant_judge check
case_green check
case_dec18 check
case_paginates_baseline check
case_paginates_recent check
case_web_only check
case_floor_minus_one check
case_floor_exact check
case_canary_blind check
case_native_query_failed check

# Version independence: the same counts whether the CLI merges every page
# into one JSON object (2.11.21) or prints them as separate documents.
FAKE_JSON_DOCS=split FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=$((FLOOR * 2)) FAKE_SIGNED_IN=40 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "CLI prints pages as separate JSON documents: same verdict (pages)" 1 "Expected telemetry went silent" yes yes
FAKE_JSON_DOCS=split FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=1 FAKE_SIGNED_IN=40 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "CLI prints pages as separate JSON documents: same verdict (can't judge)" 0 "can't judge" no yes
# A CLI that exits 0 and prints nothing has not said "zero".
FAKE_EMPTY_OUTPUT=1 FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "empty CLI output is QUERY_FAILED, not a count of 0" 1 "could not see" yes yes "no baseline"
# The run log names the CLI, since its output format has changed before.
FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "the run log names the aws-cli version" 0 "tools: aws-cli/2.11.21-fake" no yes

# The traffic floor is consulted only when the mirror is silent after a
# baseline. When it is active or has no baseline, nothing counts traffic.
# A count there would be work spent on a number nobody reads, and a blind
# canary would then fail a run that has nothing to judge.
FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" FAKE_CANARY=0 \
  check "active mirror: traffic is not read, so a blind canary cannot fail it" 0 "Client mirror active" no yes
if grep -qx "traffic" "$SANDBOX/calls.txt.kinds"; then
  echo "  [FAIL] active mirror: traffic was counted anyway"; fail=$((fail+1))
fi

# The measured state of prod on 2026-09-22: the mirror has never reported.
FAKE_LOGS=0 FAKE_BASELINE=0 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "inert, not red: no baseline means silence proves nothing" 0 "no baseline" no yes

FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=$((FLOOR * 2)) FAKE_CONFIRMED=1 FAKE_HEALTH=unreachable FAKE_HB_ARN="$HB_ARN" \
  check "does not fire: silent mirror while API unhealthy" 0 "the API alarm owns this one" no yes

# The accepted limitation: with no confirmed subscriber the finding cannot be
# delivered, and publishing it into that topic would be the void describing
# itself. It must stay a recorded failure, not a pretend delivery.
FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_CONFIRMED=0 FAKE_PENDING=0 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "fires, does NOT publish: channel has no confirmed subscriber" 1 "no confirmed subscriber" no yes

# PendingConfirmation: reads as coverage in the console, delivers nothing, and
# wants a different action than "nobody subscribed".
FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_CONFIRMED=0 FAKE_PENDING=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "names the state: created but never confirmed" 1 "never confirmed" no yes

# Both halves broken: the telemetry verdict must not claim delivery either.
FAKE_LOGS=0 FAKE_BASELINE=42 FAKE_NATIVE=$((FLOOR * 2)) FAKE_CONFIRMED=0 FAKE_PENDING=0 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "silent mirror + dead channel: reported, not delivered" 1 "Verdict not delivered" no yes

FAKE_LOGS=fail FAKE_BASELINE=99 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "fires: log query failed (cannot see != nothing to see)" 1 "could not see" yes yes

FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_CONFIRMED=fail FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" \
  check "fires: channel query failed" 1 "Channel check could not run" no yes

FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_TOPIC_ARN=None FAKE_HB_ARN="$HB_ARN" \
  check "fires: alert topic missing entirely" 1 "Alert topic missing" no yes

# Today's real state: the heartbeat topic does not exist yet, so the
# dead-watcher cover is absent and must say so rather than imply cover.
FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN=None \
  check "says so when dead-watcher cover is missing" 0 "No dead-watcher cover" no no

# Drills (workflow_dispatch inputs).
FAKE_LOGS=9 FAKE_BASELINE=99 FAKE_NATIVE=0 FAKE_SIGNED_IN=0 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" SIMULATE_SILENCE=true \
  check "drill: simulate-silence pages and delivers, whatever the real traffic" 1 "Expected telemetry went silent" yes yes
if grep -qx "traffic" "$SANDBOX/calls.txt.kinds"; then
  echo "  [FAIL] drill: simulate-silence read real traffic; it must simulate it"; fail=$((fail+1))
fi
FAKE_LOGS=9 FAKE_BASELINE=99 FAKE_NATIVE=1 FAKE_SIGNED_IN=2 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" SIMULATE_MIRROR_SILENT=true \
  check "drill: simulate-mirror-silent with real traffic below the floor says can't judge" 0 "can't judge" no yes
FAKE_LOGS=9 FAKE_BASELINE=99 FAKE_NATIVE=$((FLOOR * 2)) FAKE_SIGNED_IN=40 FAKE_CANARY=60 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" SIMULATE_MIRROR_SILENT=true \
  check "drill: simulate-mirror-silent with real traffic above the floor pages" 1 "Expected telemetry went silent" yes yes

FAKE_LOGS=3 FAKE_BASELINE=99 FAKE_CONFIRMED=1 FAKE_HEALTH=ok FAKE_HB_ARN="$HB_ARN" SIMULATE_NO_SUBSCRIPTIONS=true \
  check "drill: simulate-no-subscriptions fires" 1 "no confirmed subscriber" no yes

# ── Route pins: the counted lines must be ones the app actually produces ─
# The fake answers only the exact filter patterns above, so the workflow and
# this file agree. These pins tie both to the code: rename a route, or stop
# ErrorReporter.log from mirroring, and a count would silently read 0
# forever, which would mean "can't judge" forever.
echo "route pins:"
pin() {  # pin <what> <repo-relative file> <fixed string>
  if grep -qF -- "$3" "$REPO_ROOT/$2"; then
    echo "  [ok] $1"; pass=$((pass+1))
  else
    echo "  [FAIL] $1: '$3' not found in $2"; fail=$((fail+1))
  fi
}
pin "API mounts /v1"                                 services/api/src/routers/v1_router.py      'APIRouter(prefix="/v1")'
pin "API mounts /users"                              services/api/src/routers/v1/user_router.py 'APIRouter(prefix="/users"'
pin "API serves POST /me/push-tokens (native count)" services/api/src/routers/v1/user_router.py '@user_router.post("/me/push-tokens")'
pin "API serves POST /me/client-errors (mirror)"     services/api/src/routers/v1/user_router.py '@user_router.post("/me/client-errors")'
pin "app registers push tokens at the counted path"  app/lib/core/services/api_client.dart      "_dio.post('/v1/users/me/push-tokens'"
pin "app fetches the user at the counted path"       app/lib/core/services/api_client.dart      "_dio.get('/v1/users/me')"
pin "app's mirror posts to MIRROR_PATH"              app/lib/core/services/api_client.dart      "_dio.post('$MIRROR_PATH'"
pin "ErrorReporter.log still mirrors breadcrumbs"    app/lib/core/services/error_reporter.dart  "_mirrorToBackend(errorType: 'ClientLog'"
pin "ensureRegistered still logs its first breadcrumb" app/lib/core/services/push_notification_service.dart "'push.ensureRegistered: entered, platform="

# ── Negative controls: the incomplete fixes must fail ────────────────────
# mutate <name> <python-literal-old> <python-literal-new> <case-fn>
mutate() {
  local name="$1" old="$2" new="$3" case_fn="$4" mutant="$SANDBOX/mutant.sh"
  local n
  n=$(OLD="$old" python3 -c 'import os,sys; print(open(sys.argv[1]).read().count(os.environ["OLD"]))' "$SANDBOX/check.sh")
  if [ "$n" != 1 ]; then
    echo "  [FAIL] control '$name': the mutation matched $n times, want exactly 1 — the control would prove nothing"
    fail=$((fail+1)); return
  fi
  OLD="$old" NEW="$new" python3 -c 'import os,sys; s=open(sys.argv[1]).read(); open(sys.argv[2],"w").write(s.replace(os.environ["OLD"], os.environ["NEW"]))' \
    "$SANDBOX/check.sh" "$mutant"
  echo "  control '$name' (case: $case_fn)"
  SCRIPT="$mutant"; QUIET=1
  if "$case_fn" run; then
    echo "  [FAIL] control '$name': the mutant passed $case_fn, so that case does not test what it claims"
    fail=$((fail+1))
  else
    echo "  [ok] control '$name': the mutant fails $case_fn"
    pass=$((pass+1))
  fi
  SCRIPT="$SANDBOX/check.sh"; QUIET=0
}

# mutate_re <name> <case-fn>; MUT_RE / MUT_NEW in the environment: a regex
# (DOTALL) that must match exactly once, and its replacement.
mutate_re() {
  local name="$1" case_fn="$2" mutant="$SANDBOX/mutant.sh" n
  n=$(python3 -c 'import os,re,sys; print(len(re.findall(os.environ["MUT_RE"], open(sys.argv[1]).read(), re.S)))' "$SANDBOX/check.sh")
  if [ "$n" != 1 ]; then
    echo "  [FAIL] control '$name': the mutation matched $n times, want exactly 1 — the control would prove nothing"
    fail=$((fail+1)); return
  fi
  python3 -c 'import os,re,sys; s=open(sys.argv[1]).read(); open(sys.argv[2],"w").write(re.sub(os.environ["MUT_RE"], lambda m: os.environ["MUT_NEW"], s, count=1, flags=re.S))' \
    "$SANDBOX/check.sh" "$mutant"
  echo "  control '$name' (case: $case_fn)"
  SCRIPT="$mutant"; QUIET=1
  if "$case_fn" run; then
    echo "  [FAIL] control '$name': the mutant passed $case_fn, so that case does not test what it claims"
    fail=$((fail+1))
  else
    echo "  [ok] control '$name': the mutant fails $case_fn"
    pass=$((pass+1))
  fi
  SCRIPT="$SANDBOX/check.sh"; QUIET=0
}

echo "negative controls:"
if [ -n "${ABSENCE_ALERT_WORKFLOW:-}" ]; then
  echo "  skipped: running against $WORKFLOW, not this checkout's workflow"
else
  mutate "reads one page again (the 11-27..12-17 bug)" \
    '--max-items "$3"' '--limit "$3" --no-paginate' case_paginates_baseline
  # count_events as #175 first shipped it: --query + text output, whose
  # two-line output makes every count QUERY_FAILED against the real CLI.
  MUT_RE='--output json 2>/dev/null\) \|\| out=""\n  n=\$\(printf .*?\|\| n=""' \
  MUT_NEW="--query 'length(events || \`[]\`)' --output text 2>/dev/null) || out=\"\"
  n=\"\$out\"" \
    mutate_re "counts from --query text output again (the 2.11.21 two-line bug)" case_green
  mutate "no traffic floor (the 12-18 false page)" \
    'elif [ "$native" -lt "$MIN_PUSH_REGISTRATIONS" ]; then' 'elif false; then' case_cant_judge
  mutate "floor on any signed-in traffic, not native (web would page)" \
    'elif [ "$native" -lt "$MIN_PUSH_REGISTRATIONS" ]; then' 'elif [ "$signed_in" -lt "$MIN_PUSH_REGISTRATIONS" ]; then' case_web_only
  mutate "no format canary (a blind count reads as a quiet day)" \
    'elif [ "$canary" -eq 0 ]; then' 'elif false; then' case_canary_blind
fi

echo "absence-alert self-test: $pass passed, $fail failed"
[ "$fail" = 0 ] || exit 1
