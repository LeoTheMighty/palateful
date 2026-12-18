#!/usr/bin/env bash
#
# Self-test for deploy-services' roll step (deployord1), in ci.yml and
# force-deploy.yml.
#
# WHY THIS EXISTS
# ---------------
# Since deployord1, terraform-prod registers the api/worker task definitions
# and deploys nothing (modules/ecs: `ignore_changes = [task_definition]`).
# deploy-services is the only thing that moves the services, after
# run-migrator. Every way that step can go wrong looks like success: if it
# stops passing --task-definition, `update-service --force-new-deployment`
# restarts the revision the service already runs, ECS reports a COMPLETED
# rollout, the job is green, and prod keeps the old code. So the step reads
# back the service and its RUNNING tasks and fails unless they are on the
# revision terraform registered. This drives the SHIPPED bash into each
# outcome against a fake ECS, including the two that matter most:
#
#   - --task-definition removed                     -> RED (names the revision)
#   - --task-definition removed AND read-back gone  -> GREEN, service on the
#     old revision. Green CI, old code in prod: what the incomplete fix does,
#     and why the read-back is load-bearing.
#
# HOW
# ---
# The step body is EXTRACTED from the workflow YAML at run time with
# tools/deploy-freshness-extract.py, never copied. The two workflows' bodies
# must be byte-identical; a fix to one that misses the other fails here.
# Mutations are applied to the extracted text, and each must match exactly
# once, so a restructured step fails loudly instead of testing nothing.
#
# The fake `aws` implements the AWS CLI's documented update-service rule:
#   --task-definition "The family and revision (family:revision) or full ARN
#   of the task definition to run in your service. If a revision is not
#   specified, the latest ACTIVE revision is used."
#   --force-new-deployment "... start a new deployment with no service
#   definition changes."
# so without --task-definition the service keeps its revision. That the
# service's pointer is a revision-pinned ARN which only update-service moves
# was observed read-only in the live account (A2 in
# tools/deploy-freshness-live-check.sh --verify-shim-assumptions, 2026-07-31).
# This harness pins the step's logic, not ECS: the post-merge check in the
# deployord1 spec is what observes a real deploy.
#
# The body runs under `bash -e`, the shell GitHub Actions uses for a `run:`
# with no `shell:` (seen in run 49880293074's logs: `/usr/bin/bash -e {0}`).
# Works on macOS's bash 3.2.
#
# Usage: bash tools/ecs-rollout-self-test.sh
# Exit:  0 all cases pass, 1 any case fails or extraction fails.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXTRACT="$REPO_ROOT/tools/deploy-freshness-extract.py"
STEP="Roll api and worker onto the revisions terraform registered"

SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT

python3 "$EXTRACT" "$REPO_ROOT/.github/workflows/ci.yml" "$STEP" "$SANDBOX/ci.sh"
python3 "$EXTRACT" "$REPO_ROOT/.github/workflows/force-deploy.yml" "$STEP" "$SANDBOX/force.sh"
if ! cmp -s "$SANDBOX/ci.sh" "$SANDBOX/force.sh"; then
  echo "FAIL: the roll step differs between ci.yml and force-deploy.yml:"
  diff "$SANDBOX/ci.sh" "$SANDBOX/force.sh" || true
  exit 1
fi
echo "ok: ci.yml and force-deploy.yml run the same roll step"
BODY="$SANDBOX/ci.sh"

# ── Mutations of the extracted body ──────────────────────────────────────
# Each must change exactly one line, or the harness is out of date.
mutate() { # <in> <out> <python regex> <replacement>
  python3 - "$@" <<'PY'
import re, sys
src, dst, pat, rep = sys.argv[1:5]
text = open(src).read()
new, n = re.subn(pat, rep, text, flags=re.M)
if n != 1:
    sys.exit(f"MUTATION FAIL: {pat!r} matched {n} times in the extracted step, want 1; "
             "the step changed shape, so update this harness")
open(dst, "w").write(new)
PY
}
# The incomplete fix: ignore_changes in Terraform, no --task-definition here.
mutate "$BODY" "$SANDBOX/no-flag.sh" '--task-definition "\$target" ' ''
# ...and with the read-back removed too: what green-with-old-code looks like.
mutate "$SANDBOX/no-flag.sh" "$SANDBOX/no-flag-no-readback.sh" '^(\s*)on_target "\$svc" "\$target"$' '\1:'

