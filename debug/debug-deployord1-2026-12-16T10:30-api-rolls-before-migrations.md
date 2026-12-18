---
hash: deployord1
type: debug
created: 2026-12-16T10:30:00-07:00
title: A merge to main rolls the API onto new code before its migration runs
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
status: in-progress
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/debug-deployord1
blocks: iship1
---

## Goal

On a merge to `main`, API and worker tasks running new code never serve
requests against a schema that their own migration has not yet applied.

## Acceptance criteria

- [x] Repro: show from `ci.yml` and the ECS state that `terraform-prod`'s
  apply starts the API service rollout before `run-migrator` starts. For
  example, compare a deploy's `terraform-prod` apply time with the API
  service's deployment `createdAt` and the migrator task's start, or add a
  CI assertion that fails while the order is wrong. (Both: see Evidence;
  `tools/ecs-rollout-order-check.py` is red on `origin/main`.)
- [x] Root cause documented with the evidence below, re-checked against the
  current `ci.yml` and `terraform/modules/ecs/main.tf`.
- [x] Fix and regression check, one of the two below. The structural fix
  is preferred because it covers the whole class. (Structural; see Fix.)
- [ ] Lands before `iship1` ships, because store sign-ups are what make the
  window matter. It does not block #152's merge.

## Technical notes

**Mechanism (read from code 2026-12-16 by the account-deletion session;
confirmed independently by the orchestrating session):**
- `aws_ecs_service.api` (and `.worker`) set
  `task_definition = aws_ecs_task_definition.<svc>.arn` with no
  `lifecycle { ignore_changes }` (`terraform/modules/ecs/main.tf`).
- `terraform-prod` applies with the new `api_image_tag`. That registers a
  new revision and points the service at it, which starts an ECS rollout at
  once (`deployment_minimum_healthy_percent = 0`).
- `run-migrator` has `needs: [terraform-prod, deploy-images, detect-changes]`.
  The migration therefore runs after the new tasks have started launching.
  The window's length has not been measured.

**Who is hit, for #152 (`deletedids01`).** Only two statements touch
`deleted_identities`:
- The tombstone guard (`account_deletion/guard.py`) runs only as
  `find_or_create_by`'s `before_create` hook (`dependencies.py` sync and
  async, `mcp_server/auth.py`). An existing user returns before the hook
  runs, as pinned by `test_sync_hook_not_called_when_the_row_exists` and
  `test_async_hook_not_called_when_the_row_exists`
  (`libraries/utils/test/test_find_or_create_before_create.py`). So in the
  window, only a first sign-in or a re-provision 500s.
- The tombstone INSERT in `erase_user` runs before the Auth0 call. A
  deletion attempted in the window therefore 500s with nothing changed; the
  app says it couldn't confirm.

There are no public users today, so the live risk is near zero. That
changes once the App Store launch brings real sign-ups. Any future migration
whose table or column is read on a request path has the same window.

**Candidate fixes:**
1. **Structural:** add `lifecycle { ignore_changes = [task_definition] }`
   to `aws_ecs_service.api` and `.worker`, so `terraform-prod` registers
   revisions without rolling the services. Then `deploy-services`, which
   already runs after `run-migrator`, must roll onto the new revision.
   Today it runs `aws ecs update-service --force-new-deployment` **without
   `--task-definition`**, which redeploys the service's current revision.
   With `ignore_changes` alone, that is the old one, and new code would
   never ship. Pass `--task-definition palateful-api-prod` /
   `palateful-worker-prod` (the family resolves to the latest ACTIVE
   revision, the same lookup the "Verify task-def image tags exist in ECR"
   step already uses). `force-deploy.yml` needs the same change. Check
   rollback: a failed migration then leaves the old code running, which is
   the point.
2. **Cheap, #152 only:** the guard treats "relation does not exist" as "no
   tombstones". The query must run inside a SAVEPOINT (`begin_nested()`),
   because a failed statement aborts the Postgres transaction and the
   user creation would fail anyway. It does not cover the `erase_user`
   INSERT (which fails closed anyway) or any other migration.

