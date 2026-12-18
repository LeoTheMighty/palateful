# Privacy policy claims — every sentence and the code that makes it true

`app/web/privacy.html` (v1.1, story `pvpol1`) and
`app/web/delete-account.html` make claims about what Palateful's code does.
App Review compares those claims with the App Privacy label and with the app;
Play compares them with the Data safety form (`ANDROID.md` Section 15). This
file is the list: each factual sentence, the code path that makes it true, and
whether that was read at the line or is assumed.

**Rules.** A sentence with no code path is deleted from the page, not
softened. A sentence that is a commitment rather than a description of code is
marked **promise** and is Leo's to sign. When you change code that a row cites,
change the page and this row in the same PR. `docs/AI_CONSENT.md` (aicns1) is
the source for section 3's AI rows; `docs/BLOCK_AND_REPORT.md` (ugcrb1) for
blocks and reports; `_devx/workstreams/account-deletion/` for section 7.

## Where the cited code is

Written 2026-12-11. Several claims describe code that is on an open PR, not
yet on `main`. The policy must not go live before those PRs do (see the PR's
merge order). Line numbers are at these commits:

| Ref | Branch / PR | Commit |
|---|---|---|
| `main` | `main` | `113f250b` (branch point); `cd6d8787` re-checked for iospm1 |
| `AD` | `feat/account-deletion`, PR #152 — **merged, `bad939de`** | `e713da8a` (re-checked 2026-12-18 against `bad939de` for rows 4.9 and 7.6: `media.py:37-49,52-64,67-85`, `erasure.py:289-296` and `delete_account.py:86-90` cite the same code on `main`; re-checked 2026-12-11 after adl104 `8e45e027` cut the app's link to `/delete-account`; `erasure.py`, `media.py`, `guard.py` unchanged since `39665638`) |
| `C1` | `feat/dev-aicns1`, PR #153 — **on `main` since `e8ae8b37`** (#155 was stacked on it) | `51b7bf8f` |
| `C2` | `feat/dev-aicns2`, PR #155 — **merged, `e8ae8b37`** | `6c65c81a` |
| `UG` | `feat/dev-ugcrb1`, PR #154 — **merged, `fe6d53d0`** | `30cdc4d4` (re-checked 2026-12-16 against `fe6d53d0`: every cited file is identical; the migration changed only `down_revision`, and both `user_blocks` foreign keys still `CASCADE`) |
| `SW` | `feat/dev-stweb1`, PR #147 | `0056514c` |
| `PN` | `feat/dev-pvnote1` (pvnote1), based on `feat/dev-pvpol1` | see the PR; line numbers at its head |

