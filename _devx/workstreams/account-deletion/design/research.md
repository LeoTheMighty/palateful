# Research — Account Deletion

Answered by the authoring session directly (no subagent tool), 2026-12-11,
against `origin/main` `2a1c1b9a`. Each finding was read at the cited line.

## RQ1: Which paths create a `users` row from a token?

Three: `services/api/src/dependencies.py:148` (sync `get_current_user`),
`:366` (`get_current_user_async`), `services/api/src/mcp_server/auth.py:159`
(MCP `_authenticate`). Both websocket handlers use `find_by` only
(`routers/v1/shopping_list_router.py:483`, `routers/v1/recipe_book_router.py:255`)
and close on a missing user. `get_optional_user` (`dependencies.py:552`)
delegates to the sync path and swallows `APIException` → anonymous.

## RQ2: What blocks deleting a user and their solo spaces?

FK graph from `Base.metadata` (all models imported). Into `users`: every FK
is CASCADE or SET NULL except `ingredients.submitted_by_id` (no ondelete).
Owner CASCADE on `shopping_lists.owner_id` and `calendars.owner_id`. Into the
spaces: `cooking_logs.pantry_id` (none, NOT NULL), `cooking_logs.recipe_id`
(none), `meal_recipes.recipe_id` (RESTRICT), `meal_events.calendar_id` and
`meal_recurrence_rules.calendar_id` (RESTRICT). `recipe_books` and `pantries`
have no owner column (role on `recipe_book_users` / `pantry_users`, both
`JoinsBase` with `archived_at`). Found while writing E-4's fixture:
`ck_cooking_logs_target` requires exactly one of `recipe_id`/`meal_id`
(`libraries/utils/utils/models/cooking_log.py:44-48`), so those logs must be
deleted, not nulled; `uq_calendar_users_one_owner_active` allows one active
owner per calendar (`models/calendar_user.py:35-40`); the existing calendar
transfer flips roles only and leaves `calendars.owner_id` on the creator
(`services/api/src/api/v1/calendar/update_calendar_member.py:131-137`).

## RQ3: Does deleting an Auth0 user end its sessions?

Not for issued access tokens: they are stateless JWTs valid until `exp`.
Auth0 documents refresh-token revocation as asynchronous and eventually
consistent (auth0.com/docs, "Revoke refresh tokens"). Community answers say
Auth0 revokes stored Sign in with Apple refresh tokens on user delete;
unverified for this tenant.

## RQ4: Where does user media live, and can the API delete it?

Keys are user-prefixed: `recipe-photos/{u}/{recipe}/…` and `uploads/{u}/…`
(parser inputs, `api/v1/recipe/get_photo_upload_url.py:70`,
`api/v1/parser/get_upload_url.py:28`), `results/{u}/…` and `manifests/{u}/…`
(parser outputs, `api/v1/parser/submit_batch_parser_job.py:32,52`,
`libraries/utils/utils/services/aws.py:266`), `imports/{u}/…` (imports,
`api/v1/import_job/get_upload_url.py:107`). The API policy grants
`s3:ListBucket` + `s3:DeleteObject` on all three
(`terraform/modules/iam/main.tf:250-324`). `parser_inputs` is versioned with
no noncurrent expiry (`terraform/modules/s3/main.tf:25-30`); imports expire
at 30 days in prod (`:189-200`).

## RQ5: What telemetry survives, and for how long?

`client_latencies.user_id` / `request_latencies.user_id` SET NULL;
`error_logs.user_id` has no FK. Beat tasks purge error logs and latency
samples older than 30 days (`libraries/utils/utils/services/celery.py:41-65`,
`tasks/admin_tasks/cleanup_error_logs.py:29`,
`tasks/observability_tasks/cleanup_latency_samples.py:34`). Nothing sets
`request.state.user`, so middleware never writes the user id after a
response. Crashlytics is keyed by the account id
(`app/lib/main.dart:223`). RDS backups: 7 days (`terraform/modules/rds/main.tf:163`).

## RQ6: Does the privacy policy match?

No, in three places (`app/web/privacy.html`): AI chats "not persisted"
(they are: `threads`, `chats`); diagnostics "aggregate, not per-person"
(per-user `user_id`); deletion by email only (§7). Crash data called
anonymous although the Crashlytics user id is set.