## Evidence (2026-12-17, from GitHub Actions logs only)

#152's deploy, run 49880293074 (`bad939de`). Every timestamp is read from
that run's job logs. The ECS deployment and event times come from the
`update-service` response that `deploy-services` printed. No prod read.

| UTC 2026-12-16 | What | Source |
|---|---|---|
| 20:14:48 | plan: `aws_ecs_service.api` and `.worker` "will be updated in-place", `task_definition` `:80` → (known after apply), `:70` → (known after apply). `Plan: 3 to add, 3 to change, 3 to destroy` | terraform-prod |
| 20:15:00.27 | ECS deployment `ecs-svc/5748…` created on `palateful-api-prod:81` | deploy-services (`createdAt`) |
| 20:15:00.79 | `module.ecs.aws_ecs_service.api: Modifications complete` | terraform-prod |
| 20:15:09 | terraform-prod job ends | job API |
| 20:15:13.44 | ECS stops the old `:80` task (`deployment_minimum_healthy_percent = 0`) | service events |
| 20:15:14.11 | ECS starts the new `:81` task | service events |
| 20:15:35.98 | `run-task` returns: migrator task started | run-migrator |
| 20:15:55.62 | new `:81` task registered in the ALB target group: new code takes traffic | service events |
| 20:16:26.55 | `Migrator completed successfully` | run-migrator |
| 20:16:40.58 | deploy-services' own `--force-new-deployment` creates a second deployment on `:81` while terraform's is still `IN_PROGRESS` | deploy-services |

So new code took traffic for up to 31 s before its migration was done. The
rollout started 35 s before the migrator task did. A deploy that changed api
or worker code also rolled each service twice. This change removes the first rollout.

## Fix (this branch)

- `aws_ecs_service.api` and `.worker` (the only two `aws_ecs_service`
  resources in `terraform/`): `lifecycle { ignore_changes = [task_definition] }`.
- Prod root outputs `api_task_definition_arn` and `worker_task_definition_arn`.
  `terraform-prod` (ci.yml, force-deploy.yml) hands deploy-services the exact
  `family:revision`, not the family name. A family name resolves to the
  newest ACTIVE revision, which an out-of-band registration can change (the
  MANUAL.md E-7 step-5 procedure registers one).
- `deploy-services` runs whenever `terraform-prod` applied. Before, it ran
  only when api or worker code changed, so a Terraform-only task-definition
  change would have stopped reaching the services. It rolls each service
  with `--task-definition <family:revision> --force-new-deployment` only
  when the service is not already on it. It then reads back the service's
  `taskDefinition` and every RUNNING task's `taskDefinitionArn`, and fails
  unless all are on that revision.
- `bin/prod-deploy`: same rule (edited, not run).
- Guards in CI `lint`: `tools/ecs-rollout-order-check.py` (R1 `ignore_changes`,
  R2 `--task-definition`; `--self-test` mutates a copy of the tree and must
  see each half fail) and `tools/ecs-rollout-self-test.sh` (the shipped roll
  step against a fake ECS: the incomplete fix is red, and the incomplete fix
  without the read-back is green on the old revision).

## Verification after merge (read-only; the orchestrating session or Leo)

