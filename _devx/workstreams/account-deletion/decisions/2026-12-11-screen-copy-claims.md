# Delete account screen — what each sentence claims, and why it is true

`app/lib/features/profile/delete_account_screen.dart`. A user decides
something irreversible here on our word alone, and App Review reads it. Each
sentence is a claim about code or infrastructure. A sentence that cannot be
made true without work nobody has done is cut, not softened (D-8). Pinned by
`app/test/features/profile/delete_account_copy_test.dart` and E-6.

Checked 2026-12-11 against `feat/account-deletion` merged with `origin/main`
`e8ae8b37`; the block/report rows re-checked after ugcrb1 merged (`fe6d53d0`). **Kinds:**
- **code**: read at the path.
- **infra**: Terraform; configured, not checked against the live account.
- **3p**: another company's published terms.

## Deleted

| Sentence | Path | Kind |
|---|---|---|
| Your profile, settings and sign-in. | `erasure.py` deletes the `users` row; `delete_account.py` calls `Auth0ManagementClient.delete_user` before commit | code |
| Every recipe book, pantry, shopping list and calendar that only you use, and what is in it — apart from the file copies listed under "What we keep". | `erasure._plan_*` (no other active member → delete; children by CASCADE). Activity rows (`activities.resource_id`, no FK, ids only) of a deleted space are not removed — not user content, not claimed either way | code |
| Your AI assistant chats, imports, favorites, friends and friend requests, the invitations you sent, the people you blocked, and your notifications, feedback and reports. | CASCADE on `users`: `thread.py` (→ `chat.py` CASCADE on thread), `import_job.py`, `parser_job.py`, `user_favorite.py`, `meal_favorite.py`, `friendship.py`, `friend_request.py`, `invitation.from_user_id`, `invite_link.py`, `notification.user_id`, `user_feedback.py` (reports are `user_feedbacks` rows with `category='report'`, ugcrb1), `user_block.py` (both sides) | code |

## Stays with other people

| Sentence | Path | Kind |
|---|---|---|
| Books, lists, pantries and calendars you share stay with the other members. If you own one, another member becomes its owner. | `erasure._plan_membership_spaces`, `_plan_shopping_lists`, `_plan_calendars` (existing or earliest-joined other active member) | code |
| The recipes, notes, photos, list items and cooking history you added to them stay, no longer linked to your account. Your meal plans on a shared calendar pass to its owner. | recipes have no user FK; SET NULL: `recipe_note.py`, `recipe_version.py`, `shopping_list.py` (item added/checked by), `shopping_list_event.py`; `cooking_log.py` has **no user column**, so a log in a surviving pantry on a surviving recipe stays; photos of recipes in shared books are not in `media.media_prefixes`; meal plans: `erasure` reassigns `meal_events` / `meal_recurrence_rules` to the calendar owner | code |
| Notifications and activity other members received about what you did keep the name you had then. | `notification.body` text written with the actor's name (`shopping_list/utils/notifications.py`), `source_user_id` SET NULL; `UserActivity.title` "`{name}` joined `{book}`" (`recipe_book/add_recipe_book_member.py`) belongs to the other user | code |
| Invitations other people sent you stay with them, including any sent to your email address. | `invitation.to_user_id` SET NULL; `to_email` untouched (`claim_invitations.py` only matches on it) | code |
| Shared meal plans lose any recipe that was in a book only you use. | `erasure` deletes `meal_recipes` rows on deleted recipes (`meal_recipes.recipe_id` RESTRICT), and cooking logs on them | code |

## What we keep

