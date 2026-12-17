# Deployment

How to ship Palateful to production. The repo has three independently
deployable surfaces — backend, web, and iOS. Backend and web deploy from
GitHub Actions on every merge to `main`, with a manual script under `bin/`
as the fallback. iOS builds through Xcode Cloud (or `bin/prod-ios-deploy`)
to TestFlight. Getting from TestFlight to the App Store takes App Store
Connect clicks that only Leo can make (§ "App Store (public) release").

## Backend (API + Worker + Migrator)

### CI (standard path)

**Every merge to `main` is a production deploy, and nothing asks for
approval.** There is one workflow, `.github/workflows/ci.yml` ("CI &
Deploy"). There is no `deploy.yml`. On a push to `main` it runs the quality
jobs (lint, test, check-models, flutter-test, terraform). Once those pass,
the same run carries on into the deploy jobs: `deploy-web`,
`detect-changes`, `resolve-tags`, `deploy-images`, `terraform-prod`,
`run-migrator` and `deploy-services`. The header of `ci.yml` says what each
one does, and `tools/deploy-affected.sh` decides which pushes build images.

The deploy jobs set `environment: production`, but that environment has
no protection rules, so there is no approval prompt:

```bash
gh api repos/LeoTheMighty/palateful/environments \
  --jq '.environments[] | "\(.name)\t\(.protection_rules)"'
# -> production	[]        (read 2026-12-11)
```

The comments at the top of `ci.yml` and `force-deploy.yml` claim that
GitHub's required-reviewer gate applies. It does not: there are no rules
for it to apply.
Whether to add a real gate is an open decision for Leo (`dgate1`,
`INTERVIEW.md`). Until he makes it, treat a merge to `main` as a deploy.

`ci.yml` sets `cancel-in-progress` for each ref. A second merge to `main`
therefore cancels the first one's run, deploy jobs included, even
mid-`terraform-prod`.

**Migrations run before new code serves (deployord1, 2026-12-17).**
`terraform-prod` registers new API and worker task-definition revisions but
does not deploy them: both `aws_ecs_service` resources have
`lifecycle { ignore_changes = [task_definition] }`. `run-migrator` runs
next. Then `deploy-services` rolls each service onto the exact
`family:revision` that `terraform-prod` registered, and fails unless the
service and every RUNNING task end up on it. Before this, the apply itself
started the rollout. On #152's deploy (run 49880293074) the new API task
took traffic at 20:15:55Z, and the migration finished by 20:16:26Z.

Two consequences:

- A run cancelled between `terraform-prod` and `deploy-services` leaves
  the new revision registered and the old one running. Nothing ships until
  the next deploying run. `deploy-freshness.yml` reads the running revision,
  so it reports prod as overdue.
- Every way of moving a service must pass `--task-definition`.
  `update-service --force-new-deployment` on its own restarts the revision
  the service already runs. `tools/ecs-rollout-order-check.py` (CI `lint`)
  fails on a workflow or `bin/` script that omits it, and on a service
  without the `ignore_changes`.

### Manual deploy (emergency / ASAP)

When you can't wait for CI or need to bypass the pipeline:

```bash
bin/prod-deploy
```

Builds the three Docker images, pushes to ECR with commit-SHA tags,
runs `terraform apply`, executes Alembic migrations, rolls the ECS
services, and blocks until the health check passes. Takes ~5 minutes.

Skip the image build when redeploying unchanged code (e.g. to pick up
a terraform-only change):

```bash
bin/prod-deploy --skip-build
```

### Troubleshooting

- **ECS circuit breaker trips** if tasks churn before passing health
  checks. Clear it with:
  ```bash
  aws ecs update-service --force-new-deployment --cluster <cluster> --service <service>
  ```
  That restarts the revision the service runs now, which after a rollback is
  the old one. It does not deploy a revision Terraform registered. To roll
  onto one, name it: `--task-definition palateful-api-prod:<n>`.
- **Tail logs during rollout**: `bin/prod-logs`
- **Exec into a running container**: `bin/prod-console`
- **Check service status**: `bin/prod-status`

## Web (Flutter → Cloudflare Pages)

`ci.yml`'s `deploy-web` job deploys on every push to `main`, after the
quality jobs pass and with no approval (see above). The manual path:

```bash
bin/prod-web-deploy
```

Builds the Flutter web bundle in release mode and pushes it to
Cloudflare Pages. Live at <https://palateful.app> within a minute or
two of the script finishing.

## iOS (Flutter → TestFlight → App Store)

> **State on 2026-12-11: no iOS build path is proven to work.** Xcode
> Cloud posted `palateful | Prod Deploy` on every `app/pubspec.yaml`
> commit through `c1d17843` (2026-09-25). It has posted nothing on the two
> since: `bff0ea2b` (2026-11-25) and `e31f386c` (2026-12-11). Both were
> read with the `status` command under "How to tell whether it actually
> ran". The cause is open (`MANUAL.md` (c), Q-A3). Until it is known,
> every step below that says "Xcode Cloud" may need `bin/prod-ios-deploy`
> instead, and only Leo can run it.
>
> **Xcode 27 and the UIScene lifecycle (uiscn1).** A Flutter app on the
> legacy app lifecycle built with Xcode 27 **does not launch**, and
> TestFlight does not flag it. Palateful adopted UIScene in `uiscn1`
> (`AppDelegate` as `FlutterImplicitEngineDelegate`, `SceneDelegate`,
> `UIApplicationSceneManifest`), so from that commit on the app builds and
> launches on the latest Xcode; Leo chose (2026-12-16) **not** to pin Xcode
> Cloud to 26.x, and v1 builds with Xcode 27. `tools/ios-uiscene-check.py`
> (CI `lint`) fails any PR that undoes the migration. The thing to check
> before a release is not the Xcode version but the device checklist:
> `docs/UISCENE_DEVICE_CHECKLIST.md` (a)–(g) on the TestFlight build, the
> first time, and (a), (b), (f) on every release after.

```bash
# Manual path (Leo). 1. Bump app/pubspec.yaml: after the first App Store
#    release, the version NAME as well as the build number (see "The
#    version-train rule" below). Check it first:
python3 tools/ios-version-train-check.py --assume-changed
# 2. Build, archive, upload — fully CLI-driven, no Xcode UI needed:
bin/prod-ios-deploy
# 3. Commit the version bump
```

What `bin/prod-ios-deploy` does:

1. Reads the version from `app/pubspec.yaml` and prints it. **It does
   not bump it** — the script's last line is a reminder to commit the
   bump by hand, and that is how App Store Connect ended up eleven
   builds ahead of the repo. Check App Store Connect's latest build
   number and bump past it *before* running this.
   (Prod config needs no staging: `API_BASE_URL` / `AUTH0_*` are
   compile-time constants in `app/lib/core/config/environment.dart`
   whose defaults are the prod values. The `.env.prod` staging step
   described here previously was removed in `5f13ad7f`, 2026-04-23,
   when `flutter_dotenv` was dropped.)
2. `flutter build ios --release`
3. `xcodebuild ... archive` — produces `build/ios/Runner.xcarchive`
4. Writes an `ExportOptions.plist` pinned to
   `method=app-store-connect` and `destination=upload`
5. `xcodebuild -exportArchive -allowProvisioningUpdates` — uploads
   the archive to TestFlight

TestFlight processing takes ~5–15 minutes after upload before the
build becomes available to testers.

### Xcode Cloud — the CI path

**One rule governs everything here:**

> Branch: `main` · Files and Folders:
> **"Start if 'pubspec.yaml' file from the 'app' folder changes"**

That is the start condition, verbatim, read from App Store Connect on
2026-09-20. **It exists nowhere in this repository** — no workflow file,
no config, no trace beyond `app/ios/ci_scripts/`. Nothing you can grep
will tell you it is there, which is why it is written down here.

#### What it means in practice

**A TestFlight build ships when — and only when — a commit landing on
`main` changes `app/pubspec.yaml`.** Not when `app/lib` changes. Not
when the Xcode project changes. Only that one file.

This is deliberate and it is a good rule: "bump the version, ship a
build." Firing on every Dart merge would burn an App Store Connect
build number and notify every tester each time.

But it has a sharp edge, and it cost a day to find:

> **If you bump the version locally and do not commit it, the build you
> just uploaded is invisible to `main`, and Xcode Cloud never fires.**

`bin/prod-ios-deploy` does not bump or commit anything. It reads the
version, archives, uploads, and prints `Don't forget to commit the
version bump!` — a reminder, not a guard. Run it a few times without
committing and App Store Connect silently drifts ahead of the repo.

**That is exactly what happened.** By 2026-09-20 ASC was at build 88
while `app/pubspec.yaml` said 77 — eleven local uploads whose bumps
never reached git. Then the repo froze on 2026-04-26, `app/pubspec.yaml`
stopped changing entirely, and the trigger had nothing left to fire on.
Three symptoms that looked unrelated — the eleven-build gap, no builds
since 88, and "it was all working at some point" — were one cause. The
pipeline was never broken. It was starved of its input.

So: **committing the bump is not bookkeeping, it is the deploy
trigger.**

#### How to tell whether it actually ran

The part every other artifact left out. Do not reason from
configuration — a screen that looks right is what this document
asserted, wrongly, for seven weeks.

**Xcode Cloud reports through the GitHub commit-statuses API, not
check-runs.** It therefore never appears in the PR checks list, in
`gh pr checks`, or anywhere in the GitHub Actions UI. If you look for
it there you will find nothing, whether or not it ran.

```bash
# Did Xcode Cloud fire for a given commit?
gh api repos/LeoTheMighty/palateful/commits/<sha>/status \
  --jq '.statuses[] | "\(.state)\t\(.context)\t\(.description)"'
# -> pending|success|failure  "palateful | Prod Deploy"  ...
# -> no rows at all = it never fired (check: did the commit touch app/pubspec.yaml?)
```

The `target_url` on that status links straight to the build log in App
Store Connect, which is the only place the log lives.

Cross-check the outcome in **App Store Connect → TestFlight → Builds**:
if the highest build number predates recent pushes to `main`, it is not
running, regardless of what any configuration screen says.

#### Repo-side scaffolding

- `app/ios/ci_scripts/ci_post_clone.sh` — installs the **pinned**
  Flutter (`FLUTTER_VERSION`, kept in step with `ci.yml` and
  `mobile-builds.yml`; this is the third pin site), then `pub get`,
  `pod install`, share-extension lint and unit tests.
- `app/ios/ci_scripts/ci_post_xcodebuild.sh` — asserts
  `PalatefulShare.appex` is embedded (hard failure: a missing extension
  ships a silently broken feature), then uploads dSYMs to Crashlytics
  (soft failure: symbolication is not worth a release).

Apple requires these to sit adjacent to the `.xcworkspace`, which is
why they live under `app/ios/` rather than with the rest of CI.

#### Manual fallback

`bin/prod-ios-deploy` still works and is the documented escape hatch —
it shipped builds 78–88. Use it when CI is unavailable, but **commit
the version bump**, or you reopen the drift described above. A CI path
with no manual fallback would be worse; a manual path that silently
desynchronises the repo is the thing to watch for.

### App Store (public) release

TestFlight is as far as anything in this repo goes. Submitting a build for
review, releasing it and pulling it are all App Store Connect actions. No
tag, workflow or script does any of them, and only Leo has the access.
This section is his checklist. For v1 the build itself is `iship1`.

#### The version-train rule

App Store Connect groups builds by **version name**: the `1.0.64` in
`version: 1.0.64+92` (`CFBundleShortVersionString`). The `+92` is the
build number (`CFBundleVersion`). Once Apple approves a version, its
*train* closes, and App Store Connect refuses any new upload that reuses
that name (ITMS-90186, "the train version … is closed for new build
submissions"). Every later version must also be **higher** than the last
approved one (ITMS-90062).

The repo's habit is to bump only the build number (`1.0.64+89` … `+92`).
That works until the first App Store approval and then stops: **every
App Store version after the first needs a new, higher version name.** The
build number still has to rise as well, above App Store Connect's highest
for that name. Read that number in App Store Connect and never write it
from memory. Q-A4 asks whether Xcode Cloud assigns its own.

It has not been verified whether a train closes at approval or at
release. The record below is written **at approval**, which is safe
either way: recording a name too early costs a version-name bump, and
recording it too late costs a refused upload.

**The record: `app/ios/RELEASED_VERSIONS`.** It holds one version name per
line (`1.0.65`), copied from App Store Connect, and `#` comments are
allowed. Lines are only ever added. It starts empty, because nothing has
been approved yet.

**The guard: `tools/ios-version-train-check.py`.** The `ios-version-train`
job in `ci.yml` runs it on every PR and every push to `main`:

| Situation | Result |
|---|---|
| `app/pubspec.yaml` changed and its version name is in the record. **Any** edit counts, not only the version line, because Xcode Cloud fires on any change (`c1d17843` was a dependency edit) | fails: `REFUSE train-closed` |
| `app/pubspec.yaml` changed and its version name is below the highest in the record | fails: `REFUSE below-released` |
| a name in the base's record is missing | fails: `REFUSE record-shrank` |
| a record line is not `MAJOR.MINOR.PATCH` | fails: `REFUSE record-malformed` |
| `app/pubspec.yaml` unchanged | passes; no build fires, so the name is not judged |
| **record empty** (only comments, as it is today) | **passes every change**, and prints `record: 0 released (empty: nothing approved, every version name is open)` |
| record file missing | exit 2: a missing record is never read as an empty one |
| base sha unknown | judged as if `app/pubspec.yaml` changed |

**An empty record passes everything, so a green guard proves nothing on
its own today.** The job therefore runs two controls first, and both must
see the guard refuse before its own verdict counts:

- `tools/ios-version-train-check-self-test.py` runs known-answer cases in
  both directions, including this repo's real `pubspec.yaml` with its
  own version name recorded.
- The "Negative control" step copies the record, adds the checkout's
  current version name to the copy, and requires `REFUSE train-closed`.

To fix a refusal, bump the version name above the highest recorded one.
If a recorded line is a typo, leave it and bump past it. Do not delete
it: the guard refuses that too.

**What happens if the record is not written.** The guard has nothing to
compare against, so the next merge that touches `app/pubspec.yaml` passes
it. Xcode Cloud fires, builds, and then has the upload refused, so no
TestFlight build appears. That failure is visible only as a failed
`palateful | Prod Deploy` status and in App Store Connect, and today
Xcode Cloud posts no status at all. The cost is a wasted build and a
confusing failure, not a bad release. The guard exists to turn it into a
red PR instead. Ways to cross-check the record (none of them built yet):

- **App Store Connect API:** `GET /v1/apps/{id}/appStoreVersions`
  returns every version with its `appStoreState`. A scheduled workflow
  could compare the approved ones with the record. It would need an App
  Store Connect API key in GitHub secrets, which is Leo's call.
- **A tag per release:** tag the commit whose build was approved
  `ios/<version>` (e.g. `ios/1.0.65`). The guard could then require every
  such tag to appear in the record. **Not `v<version>`:** a `v*.*.*` tag
  starts `mobile-builds.yml`, the Android pipeline to Play internal. That
  pipeline is on hold and has never run.
- **The upload error itself:** the backstop described above, after the
  fact.

#### Steps

1. **Before bumping.** Check the Xcode pin (top of this iOS section) and
   whether Xcode Cloud fires (`MANUAL.md` (c)). In App Store Connect,
   read the highest approved version name and the highest build number.
2. **Bump PR.** Set `app/pubspec.yaml` to a version name above everything
   in the record and a build number above App Store Connect's highest.
   `ios-version-train` checks the name. For v1 this is `iship1`, the only
   story that bumps.
3. **Merge → TestFlight.** The merge fires Xcode Cloud, if it is working.
   Confirm with the `status` command above and in App Store Connect →
   TestFlight. If no build fires, Leo runs `bin/prod-ios-deploy` from the
   merged commit.
4. **Smoke on a real iPhone** through TestFlight (`iship1` lists what to
   cover). None of this can be exercised on web.
5. **Submit (Leo).** In App Store Connect:
   - Create the App Store version with **the same version name as
     `pubspec.yaml`**, and attach the TestFlight build.
   - Fill the listing from `docs/APP_STORE_LISTING.md` (`aslist`), and the
     App Review details (the demo account in `MANUAL.md`).
   - Under *Version Release*, choose to release manually, then submit for
     review.

   Apple renames these screens from time to time, so treat the labels as
   approximate.
6. **Approved.** Because release is manual, the version waits in *Pending
   Developer Release* ("accepted, but you still need to release it").
   **Record it now:** open a PR that adds the version name to
   `app/ios/RELEASED_VERSIONS`. It does not touch `pubspec.yaml`, so the
   guard passes it.
7. **Release (Leo), at a time he can watch.** Click *Release This
   Version*, then watch the backend: `bin/prod-logs`, `bin/prod-status`,
   Crashlytics, and `audit_errors.py --window 1h` /
   `analyze_latency.py --window 1h` (CLAUDE.md § Ops Scripts).

#### Manual or automatic release

**v1 is released manually.** An approved build then waits for Leo, so the
first strangers arrive when he is free to watch the backend. Approval
does not decide the time. Until release, he can still withdraw the
version: *Pending Developer Release* is one of the states a submission
can be removed from (it becomes *Developer Rejected*; Apple, [Remove a
submission from
review](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/remove-a-submission-from-review)).
Automatic release publishes the moment Apple approves. Keep manual
release for updates too, unless there is a reason not to.

#### Phased release (updates only)

For an update, turn on phased release for automatic updates. It reaches
1%, 2%, 5%, 10%, 20%, 50% and then 100% of users with automatic updates
on, over 7 days. It can be paused for up to 30 days in total, and
*Release to All Users* ends it early. Anyone can download the update
manually at any time ([Apple](https://developer.apple.com/help/app-store-connect/update-your-app/release-a-version-update-in-phases/)).
Because it only throttles automatic updates, it does nothing for v1,
where every install is a new download.

#### If App Review rejects it

The reason arrives in App Store Connect's App Review section, citing a
guideline.

- **Metadata or review-notes issue:** fix the listing or notes in App
  Store Connect, reply, and resubmit. No new build is needed.
- **Binary issue:** fix it, and bump **only the build number**. A
  rejected version was never approved, so its train is still open, and
  the record does not change. Merge, wait for the new TestFlight build,
  attach it to the same version, and resubmit.
- **Disagree:** reply in App Store Connect with the explanation, or
  appeal to the App Review Board.

Never record a rejected version.

#### Pulling a release

There is **no rollback** on the App Store. An earlier binary cannot be
put back, and copies already installed keep running whatever happens to
the listing. In order:

1. **Phased release running:** pause it.
2. **Fix it on the server if you can.** The backend deploys on merge; a
   new app version needs another App Review.
3. **Ship the fix** as a new, higher version name. Ask Apple for an
   expedited review if users are being hurt.
4. **Remove from sale:** in App Store Connect, change the app's
   availability to remove it from every country or region. That stops new
   downloads. **Do not use App Information → *Remove App*.** That deletes
   the app record, and Apple says a removed app gives up its name, its
   SKU and, once a build was uploaded, its bundle ID ([Remove an
   app](https://developer.apple.com/help/app-store-connect/create-an-app-record/remove-an-app)).

## Parser (AWS Batch, GPU)

The parser runs on AWS Batch with a GPU instance, not ECS, so it is
**not** part of `bin/prod-deploy`. Deploying means pushing a new image
to ECR and making sure Batch actually picks it up — the second half is
where things go wrong.

```bash
AWS_REGION=us-east-1 npx nx run parser:push
```

Builds `services/parser/Dockerfile.batch`, tags it `:latest`, and
pushes to the `palateful-parser` ECR repository. Takes ~5–10 min;
the HunyuanOCR weights and CUDA base image make this a fat build.

### The revision trap

Batch job definitions are **versioned revisions**, and every
`register-job-definition` call creates a new one. Submitting a job by
name alone (which is what `libraries/utils/utils/services/aws.py`
does) always runs the **highest-numbered active revision**.

Terraform owns rev N with `image = ":latest"`. If anyone runs
`aws batch register-job-definition` out of band — a debugging session,
a one-off script — that creates rev N+1, which becomes the default,
and terraform has no idea. If that rev pins a digest instead of
`:latest`, every subsequent `parser:push` is silently ignored: the
image lands in ECR but Batch keeps running the old digest.

**Always check after deploying**:

```bash
aws batch describe-job-definitions \
  --job-definition-name palateful-parser-job-prod \
  --status ACTIVE \
  --query 'jobDefinitions[].{rev:revision,image:containerProperties.image}' \
  --output table
```

The highest-numbered row **must** point to `palateful-parser:latest`,
not a digest. If it doesn't:

1. Fetch the terraform-owned revision (the one that still has
   `:latest`) as a JSON template.
2. `aws batch register-job-definition --cli-input-json file://...` to
   create a fresh revision with the same config.
3. `aws batch deregister-job-definition` on the stale digest-pinned
   revision so nothing reuses it.

Never pin a digest in a manually registered revision unless you're
deliberately rolling back and you `deregister` it immediately after.

### Verify the new image actually ran

Pushing to ECR is necessary but not sufficient — EC2 instances in the
Batch compute environment may cache images. Confirm a job has run on
the new code by checking the latest log stream:

```bash
aws logs describe-log-streams \
  --log-group-name /aws/batch/palateful-parser-prod \
  --order-by LastEventTime --descending --max-items 1 \
  --query 'logStreams[0].logStreamName' --output text
```

Then `aws logs get-log-events` on that stream and look for whatever
distinguishing output your change added. If the old behavior persists
byte-for-byte (same allocation sizes, same warnings), you're still on
the old image.

### Rollback

Find the previous working image digest in ECR, then register a new
revision pinning that digest and deregister the broken one. This is
the only legitimate reason to pin a digest in a Batch job definition
— and clean it up afterward.

### Known gotchas

- **Batch job role needs `s3:GetObject` on both the inputs and
  outputs buckets.** The outputs bucket holds the manifest the
  container reads at startup. Terraform: `terraform/modules/iam/main.tf`
  under `aws_iam_role_policy.batch_job_s3`. AccessDenied on the
  manifest surfaces to users as the opaque "Photo OCR failed,
  essential container in a task exited".
- **CUDA OOM on large images.** The 16 GB GPU has room for the
  ~7 GB bf16 model plus roughly 6 GB of activations/KV cache.
  Images much above ~1 M pixels can blow that budget on the second
  item in a multi-image manifest because residual allocations from
  the first item aren't released. The parser code now calls
  `torch.cuda.empty_cache()` between items; if OOM returns, the next
  lever is capping image resolution in `process_single`.
- **`max_pixels` / `min_pixels` kwargs on `AutoProcessor`** are a
  Qwen2-VL convention. HunyuanOCR inherits the architecture via
  `trust_remote_code` but the custom processor **may silently ignore
  them** — verify with a log-visible image resize, not by trusting
  the kwargs to take effect.
- **`:latest` caching.** Batch's ECS agent pulls `:latest` fresh when
  an instance has no cached copy, which is most of the time since
  the compute environment scales to zero between jobs. But if you
  see stale behavior right after a push, a stuck EC2 instance is one
  possible culprit — force a new instance by scaling the compute
  environment.

## Terraform (infra-only changes)

For changes that don't need a new container image:

```bash
bin/tf_plan_prod    # preview
bin/tf_update_prod  # apply
```

`bin/prod-deploy` calls these internally as part of the backend flow,
so only run them directly for terraform-only work.

## Pre-deploy checklist

Before any production deploy:

1. `git status` is clean and local `main` matches `origin/main` (push
   first — this session may not have SSH auth).
2. Release notes / version bump committed (iOS specifically — see
   `app/pubspec.yaml`).
3. You know how to roll back: backend redeploys the previous commit
   SHA, web re-runs `bin/prod-web-deploy` from an older commit. iOS has
   no rollback once a version is on the App Store (§ "Pulling a
   release"). TestFlight testers can install an earlier build from the
   TestFlight app until it expires.

## Observability post-deploy

- **Backend logs**: `bin/prod-logs`
- **ECS status**: `bin/prod-status`
- **iOS/web crashes**: Firebase Crashlytics console (see
  `app/lib/core/services/error_reporter.dart` for what's captured —
  all uncaught errors plus 5xx API responses tagged with route,
  user id, and HTTP metadata)