**This branch's own merge is Terraform-only.** `tools/deploy-affected.sh
origin/main a4d8e9aa` → only `terraform` affected, `services_to_build=[]`.
So it registers nothing new. Expect:
- terraform-prod: the "Terraform-only apply" notice. The plan has no
  resource changes, only `Changes to Outputs` adding the two ARNs. Then
  `terraform registered palateful-api-prod:81` / `palateful-worker-prod:71`,
  unless something has moved them since #152's deploy.
- run-migrator: skipped.
- deploy-services: runs (it would have been skipped before). It prints
  `palateful-api-prod already runs palateful-api-prod:81: … nothing to roll`
  and `the service and its 1 RUNNING task(s) are on palateful-api-prod:81`,
  and the same for the worker.

**The first image-building merge after it is the real test.** Its
terraform-prod plan must contain no `aws_ecs_service` line. By the same
count as #152's plan, it should say `Plan: 3 to add, 1 to change, 3 to
destroy` (three task definitions replaced; the parser job definition
changed in place). Then:

```bash
export AWS_REGION=us-east-1 C=palateful-prod R=LeoTheMighty/palateful
SHA=<merge commit>
RUN=$(gh api "repos/$R/actions/runs?head_sha=$SHA" --jq '.workflow_runs[]|select(.name=="CI & Deploy")|.id')
gh api "repos/$R/actions/runs/$RUN/jobs?per_page=100" \
  --jq '.jobs[]|select(.name|test("^(terraform-prod|run-migrator|deploy-services)$"))|"\(.id)\t\(.name)\t\(.started_at)\t\(.completed_at)\t\(.conclusion)"'
# 1. What terraform registered, and that the apply moved no service:
gh api "repos/$R/actions/jobs/<terraform-prod job id>/logs" | grep -E 'aws_ecs_service|terraform registered|Plan:'
#    expect two "terraform registered" lines and NO aws_ecs_service line
API_TD=palateful-api-prod:<n>; WORKER_TD=palateful-worker-prod:<m>
# 2. The services point at exactly those, with a deployment created after run-migrator ended:
for s in palateful-api-prod palateful-worker-prod; do
  aws ecs describe-services --cluster $C --services $s --query \
    'services[0].{td:taskDefinition,deployments:deployments[].{status:status,td:taskDefinition,rollout:rolloutState,createdAt:createdAt}}'
done
# 3. Every RUNNING task is on them:
for s in palateful-api-prod palateful-worker-prod; do
  aws ecs describe-tasks --cluster $C --query 'tasks[].{td:taskDefinitionArn,last:lastStatus,startedAt:startedAt}' \
    --tasks $(aws ecs list-tasks --cluster $C --service-name $s --desired-status RUNNING --query 'taskArns[]' --output text)
done
# 4. The revision carries the merge commit's image:
aws ecs describe-task-definition --task-definition "$API_TD" --query 'taskDefinition.containerDefinitions[0].image' --output text
#    expect …/palateful/api:$SHA
# 5. No task started before run-migrator finished:
aws ecs describe-services --cluster $C --services palateful-api-prod \
  --query 'services[0].events[:12].[createdAt,message]' --output text
#    expect "has started" and "registered 1 targets" only after run-migrator's completed_at
```

If 1 shows an `aws_ecs_service` line, the `ignore_changes` did not take.
If 2 or 3 show the old revision, deploy-services should already be red.
If it is green anyway, the read-back is broken: that is the silent failure
this fix exists to prevent.

## Status log

- 2026-12-16T10:30 — filed by the account-deletion workstream (78df0d), on
  the orchestrating session's request. Severity narrowed after its review:
  the guard runs only on the create path. Not fixed in #152.
- 2026-12-17T10:09 — claimed by the account-deletion session
  (claude-session-01Dd56uA) at the orchestrating session's request; the claim
  rides in the PR (the devx claim helper pushes to `main`, which deploys).
  Branch `feat/debug-deployord1` off `origin/main` `b6cafc5b`. Repro:
  `ecs-rollout-order-check.py` against `git archive origin/main` exits 1
  with R1 on both services and R2 on all four `update-service` calls;
  timeline from run 49880293074's logs (Evidence). Fix `a4d8e9aa`:
  ignore_changes + exact-revision roll + read-back, in ci.yml,
  force-deploy.yml and bin/prod-deploy. Local: static check 0, `--self-test`
  4/4, roll self-test 8/8, deploy-freshness-self-test 25/25, `terraform fmt
  -check` clean, prod `validate` (offline, `-backend=false`) valid,
  actionlint no new findings vs main. Mutating the shipped step (read-back
  disabled, flag removed, the two workflows drifted) fails the roll
  self-test each time (exit 1).