# ── Fake ECS ─────────────────────────────────────────────────────────────
# State per service in $STATE/<svc>.td (the service's taskDefinition ARN) and
# $STATE/<svc>.tasks (the RUNNING tasks' taskDefinitionArns). Knobs:
#   FAKE_ROLLOUT=COMPLETED|FAILED   FAILED = circuit breaker rolled back
#   FAKE_STALE_TASK=1               one task stays on the old revision
mkdir -p "$SANDBOX/bin"
cat > "$SANDBOX/bin/aws" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$FAKE_CALLS"
TAB=$(printf '\t')
arn() { case "$1" in arn:*) echo "$1" ;; *) echo "arn:aws:ecs:us-east-1:000000000000:task-definition/$1" ;; esac; }
arg() { # value of flag $1 in the remaining args, or empty
  local want=$1; shift
  while [ $# -gt 0 ]; do
    if [ "$1" = "$want" ]; then echo "${2:-}"; return 0; fi
    shift
  done
  echo ""
}
[ "${1:-}" = "ecs" ] || { echo "FAKE: unexpected aws call: $*" >&2; exit 253; }
op=$2; shift 2
case "$op" in
  describe-services)
    svc=$(arg --services "$@"); q=$(arg --query "$@")
    case "$q" in
      'services[0].taskDefinition') cat "$FAKE_STATE/$svc.td" ;;
      'services[0].deployments[0].rolloutState') cat "$FAKE_STATE/$svc.rollout" ;;
      'services[0].events[:10]') echo '[]' ;;
      *) echo "FAKE: unexpected describe-services query '$q'" >&2; exit 253 ;;
    esac ;;
  update-service)
    svc=$(arg --service "$@"); td=$(arg --task-definition "$@")
    old=$(cat "$FAKE_STATE/$svc.td")
    # The documented rule: no --task-definition, no change of revision.
    new="$old"
    if [ -n "$td" ]; then new=$(arn "$td"); fi
    if [ "${FAKE_ROLLOUT:-COMPLETED}" = "FAILED" ]; then
      echo "$old" > "$FAKE_STATE/$svc.td"
      printf '%s\n' "$old" > "$FAKE_STATE/$svc.tasks"
      echo FAILED > "$FAKE_STATE/$svc.rollout"
    else
      echo "$new" > "$FAKE_STATE/$svc.td"
      if [ "${FAKE_STALE_TASK:-0}" = "1" ]; then
        printf '%s\n%s\n' "$new" "$old" > "$FAKE_STATE/$svc.tasks"
      else
        printf '%s\n' "$new" > "$FAKE_STATE/$svc.tasks"
      fi
      echo COMPLETED > "$FAKE_STATE/$svc.rollout"
    fi
    echo "{\"service\": {\"serviceName\": \"$svc\", \"taskDefinition\": \"$(cat "$FAKE_STATE/$svc.td")\"}}" ;;
  wait) [ "${1:-}" = "services-stable" ] || { echo "FAKE: unexpected wait $*" >&2; exit 253; } ;;
  list-tasks)
    svc=$(arg --service-name "$@")
    i=0; ids=""
    while IFS= read -r _; do i=$((i + 1)); ids="$ids${ids:+$TAB}arn:aws:ecs:us-east-1:000000000000:task/palateful-prod/$svc-$i"; done < "$FAKE_STATE/$svc.tasks"
    if [ -z "$ids" ]; then echo None; else echo "$ids"; fi ;;
  describe-tasks)
    out=""
    # every task id names its service and its line in that service's task list
    for t in "$@"; do
      case "$t" in
        arn:aws:ecs:*:task/*)
          id=${t##*/}; svc=${id%-*}; n=${id##*-}
          out="$out${out:+$TAB}$(sed -n "${n}p" "$FAKE_STATE/$svc.tasks")" ;;
      esac
    done
    echo "$out" ;;
  *) echo "FAKE: unexpected aws ecs $op $*" >&2; exit 253 ;;
esac
MOCK
chmod +x "$SANDBOX/bin/aws"
# Nothing here should wait for real time; a case that would is a bug.
printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/bin/sleep"
chmod +x "$SANDBOX/bin/sleep"

TD=arn:aws:ecs:us-east-1:000000000000:task-definition