Kinds: **code** (read at the line) · **infra** (Terraform; configured in code,
not checked against the live AWS account — this story runs nothing against
production) · **3p** (another company's behaviour; not provable from our code)
· **promise** (a commitment; Leo signs) · **carried** (v1.0 text kept as is;
still a promise, Leo re-signs).

## What changed in 1.1 (the box)

Each bullet restates a row below: chats stored (3.10), diagnostics linked
(2.13–2.16), AI on imports with consent (3.1–3.7), in-app deletion (7.1),
in-app deletes kept until the account is deleted (4.1, 3.12),
blocks/reports and visibility (2.6–2.11), contact address (SW: `ANDROID.md`
pin, Leo 2026-12-11, `INTERVIEW.md`).

## 1. Who we are

| # | Claim | Code path | Kind |
|---|---|---|---|
| 1.1 | iPhone and Android apps, and a web app at palateful.app | `app/ios/`, `app/android/`; web: `.github/workflows/ci.yml` `deploy-web` (`wrangler pages deploy build/web`) | code |
| 1.2 | Contact is `support@palateful.app` | `ANDROID.md` "Developer contact email" pin, enforced by `tools/web-pages-check.py` (SW) | code; delivery depends on MANUAL "Make support@palateful.app deliver" (SW) |

## 2. Data we collect

| # | Claim | Code path | Kind |
|---|---|---|---|
| 2.1 | Sign-in through Auth0: Apple, Google, or Auth0's own page | `app/lib/features/auth/login_screen.dart:240-279` (`google-oauth2`, `apple`, default) ; `app/lib/core/services/auth_service.dart:295` | code |
| 2.2 | We get a stable id, email, name, picture link, email-verified, and other token profile claims | `services/api/src/dependencies.py:148-156` (provisioning), `:174-198` (`_finalize_auth`: all claims except technical ones → `auth0_profile`); async twin `:363-410`; `libraries/utils/utils/models/user.py:38-42,86` | code |
| 2.3 | We never receive your password | no password column (`user.py`); sign-in is Auth0 web auth (`auth_service.dart:295`) | code |
| 2.4 | We store username, display name, onboarding, notification settings, AI answer | `user.py:43,47-52,88-110`; AI: C1 `user.py:23-60` | code |
| 2.5 | Recipes, books, meal plans, calendars, pantry, lists, cooking history, favorites, timers in our DB; photos in file storage; both on AWS | `libraries/utils/utils/models/` (`recipe*.py`, `meal*.py`, `calendar*.py`, `pantry*.py`, `shopping_list*.py`, `cooking_log.py`, `user_favorite.py`, `active_timer.py`); photos `recipe-photos/{u}/…` `services/api/src/api/v1/recipe/get_photo_upload_url.py:70`; RDS `terraform/modules/rds/main.tf`; S3 `terraform/modules/s3/main.tf` | code / infra |
| 2.6 | Import sources; our servers download a linked page | `libraries/utils/utils/tasks/import_tasks/parse_source_task.py:72`; fetch UA `libraries/utils/utils/services/recipe_extractors/__init__.py:246` | code |
| 2.7 | Most uploads deleted automatically after 30 days (S3 lifecycle runs asynchronously, so not "30 days after" to the hour) | `/v1/imports/upload-url` (`app/lib/core/services/api_client.dart:733`, `services/api/src/api/v1/import_job/get_upload_url.py:107`) → imports bucket, `terraform/modules/s3/main.tf:189-230` (`expiration 30` in prod, noncurrent 1 day) | infra |
| 2.8 | Photos uploaded for text reading are read on our own servers, and they and the text are kept until account deletion | `/v1/parser/upload-url` (`api_client.dart:661`) → `uploads/{u}/…` in `parser_inputs` (`services/api/src/api/v1/parser/get_upload_url.py:28`); OCR results `results/{u}/` in `parser_outputs`; neither bucket has a prod lifecycle (`s3/main.tf:101-116` is dev-only); HunyuanOCR on AWS Batch (`services/parser`); photo items `watch_parser_job_task.py:161`, `extract_recipe_task.py:181-184`; purged at deletion AD `media.py:37-49` (but see 4.9) | code / infra |
| 2.9 | Members see everything in a shared space and your display name | membership endpoints, e.g. `api/v1/recipe_book/add_recipe_book_member.py:76-80`, `shopping_list/list_members.py:64` | code |
| 2.10 | Shared list / calendar members and meal-event participants see your email | `api/v1/shopping_list/list_members.py:64`, `shopping_list/update_member.py:95`, `calendar/list_calendar_members.py:50`, `meal_event/get_meal_event.py:99` | code |
| 2.11 | With a username, any signed-in user finds you by username or name and sees username, name, picture | `api/v1/user/search_users.py:40-56,117-119`; auth `routers/v1/user_router.py:202` | code |
| 2.12 | Public book: anyone views without sign-in, recipes searchable; share link until turned off | `routers/v1/recipe_router.py:181-188,527-548` (no auth); `recipe_book/get_public_recipe_book.py:27`; `search/unified_search.py:320,495,663`; `recipe/revoke_recipe_share.py:40`; owner-only toggle `recipe_book/update_recipe_book.py:60-75` | code |
| 2.13 | Email invitations store the address to match on sign-up | `models/invitation.py:37`; `invitations/send_invitation.py:72`; `invitations/claim_invitations.py:28` | code |
| 2.14 | Palateful's servers do not send email | no email-sending client in `services/api/src`, `services/worker/src`, `libraries/utils/utils` (grep for SES/SMTP/SendGrid/Mailgun/Postmark/`send_email`: 0 hits, 2026-12-11). `notification_preferences.email_digest` and `notifications.email_address` exist but nothing sends | code |
| 2.15 | Friends, requests, invitations stored | `models/friendship.py`, `friend_request.py`, `invitation.py` | code |
| 2.16 | Block: stored; ends friendship, declines requests, cancels invitations, stops new ones, hides from search; not told; shared spaces stay; past block kept until either account deleted | UG `api/v1/user_blocks/block_user.py:148-172`; UG `user_blocks/guard.py:35,106`; UG `models/user_block.py:8,35-42` (archive on unblock, CASCADE both sides); UG `docs/BLOCK_AND_REPORT.md` "What a block does" | code (UG) |
| 2.17 | Report: who/what, reason, details, snapshot of username/name or title; reaches us by push and admin inbox | UG `api/v1/report/create_report.py:43,82,109-138`; push `libraries/utils/utils/tasks/notification_tasks/notify_admins_new_feedback.py:80-92` | code (UG) |
| 2.18 | Feedback (Send Feedback, shake) stored with account + app version, platform, screen; pushed to us with the start of the message | `app/lib/features/profile/widgets/feedback_sheet.dart:89-91`; `models/user_feedback.py:33-40`; `notify_admins_new_feedback.py:80-83`; shake: `app/lib/core/shake/` | code |
| 2.19 | Push token, permission choice, settings stored with account | `user.py:88-110`; `api/v1/user/push_tokens.py:19-101` | code |
| 2.20 | Sent via FCM; Android directly, iPhone via APNs; notification text passes through Google and Apple | `libraries/utils/utils/services/push_notification.py:1-20`; example text `api/v1/shopping_list/utils/notifications.py:72-73` | code |
| 2.21 | App performance samples (start, screen, request, jank; MetricKit; JankStats), with app version, platform, device class, templated route; linked to account when signed in | `models/client_latency.py:81-96`; `api/v1/client_latency/ingest.py:9-11,199-201,240`; redaction `app/lib/core/router/route_redaction.dart:38`, `perf_navigator_observer.dart:113`, `perf_timing_interceptor.dart:76`; `metrickit_bridge.dart`, `jankstats_bridge.dart` | code |
| 2.22 | Server request timings are **not** linked to the account | `models/request_latency.py:31` has the column, but `middleware/latency_capture.py:78` reads `request.state.user` and nothing sets it (grep `request.state.user =`: 0 hits) | code |
| 2.23 | Error records: message, location, failing request, app notes; app's carry the account; some server ones do | `models/error_log.py:17-32`; app mirror `app/lib/core/services/error_reporter.dart:46,229,376-390`, `api/v1/user/record_client_error.py:64`; server `libraries/utils/utils/api/endpoint.py:254-291,317-331` | code |
| 2.24 | Crashlytics: device, OS, app version, error, screen, recent screens/events, failing request, account ID | `app/lib/main.dart:223` (`setUserIdentifier`); `error_reporter.dart:185-187,297-320,390,521-523` | code |
| 2.25 | ~~Firebase Performance~~ — **removed from the page, 2026-12-18.** The SDK left the app in deps1 (#172, `a33a8433`; Leo 2026-12-17): `git grep -i firebase_performance origin/main -- app/` is empty, `app/pubspec.yaml` lists only `firebase_core`, `firebase_crashlytics`, `firebase_messaging`, and `firebase_http_metric_interceptor.dart` is gone. The page now names no performance SDK; v1.1 goes live with iship1's build, which carries deps1 | removed |
| 2.26 | Server logs include each request's address (search text) and sign-in token details, incl. the Auth0 id | `services/api/src/dependencies.py:145,363` (`logger.info(f"Claims: {claims}")`, every authenticated request); `LOGGING_LEVEL=INFO` `terraform/modules/ecs/main.tf:303`; uvicorn access log on by default (`services/api/Dockerfile:117`, no `--no-access-log`; no command override in the task definition), request line includes the query string | code / infra |
| 2.27 | Samples, timings, error records deleted **about** 30 days after recording (a daily job deletes rows older than 30 days, so up to a day later) | `tasks/observability_tasks/cleanup_latency_samples.py:34-69`; `tasks/admin_tasks/cleanup_error_logs.py` (all rows, incl. `service='audit'`); beat `services/celery.py:48-52,64-67`; beat runs in the worker `terraform/modules/ecs/main.tf:427` (`--beat`) | code / infra (beat not checked live) |
| 2.28 | Server logs kept **about** 30 days (CloudWatch deletes expired events up to ~72 h after retention ends) | `terraform/modules/ecs/main.tf:236-250` (api, worker: 30); batch `terraform/modules/batch/main.tf:302` (30 in prod); migrator 7 | infra |
| 2.29 | Firebase keeps crash reports 90 days and then starts deleting them | [Privacy and Security in Firebase](https://firebase.google.com/support/privacy): Crashlytics keeps them "for 90 days before starting the process of removing it from live and backup systems" (read 2026-12-11). "Up to"/"within 90 days" overstated it: Firebase gives no deadline | **3p** |
| 2.30 | The app downloads typefaces from Google Fonts; this page loads one | `app/lib/core/theme/app_theme.dart:24-36` (`GoogleFonts.*`, no `allowRuntimeFetching = false`); no bundled fonts in `app/pubspec.yaml`; page `<link href="https://fonts.googleapis.com/…">` | code |

## 3. Who we share data with

AI rows restate C1 `docs/AI_CONSENT.md` (17 paths). Row numbers there in
brackets.

| # | Claim | Code path | Kind |
|---|---|---|---|
| 3.1 | Asked before any AI feature sends content; one answer covers all; off until yes | C1 `user.py:37-49` (`has_ai_consent`: granted **and** current version; NULL is not consent); backstop C1 `services/ai_consent.py:86,101,132` | code (C1) |
| 3.2 | Change it at Profile → AI features | C2 `profile_screen.dart:868`, `ai_consent_settings_tile.dart:10,110` | code (C2) |
| 3.3 | Today every AI feature uses OpenAI; assistant and suggestions can switch to Anthropic | `libraries/agent/agent/config.py:18` (default `openai`); `agent/llm/provider.py:108-135`; prod sets only `OPENAI_API_KEY`/`OPENAI_MODEL` `terraform/modules/ecs/main.tf:313,335,441,452` (no Anthropic key, no `AGENT_DEFAULT_PROVIDER`); extractors and embeddings call OpenAI directly (rows below) | code / infra |
| 3.4 | Imports: photo → OCR text; shared image → image; audio/video → recording; video link → title/description/captions or audio; page without JSON-LD → ≤32 kB; JSON-LD → ingredient lines + address; PDF → ≤16 kB | [8] `extract_recipe_task.py:181-184`, `text_extractor.py:268`; [9] `vision_extractor.py:209`; [4][6] `audio_extractor.py:74`; [10]; [11] `ai_extractor.py:242`; [12] `ingredient_parse.py:44`; [5][7] `pdf_extractor.py:89` | code |
| 3.5 | Saving/editing: name + description for vibes; name, description, tags, vibe for search index | [13] `api/v1/search/generate_recipe_embedding.py:61`; [14] `:29` | code |
| 3.6 | Search: the query | [15] `search/unified_search.py:552` | code |
| 3.7 | Assistant: messages, history, looked-up results; recipe ideas: ingredients, cuisine, diet; suggestions (when run): pantry, expiring, preferences; vibes backfill only for consenting owners' books; MCP same gates | [1] `api/v1/chat/agent_loop.py:107`; [2] `libraries/agent/agent/tools/recipes.py:373-376`; [3] `agent/graph/nodes.py:146` (no beat entry today); [17] `scripts/backfill_vibes.py` (C1 SQL filter); [16] `services/api/src/main.py:13-19` | code (C1 for gates) |
| 3.8 | Photo OCR and the assistant's recipe search run on our servers; search results then go into the conversation | C1 `AI_CONSENT.md` "Reviewed and not gated" (HunyuanOCR; `SearchRecipesTool` local sentence-transformers); [1] tool results | code |
| 3.9 | Without consent: what is off, what keeps working (PDF as one recipe) | C1 `AI_CONSENT.md` "What declining does", rows 5/7/12 | code (C1) |
| 3.10 | Withdrawal applies from the next unit of work; streaming reply finishes; sent data not recalled; past chats, vibes, indexes kept | C1 `AI_CONSENT.md` "Withdrawal" | code (C1) |
| 3.11 | Shared books: consent is the actor's; a member's edits and assistant conversations can send recipes you wrote | C1 `AI_CONSENT.md` "Shared recipe books" | code (C1) |
| 3.12 | Assistant conversations stored with your account until the account is deleted; deleting one in the app hides it and it stays stored | `models/chat.py:19-33`; `models/thread.py:25` (CASCADE on the account); in-app delete is soft: `api/v1/chat/delete_thread.py:25` sets `archived_at`, and nothing purges archived rows (**`debug-softdel1`**). v1.1's first draft said "until you delete them": no code path | code |
| 3.13 | We store answer, version, time; changes logged, logs kept 30 days | C1 `user.py:23-29`; C1 `api/v1/user/set_ai_consent.py:34,67` (`AiConsentChange` → `error_logs`); purge 2.27 | code (C1) |
| 3.14 | Providers handle data under their own terms; account deletion does not delete their copies | no provider deletion call anywhere; AD `design/agent.md:49` (out of scope) | code (negative) + **3p** |
| 3.15 | Auth0 holds the sign-in identity; deleted when you delete your account | AD `account_deletion/auth0_management.py:71-82`; AD `api/v1/user/delete_account.py:63-83` | code (AD) |
| 3.16 | AWS runs servers, DB, storage, logs, OCR, in the US | `terraform/production.tfvars:4` (`us-east-1`); `terraform/modules/{ecs,rds,s3,batch}` | infra |
| 3.17 | Google: Crashlytics, FCM, Sign in with Google, Fonts, Play | rows 2.20, 2.24, 2.1, 2.30 (Performance removed: 2.25); Play: `ANDROID.md` | code |
| 3.17a | Firebase libraries also send an installation identifier and basic device details | `firebase_core`, `firebase_crashlytics`, `firebase_messaging` in `app/pubspec.yaml:51-53` (`firebase_performance` removed, 2.25); what they collect on their own is Google's | **3p** |
| 3.18 | Apple: Sign in with Apple, APNs, App Store | 2.1, 2.20 | code |
| 3.19 | Cloudflare hosts palateful.app and forwards support@ email | `ci.yml` `deploy-web` (`wrangler pages deploy`); email routing: SW `MANUAL.md` (precondition of #147) | code / infra (email: **assumed** until MANUAL item done) |
| 3.20 | No selling, no sharing with advertisers | — | **promise** (carried) |
| 3.21 | No advertising SDKs | `app/pubspec.yaml` dependencies (none); `app/ios/Runner/PrivacyInfo.xcprivacy` `NSPrivacyTracking false` (main `cd6d8787`) | code |

## 4. How long we keep your data

| # | Claim | Code path | Kind |
|---|---|---|---|
| 4.1 | Account and content until the account is deleted. Deleting a book deletes it and its recipes; recipes, notes, lists and items, calendars, meal plans, pantry items, timers and conversations are only marked deleted and stay until the account is deleted; shared additions stay | hard: `recipe_book/delete_recipe_book.py:64` (recipes `ondelete=CASCADE`, `models/recipe.py:60-61`). Soft (`archived_at`, no purge anywhere): `recipe/delete_recipe.py:51`, `recipe/delete_recipe_note.py`, `shopping_list/delete_shopping_list.py`, `shopping_list/delete_item.py`, `calendar/delete_calendar.py`, `meal_event/delete_meal_event.py`, `pantry/delete_ingredient.py`, `timer/delete_timer.py`, `chat/delete_thread.py` (**`debug-softdel1`**). Account deletion: §7 rows | code |
| 4.2 | Conversations until the account is deleted, including ones deleted in the app | 3.12 | code |
| 4.3 | Import uploads after 30 days; text-reading photos and their text until account deletion | 2.7, 2.8 | infra |
| 4.4 | Samples, timings, errors about 30 days | 2.27 | code / infra |
| 4.5 | Server logs about 30 days | 2.28 | infra |
| 4.6 | Crash reports: Firebase keeps them 90 days, then starts deleting | 2.29 | **3p** |
| 4.7 | Database backups about 7 days | `terraform/modules/rds/main.tf:163` (`backup_retention_period = 7`); no manual snapshots in Terraform; final snapshot only on instance destroy (`:165-166`) | infra |
| 4.8 | Push tokens until logout on that device or account deletion | logout `app/lib/features/profile/profile_screen.dart:618` (`unregisterToken`), `push_tokens.py:67-101`; deletion: column on `users` row | code |
| 4.9 | Recipe photos and photos uploaded for text reading stay in storage when replaced or deleted (photo, recipe or book) in the app. At account deletion, the uploads and the photos of recipes deleted with it are removed and storage deletes its copies after 30 days. Photos of recipes in books deleted earlier, and files a failed removal left, stay with no set date | normal use deletes no S3 object: no `delete_object` in `services`/`libraries` on `main` outside AD; keys unique per upload (`recipe/get_photo_upload_url.py:70`, `services/recipe_image_promotion.py:60`). Account deletion: AD `account_deletion/media.py:37-49` (prefixes: `uploads/{u}/`, and `recipe-photos/{u}/{r}/` only for `erasure.deleted_recipe_ids`, AD `erasure.py:289-296`), `:52-64` (`delete_objects` without `VersionId` → delete markers), `:67-85` (a failure writes one audit row; no retry); background task AD `delete_account.py:86-90`. Versioned buckets `terraform/modules/s3/main.tf:25-30,75-80`; the 30-day expiry of delete-marked copies is **PR #160** (`noncurrent_version_expiration { noncurrent_days = 30 }` on both parser buckets). The "no set date" clause: **`debug-s3orph1`**. Leo's decision 2026-12-11 ("Add 30-day expiry") holds for what #160 covers; the clause covers what it cannot reach | code + infra — **#160 discharged 2026-12-18:** merged `991c2b74`; the `terraform-prod` job of run 49871175253 (push of `991c2b74`) concluded success, and MANUAL records "2 added"; the orchestrating session read both prod buckets' lifecycle (`expire-noncurrent-versions`, Enabled, `NoncurrentDays` 30, versioning Enabled; relayed, not re-read by pvpol1). The `TODO(#160)` holds are deleted. **Why the 30 days stays true in every path:** a successful purge delete-marks each object, its data becomes a noncurrent version, and #160 expires that 30 days later. A purge that raises leaves later prefixes' objects current, and so does a per-key failure inside `delete_objects` (`Quiet: True` returns only errors, and `media.py:61` does not read them, so no audit row either). No rule expires a current version, so those files are the page's "any file that this removal fails on … no set date". Photos of recipes in books deleted earlier are never listed, so they stay current too. The in-app screen keeps "no set date" for all of it (AD D-8): a shipped binary cannot tell whether a purge succeeded |

## 5. Children — carried (promise). Not a description of code.

## 6. Your rights

| # | Claim | Code path | Kind |
|---|---|---|---|
| 6.1 | In the app: profile, Export Collection, AI answer, delete account | `profile_screen.dart:743-776` (Display Name, Username, Export Collection); `api/v1/user/export_recipes.py:19-27`; 3.2; 7.1. (Not listed: deleting assistant conversations — the assistant's only in-app entry is admin-only, `profile_screen.dart:817-834`, also on C2) | code |
| 6.2 | GDPR/CCPA list; "we honor them for every user" | — | **carried** |
| 6.3 | Email from your account address; respond within 30 days | — | **promise** (carried from v1.0) |

## 7. Deleting your account

| # | Claim | Code path | Kind |
|---|---|---|---|
| 7.1 | Profile → Delete account (Profile tab, under Account, below Logout); type DELETE; immediate; no undo | AD `profile_screen.dart:887-911` (`Account` header, `Logout`, `Delete account`); AD `delete_account_screen.dart:28,216,237` (`DELETE`, the field, `Delete my account`); tab `app/lib/shared/widgets/scaffold_with_bottom_nav.dart:117,173`; AD `routers/v1/user_router.py:92-93`; D-1 AD `decisions/2026-12-11-product-decisions.md` | code (AD) |
| 7.2 | If you cannot use the app, see /delete-account | the page exists (`app/web/delete-account.html`). **Removed:** "or it says deletion isn't available". AD adl104 (`8e45e027`) cut the app's link to this page, and the 503 it named cannot occur once the Auth0 M2M secret is provisioned (#152's merge precondition). The app does not link to `/delete-account` | code |
| 7.3 | Deleted: account row (profile, username, settings, push tokens, AI answer) and Auth0 identity | AD `erasure.py:331`; 3.15 | code (AD) |
| 7.4 | Deleted: every space only you use, and its contents | AD `erasure.py:122-259` (plan), `:316-319` (delete; children by CASCADE) | code (AD) |
| 7.5 | Deleted: conversations, imports, favorites, friends, requests, sent invitations and invite links, blocks, sent feedback/reports, notifications | CASCADE FKs: `thread.py:25`, `import_job.py:64`, `user_favorite.py:25`, `meal_favorite.py:38`, `friendship.py:30,35`, `friend_request.py:23,29`, `invitation.py:25`, `invite_link.py:28`, `user_feedback.py:35`, `notification.py:44`, `user_activity.py:37`, `suggestion.py:41`, UG `user_block.py:37,42` | code |
| 7.6 | Uploads, photos of recipes deleted with the account and their OCR text leave the app straight away; storage deletes its copies after 30 days, except failed removals and photos of recipes in books deleted earlier (no set date). Listed under "Kept for a while", not "Deleted straight away" | 4.9. Same fact as the screen's row "Your uploaded files and the photos of deleted recipes … no set date" (AD `_devx/workstreams/account-deletion/decisions/2026-12-11-screen-copy-claims.md`). The screen stays conservative because a shipped binary cannot know whether #160 was applied; this page deploys on merge; #160 is merged and applied (4.9) | code + infra (#160 discharged, 4.9) |
| 7.7 | Shared spaces stay; a member becomes owner; your recipes, notes, photos, items, edits, cooking history stay unlinked; meal plans pass to calendar owner; a shared meal plan loses recipes that were in a book only you use | AD `erasure.py:122-259` (handover), `:321-327` (meal plans), `:299` (`DELETE FROM meal_recipes` for deleted recipes; same row in the screen's table); recipes have no user FK; SET NULL: `recipe_note.py:28`, `recipe_version.py:36`, `shopping_list.py:110,184,199`, `shopping_list_event.py:46`, `activity.py:24`; `cooking_log.py` has no user FK | code |
| 7.8 | Others' notifications/activity keep your name | `recipe_book/add_recipe_book_member.py:66-70` (`UserActivity.title` with name, owned by the owner); `notification.py:28-29,52` (text kept, `source_user_id` SET NULL); shopping-list push `shopping_list/utils/notifications.py:140-153`. **Not claimed:** `shopping_list/utils/events.py:167-182` would snapshot name + email in a `member_joined` event, but nothing calls `log_member_joined` (grep, 2026-12-11) — if something starts to, add the sentence back | code |
| 7.9 | Invitations others sent you stay in their accounts; one sent to your email keeps the address | `invitation.py:25` (CASCADE on sender), `:32` (SET NULL on recipient), `:37` (`to_email` untouched); AD `erasure.py` does not touch invitations | code |
| 7.10 | A report about you stays, with your id and username/name then | UG `create_report.py:109-112`; UG `BLOCK_AND_REPORT.md` "Retention" | code (UG) |
| 7.11 | Samples, timings, error records unlinked, deleted about 30 days after recording; a deletion record (id + counts, no email/name) too | `client_latency.py:93` (SET NULL); AD `erasure.py:330` (`error_logs` nulled); AD `erasure.py:345-364` (`AccountDeletionAudit`, `user_id` NULL); purge 2.27 | code |
| 7.12 | Server logs about 30 days; backups about 7 days | 2.28, 4.7 | infra |
| 7.13 | Crashlytics keeps the account ID; Firebase keeps reports 90 days, then starts deleting; we don't delete sooner | 2.24; 2.29; AD `design/agent.md:49` (Firebase deletion out of scope) | code + **3p** |
| 7.14 | Auth0, Firebase, OpenAI, Anthropic copies not deleted | 3.14; 7.13 | code (negative) + **3p** |
| 7.15 | A SHA-256 of the sign-in identifier is kept; same identity refused within an hour, then a new empty account | AD `erasure.py:334-344`; AD `account_deletion/guard.py:37,44`; AD `models/deleted_identity.py:28-29`; kept with no expiry (AD `design/agent.md:148`) | code (AD) |

## 8. Data transfers

| # | Claim | Code path | Kind |
|---|---|---|---|
| 8.1 | Servers and DB in the US (AWS us-east-1) | `terraform/production.tfvars:4` | infra |
| 8.2 | Consent to US processing; subprocessors' standard contractual clauses | — | **carried** |

## 9. Updates

| # | Claim | Code path | Kind |
|---|---|---|---|
| 9.1 | Effective date, version and the "what changed" box show the current version | the page itself | code |
| 9.2 | A material change is announced in the app the next time you open it, with a link here | PN `app/lib/features/privacy_policy/privacy_policy_notice.dart` (the notice, mounted in `shared/widgets/scaffold_with_bottom_nav.dart`); PN `app/lib/core/privacy_policy/privacy_policy.dart:19` (`kPrivacyPolicyVersion`, the show-now rule); PN `libraries/utils/utils/models/user.py` (`PRIVACY_POLICY_VERSION`, `privacy_policy_needs_notice`, the per-user record); PN `services/api/src/api/v1/user/acknowledge_privacy_policy.py`; `tools/privacy-policy-version-check.py` keeps the page's version and the app's one value. `docs/PRIVACY_POLICY_NOTICE.md`. Leo chose in-app over email 2026-12-11 — Palateful cannot send email (2.14) | code (PN) — merge precondition stands: v1.1 goes live with the release that ships pvnote1 |

## 10. Free forever — carried verbatim (promise). `tools/copy-grep-allowlist.txt` pins its lines.

## /delete-account page

Same claims as §7 (7.1–7.15) plus:

| # | Claim | Code path | Kind |
|---|---|---|---|
| D.1 | Email from the account's address with subject "Delete my account"; we confirm and delete within 30 days | operator path: `services/api/scripts/delete_user.py` | **promise** (30 days carried from v1.0; Leo confirmed 2026-12-11) |
| D.2 | An email deletion is the same deletion as in the app | **`debug-dlshared1`** (AD, filed): make `delete_user.py` call `erase_user`. Today it orphans solo books and cascades shared lists/calendars away | merge precondition (Leo's decision 2026-12-11), **held mechanically** by a `TODO(dlshared1)` comment on the page; delete it once dlshared1 is fixed |

## Corrected before merge (2026-12-11, after the account-deletion session's cross-check)

The account-deletion session checked its screen against this ledger and
sent four corrections. All were confirmed here against the code. Checking
them turned up three more errors.

- "Earlier copies of deleted or replaced photos … kept 30 days" — nothing
  deletes a photo in normal use, the account purge misses photos of
  recipes in books deleted earlier, and a failed purge is never retried
  (4.9, `debug-s3orph1`).
- "Until you delete them [conversations]" and "until you delete it
  [content]" — in-app deletes are soft, with no purge (3.12, 4.1,
  `debug-softdel1`).
- "Within / up to 90 days" (Firebase), and bare "30 days" / "7 days" for
  jobs and AWS services that run late (2.27–2.29, 4.4–4.7) — now "about",
  or Firebase's own wording.
- "The app links here when deletion is unavailable" — cut by AD
  `8e45e027` (7.2).
- The uploaded-files bullet moved from "Deleted straight away" to "Kept
  for a while". "Kept for a while, no longer linked to your account" lost
  its "no longer linked" clause, because the crash reports listed under it
  keep the account ID.

## Corrected 2026-12-18 (refresh onto `main` after #152, #160, #172)

- Firebase Performance is gone from the app (deps1, #172), so section 2's
  bullet and section 3's mention are deleted (2.25, 3.17, 3.17a), and so is
  `ANDROID.md` Section 15 Block 7's "Shared with Google Firebase".
- The three `TODO(#160)` holds are deleted: #160 is merged and applied
  (4.9). The 30-day sentences already carry the exception for files a
  removal fails on, which no lifecycle rule reaches.
- IP addresses: the only IP sentence on the page is Google Fonts (2.30),
  still true (`app_theme.dart` uses `GoogleFonts.*`, no bundled fonts, no
  `allowRuntimeFetching = false`). No sentence claims anything about IPs at
  our servers, and none is added. The API reads a client IP in one place,
  `api/v1/client_latency/ingest.py:109-128`: the left-most
  `X-Forwarded-For` entry keys an in-memory rate limit for signed-out
  samples (10 per rolling 60 s, `:69-72`), never stored. The uvicorn access
  log (2.26) records the peer address, which is the load balancer's: uvicorn
  0.34.3 (`services/api/poetry.lock`) trusts `X-Forwarded-For` only from
  `FORWARDED_ALLOW_IPS`, default `127.0.0.1` (`uvicorn/config.py:333-334`),
  and nothing in `services/` or `terraform/` sets it. That last point is read from config; **NOT VERIFIED** against the
  live log group (a CloudWatch read would settle it). The ALB has no
  access-log block in `terraform/modules/alb/main.tf`.

## Deleted from v1.0 because no code path supports them

- "Performance data is aggregate, not per-person" — false (2.21, 2.24).
- "We do not persist AI chat content … except a small random sample for 90
  days" — false (3.12); no sampling code exists.
- "Crash reports do not include … account email" plus "anonymous install
  identifier" — replaced by what is sent (2.24).
- "Firebase … never receives your recipe content" — notification text and
  request URLs reach Firebase (2.20, 2.25).
- "Firebase receives the URL … with the same redaction" — false (2.25).
- "Nothing is shared publicly or discovered by other users without an
  invitation" — false (2.11, 2.12).
- "Audio memos and video memos you add" — recipes store no audio or video;
  those are import sources (2.6, 2.7).
- "We do not opt into training-data contribution" (OpenAI, Anthropic) — an
  account setting no code shows. Re-add only if Leo confirms it.
- "Backups … age out within an additional 30 days, after which no copy
  remains" — backups are 7 days, and photo versions are kept (4.7, 4.9).
- "Anthropic … routed when selected as the backend" as a current recipient —
  not configured in prod (3.3).