| Sentence | Path | Kind |
|---|---|---|
| Your uploaded files and the photos of deleted recipes leave the app with your account, but our file storage keeps copies of them. There is no set date for deleting those copies yet. | `media._delete_prefix` uses `delete_objects` without `VersionId` → delete markers; `parser_inputs` / `parser_outputs` are versioned (`terraform/modules/s3/main.tf` `aws_s3_bucket_versioning`) with **no prod lifecycle** (`parser_outputs_lifecycle` is `count = dev only`); the API role has no `s3:DeleteObjectVersion` (`terraform/modules/iam/main.tf`). True whether or not the purge succeeds (a failed purge leaves the current version, still unreachable from the app). Conservative for the imports bucket, whose noncurrent versions expire after 1 day | code / infra |
| Error records, performance samples and request timings, no longer linked to your account, and a record that an account was deleted (never your email or name). These are deleted about 30 days after they were recorded. | `error_logs.user_id` nulled by `erasure`; latency tables SET NULL; audit row via `erasure.write_audit` (no email/name). Purge: `cleanup_error_logs` (all rows > 30 d, audit rows included; every 24 h) and `cleanup_latency_samples` (30 d, nightly), scheduled in `utils/services/celery.py` `beat_schedule`; the prod worker runs `celery … worker --beat` (`terraform/modules/ecs/main.tf`). "About": a daily job deletes up to a day after 30 | code / infra |
| Server logs, for about 30 days. Database backups, for about 7 days. | CloudWatch `retention_in_days = 30` (api, worker, batch in prod; migrator 7) — AWS deletes expired events within ~72 h, hence "about"; RDS `backup_retention_period = 7`, no manual snapshots in Terraform, final snapshot only on instance destroy | infra |
| Crash reports already sent to Firebase (Google), which carry your account ID. Firebase keeps them for 90 days. | `ErrorReporter.setUserIdentifier(id)` (`app/lib/main.dart`), cleared on logout (`auth_service.dart`); retention: [Privacy and Security in Firebase](https://firebase.google.com/support/privacy) ("Crashlytics retains crash stack traces … and associated identifiers … for 90 days") | code / 3p |
| Reports other people made about you or your recipes, with your account ID and the name you had then. | `api/v1/report/create_report.py` `_describe_target` snapshots `reported_user_id` and `target_label` (`@username` or name) into `user_feedbacks.context`, which has no FK; the row belongs to the reporter (`docs`: ugcrb1 `BLOCK_AND_REPORT.md` § Retention) | code |
| A one-way fingerprint of your sign-in ID, with no email or name, so that an old sign-in can't bring your account back. We keep it. | `deleted_identities` (SHA-256 of the Auth0 `sub`), upserted by `erasure`; nothing deletes it | code |
| Copies held by Auth0, OpenAI and Anthropic under their own terms. Deleting your account here doesn't delete them. | Auth0 tenant logs; OpenAI and Anthropic API retention (up to 30 days each, per [OpenAI data controls](https://developers.openai.com/api/docs/guides/your-data) and [Anthropic](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data)) — not stated as a number here because it is their policy, not ours | 3p |

## Failure messages

| When | Says | Why that is true |
|---|---|---|
| 503 / 46 (no Management credentials) | isn't available, nothing was deleted, try later | raised before `erase_user` |
| 503 / 47 (Auth0 failed) | couldn't finish; your data hasn't been deleted; try again | every row change rolled back. The identity may be gone after a timeout. A retry finishes the job, because Auth0 answers 404 and that counts as success |
| 403 / 48, 400 / 49 | nothing was deleted | raised before `erase_user` |
| 401 / 45 | treated as deleted → sign out | only the tombstone guard raises 45: an earlier attempt committed |
| anything else (500, timeout, no connection) | couldn't confirm whether it was deleted; try again | a response can be lost after commit, and `commit()` can fail after Auth0 deleted the identity |

**Cut, not softened:** the 503 pointer to `palateful.app/delete-account`. Its
only path is email → `delete_user.py`, which hands nothing over
(`debug-dlshared1`), so this screen's description would be false for anyone
who followed it. The 503 cannot appear once Leo provisions the M2M secret,
and that is #152's merge precondition. So cutting it costs nothing in production.

## When this table changes

- **PR #160 applied** (30-day noncurrent expiry on both parser buckets;
  `terraform-prod` 2026-12-16, run 49871175253). After a successful purge, the
  copies are now deleted 30 days later. A failed purge still leaves the current
  version with no expiry. So "deleted 30 days later" also needs failed purges
  retried or swept. Until then, "no set date" understates deletion and never
  overstates it. Any change ships in an app release.
- **`debug-dlshared1` fixed** (`delete_user.py` calls `erase_user`): a
  fallback pointer may come back.
- Any new FK into `users`, or a change to a retention setting named above:
  re-check the row.