fails=0
# run_case <label> <body> <want exit 0|nonzero> <api running> <worker running>
#          <API_TASK_DEFINITION> <WORKER_TASK_DEFINITION>
#          <want api after> <want worker after> [<output must contain>...]
run_case() {
  local label=$1 body=$2 want=$3 api0=$4 worker0=$5 api_t=$6 worker_t=$7 api1=$8 worker1=$9
  shift 9
  local st="$SANDBOX/state-$RANDOM$RANDOM" out rc got_api got_worker problems=""
  mkdir -p "$st"
  echo "$TD/$api0" > "$st/palateful-api-prod.td";       echo "$TD/$api0" > "$st/palateful-api-prod.tasks"
  echo "$TD/$worker0" > "$st/palateful-worker-prod.td"; echo "$TD/$worker0" > "$st/palateful-worker-prod.tasks"
  : > "$st/calls"
  set +e
  out=$(cd "$SANDBOX" && PATH="$SANDBOX/bin:$PATH" FAKE_STATE="$st" FAKE_CALLS="$st/calls" \
        FAKE_ROLLOUT="${FAKE_ROLLOUT:-COMPLETED}" FAKE_STALE_TASK="${FAKE_STALE_TASK:-0}" \
        CLUSTER=palateful-prod API_TASK_DEFINITION="$api_t" WORKER_TASK_DEFINITION="$worker_t" \
        bash -e "$body" 2>&1)
  rc=$?
  set -e
  got_api=$(cat "$st/palateful-api-prod.td"); got_api=${got_api#"$TD/"}
  got_worker=$(cat "$st/palateful-worker-prod.td"); got_worker=${got_worker#"$TD/"}
  if [ "$want" = 0 ] && [ "$rc" -ne 0 ]; then problems="$problems exit=$rc (want 0);"; fi
  if [ "$want" != 0 ] && [ "$rc" -eq 0 ]; then problems="$problems exit=0 (want nonzero);"; fi
  [ "$got_api" = "$api1" ] || problems="$problems api ended on $got_api (want $api1);"
  [ "$got_worker" = "$worker1" ] || problems="$problems worker ended on $got_worker (want $worker1);"
  local s
  for s in "$@"; do
    case "$s" in
      CALLS:*) grep -qF -- "${s#CALLS:}" "$st/calls" || problems="$problems no aws call matching '${s#CALLS:}';" ;;
      NOCALL:*) if grep -qF -- "${s#NOCALL:}" "$st/calls"; then problems="$problems unexpected aws call '${s#NOCALL:}';"; fi ;;
      *) printf '%s' "$out" | grep -qF -- "$s" || problems="$problems output lacks '$s';" ;;
    esac
  done
  if [ -n "$problems" ]; then
    fails=$((fails + 1))
    echo "FAIL [$label]:$problems"
    printf '%s\n' "$out" | sed 's/^/    | /'
    sed 's/^/    aws /' "$st/calls"
  else
    echo "ok [$label]: exit $rc, api on $got_api, worker on $got_worker"
  fi
}

A80=palateful-api-prod:80; A81=palateful-api-prod:81
W70=palateful-worker-prod:70; W71=palateful-worker-prod:71

# 1. The fix: both services move to exactly the revisions terraform registered.
run_case "ships the registered revisions" "$BODY" 0 $A80 $W70 $A81 $W71 $A81 $W71 \
  "CALLS:update-service --cluster palateful-prod --service palateful-api-prod --task-definition $A81" \
  "CALLS:update-service --cluster palateful-prod --service palateful-worker-prod --task-definition $W71" \
  "palateful-api-prod: the service and its 1 RUNNING task(s) are on $A81"

# 2. Terraform registered nothing new (e.g. a Terraform-only change elsewhere):
#    nothing rolls, and the read-back still runs.
run_case "nothing new registered: no roll, still verified" "$BODY" 0 $A81 $W71 $A81 $W71 $A81 $W71 \
  "NOCALL:update-service" "already runs $A81" "palateful-worker-prod: the service and its 1 RUNNING task(s) are on $W71"

# 3. THE NEGATIVE CONTROL. ignore_changes without --task-definition: ECS
#    restarts the old revision, and the read-back turns that red.
run_case "incomplete fix (no --task-definition) is RED" "$SANDBOX/no-flag.sh" nonzero $A80 $W70 $A81 $W71 $A80 $W70 \
  "CALLS:update-service --cluster palateful-prod --service palateful-api-prod --force-new-deployment" \
  "palateful-api-prod runs $A80, not $A81" "palateful-worker-prod runs $W70, not $W71"

# 4. The same, without the read-back: GREEN while prod stays on the old code.
#    This is the silent failure the read-back exists for; if this case ever
#    goes red, case 3 no longer proves anything about the read-back.
run_case "incomplete fix without read-back is GREEN on old code" "$SANDBOX/no-flag-no-readback.sh" 0 $A80 $W70 $A81 $W71 $A80 $W70 \
  "CALLS:update-service --cluster palateful-prod --service palateful-api-prod --force-new-deployment"

# 5. Circuit-breaker rollback: the rollout FAILED and the service is back on
#    the old revision.
FAKE_ROLLOUT=FAILED run_case "circuit-breaker rollback is RED" "$BODY" nonzero $A80 $W70 $A81 $W71 $A80 $W70 \
  "deployment did NOT complete (rolloutState=FAILED)"

# 6. The service points at the new revision but a RUNNING task is still old.
FAKE_STALE_TASK=1 run_case "a RUNNING task on the old revision is RED" "$BODY" nonzero $A80 $W70 $A81 $W71 $A81 $W71 \
  "has a RUNNING task on $A80, not $A81"

# 7. terraform-prod handed over nothing: refuse, never guess a revision.
run_case "no revision from terraform-prod is RED, api untouched" "$BODY" nonzero $A80 $W70 "" $W71 $A80 $W71 \
  "terraform-prod handed over no revision for palateful-api-prod (got '')" \
  "NOCALL:update-service --cluster palateful-prod --service palateful-api-prod"

# 8. A revision of the wrong family (swapped outputs) is refused too.
run_case "another service's revision is refused" "$BODY" nonzero $A80 $W70 $W71 $W71 $A80 $W71 \
  "terraform-prod handed over no revision for palateful-api-prod (got '$W71')"

if [ "$fails" -ne 0 ]; then
  echo "ecs-rollout-self-test: $fails case(s) FAILED"
  exit 1
fi
echo "ecs-rollout-self-test: all cases pass"
