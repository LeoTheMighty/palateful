---
hash: deployord1
type: debug
created: 2026-12-16T10:30:00-07:00
title: A merge to main rolls the API onto new code before its migration runs
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
status: ready
owner: unassigned
branch: unassigned
blocks: iship1
---

## Goal

On a merge to `main`, API and worker tasks running new code never serve
requests against a schema that their own migration has not yet applied.

## Acceptance criteria

- [ ] Repro: show from `ci.yml` and the ECS state that `terraform-prod`'s
  apply starts the API service rollout before `run-migrator` starts. For
  example, compare a deploy's `terraform-prod` apply time with the API
  service's deployment `createdAt` and the migrator task's start, or add a
  CI assertion that fails while the order is wrong.
- [ ] Root cause documented with the evidence below, re-checked against the
  current `ci.yml` and `terraform/modules/ecs/main.tf`.
- [ ] Fix and regression check, one of the two below. The structural fix
  is preferred because it covers the whole class.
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

## Status log

- 2026-12-16T10:30 — filed by the account-deletion workstream (78df0d), on
  the orchestrating session's request. Severity narrowed after its review:
  the guard runs only on the create path. Not fixed in #152.
