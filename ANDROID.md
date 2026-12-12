# Android — Launch Runbook

> **Status (2026-04-18):** Stub. Paste-ready values live below;
> the full keystore/signing/Data Safety/tester-recruitment runbook
> lands under **epic-android-play-console-launch** stories
> `apl-1`–`apl-4`.
>
> This file exists today so the Palateful privacy policy epic
> (`epic-android-privacy-policy-page`) has a concrete cross-reference
> target and the two critical URL/email values have a single source of
> truth. Do **not** delete this file without updating
> `app/web/privacy.html` and the live Play Console fields listed below.

## Play Console Store Listing — paste-ready values

When filling the Play Console **Store Listing** and **Data Safety**
forms, use these exact values. They must match the content of
`app/web/privacy.html` — update both together or fail Play review.

| Play Console field          | Value                                       |
| --------------------------- | ------------------------------------------- |
| **Privacy Policy URL**      | `https://palateful.app/privacy`             |
| **Developer contact email** | `support@palateful.app`                     |
| **Delete account URL**      | `https://palateful.app/delete-account`      |

### Where these values must also be consistent

- `app/web/privacy.html`, `support.html`, `terms.html`,
  `delete-account.html` — the pages at `/privacy`, `/support`, `/terms`,
  `/delete-account`. Every address on them must be this contact email,
  inside `<!--email_off-->…<!--/email_off-->` so Cloudflare does not
  replace it with JavaScript. `python3 tools/web-pages-check.py static`
  enforces both against the row above; CI runs it on every PR, and
  `deploy-web` checks the live pages after each deploy.
- The Data safety blocks in Section 15 below say what `privacy.html`
  says, sentence for sentence where they overlap. Each policy sentence
  and its code path are listed in `docs/PRIVACY_POLICY_CLAIMS.md`; when
  a claim there changes, re-read the block that repeats it.
- Play Console **Data Safety** form → "Delete account URL" field (the
  row above). The app does not link to this page: #152 cut its
  deletion-unavailable link (8e45e027), because the email route runs
  `delete_user.py`, which does not do what the in-app screen describes
  until `debug-dlshared1` is fixed.
- Play Console **Store Listing** → Privacy Policy URL field (pasted
  manually during apl-1 / apl-3).
- Play Console **Data Safety** form → the "Privacy policy" link field
  at the top of the form (same URL, same email in the developer
  contact block).
- iOS App Store Connect → App Privacy section (parallel field; same
  URL).

Changing the URL or email in any one of these places requires
simultaneous updates to all the others. Run
`python3 tools/web-pages-check.py static` before shipping a change.

The public contact became `support@palateful.app` on 2026-12-11 (Leo,
`epic-app-store-ios-release`; it was `leonid@ac93.org`). It forwards via
Cloudflare Email Routing (`MANUAL.md`). Leo's personal address remains
only where it is a private account detail or his own signature (the IARC
questionnaire email, the tester email's sign-off).

## Ownership

| Story                 | Owns                                                |
| --------------------- | --------------------------------------------------- |
| `app-1`               | `app/web/privacy.html` content + `_redirects`       |
| `app-2` (this file)   | The two paste-ready values above                    |
| `apl-1`               | Keystore generation + GitHub Secrets runbook        |
| `apl-2`               | Play Console store-listing graphics (icon / screens)|
| `apl-3`               | Data Safety paste blocks + permission justifications|
| `apl-4`               | Internal / closed-testing recruitment checklist     |

The `apl-*` stories will expand this file in place — keep the top
preamble and the paste-ready table; append everything else below.

---

## YOLO acceptance

> **Tag → internal-track AAB is reliable; production promotion is
> manual via Play Console after the 14-day × 12-tester closed-test
> gate clears.** This runbook is considered "shipped" once the first
> `v*.*.*` tag push lands an AAB on the internal track and at least
> one opted-in tester has the app installed on their Android phone.
>
> The first production release will be at minimum ~14 days after the
> first internal-track release, and requires ≥12 testers to have
> installed + used the closed-test build for at least 14 days. This
> is a Google requirement for new developer accounts. Plan
> accordingly.

---

# Day 1 — Signup (20 minutes active + 2–3 day verification wait)

## Section 1 — Goal and scope

This runbook covers the Palateful Play Store publishing flow end to
end: keystore generation → GitHub Secrets → Google Cloud service
account → Google Play Developer account → Play Console app creation
→ Play App Signing → first manual AAB upload → App Links SHA-256
handoff → Store Listing → Content Rating → Target Audience → Data
Safety → Sensitive Permissions → Internal tester recruitment →
first CI-driven tag. What it does **not** cover:

- In-app features or bug triage (see `BUGS.md` / individual epics).
- iOS release (separate flow; App Store Connect + Xcode Cloud).
- Day-to-day Play Console operations post-launch (staged rollouts,
  review response) — covered briefly in Section 20 only.

**Read this top-to-bottom once before starting.** The 2–3 day
identity-verification wait in Section 3 is out of your hands — if
you do Day 1 on a Thursday evening, Day 2 realistically starts
Monday morning at the earliest.

## Section 2 — Prerequisites

Before opening [https://play.google.com/console/signup](https://play.google.com/console/signup):

1. Repo checked out at `~/personal/palateful` (or equivalent). All
   shell commands below assume this working directory unless
   otherwise noted.
2. 1Password (or your vault of choice) access, with the ability to
   create new entries in a shared vault.
3. Government photo ID — passport or driver's license. Google Play
   requires gov-issued to verify developer identity.
4. Payment method with $25 available. One-time fee, non-refundable.
5. A Google account that will own the Play Console. A dedicated
   account is recommended — account recovery via this email matters
   long-term. Do not use the Google account of a shared company
   login that might be rotated.
6. Private repo (or access to one) you can paste GitHub Secrets into
   via GitHub → Settings → Secrets and variables → Actions.

## Section 3 — Google Play Developer account signup

1. Visit [https://play.google.com/console/signup](https://play.google.com/console/signup).
2. Choose **Personal** (not Organization — simpler; switchable later
   for a nominal fee if the app takes off).
3. Display name: `Palateful` (literal — matches package name
   convention + what stores show to end users).
4. Contact email: `support@palateful.app`. Must match the email in
   `app/web/privacy.html` + the Store Listing field (Section 13).
   See the consistency table at the top of this file.
5. Pay $25. Upload gov-ID photo. Submit.
6. **Wait 2–3 business days** for Google to verify. You receive an
   email when the account is active.
7. Do not proceed to Day 2 until the verification email arrives.

---

# Day 2 — Credentials + first AAB (75 minutes)

## Section 4 — Upload keystore generation

Run from `app/android/` so the keystore lands where the existing
Flutter `.gitignore` already covers `*.jks` + `key.properties`:

```bash
cd ~/personal/palateful/app/android
keytool -genkeypair -v \
  -keystore palateful-upload.jks \
  -alias upload \
  -keyalg RSA -keysize 2048 \
  -validity 9125 \
  -storepass '<STRONG_STORE_PASSWORD>' \
  -keypass  '<STRONG_KEY_PASSWORD>' \
  -dname 'CN=Palateful, O=Palateful, L=<CITY>, C=US'
```

Notes:

- `9125` validity = 25 years. Must exceed Play App Signing expiry.
- Store both passwords + alias in 1Password under
  `Palateful / Android Upload Keystore`.
- `palateful-upload.jks` must **never** be committed. `app/android/.gitignore`
  has `**/*.jks`, `**/*.keystore`, and `key.properties` — sanity-check
  with:

  ```bash
  git check-ignore -v app/android/palateful-upload.jks
  ```

  Expect output pointing at the `app/android/.gitignore` rule. If you
  generate the keystore anywhere else in the repo, confirm the same
  check returns "yes" before running any `git add`.

- Immediately after generation, base64-encode a disaster-recovery
  copy into 1Password:

  ```bash
  base64 -i app/android/palateful-upload.jks | tr -d '\n' | pbcopy
  ```

  Paste into 1Password as a secure note
  `palateful-upload.jks (base64)`. **This copy is not optional** —
  even though Play App Signing makes upload-key loss recoverable
  (Section 21), the 2–3 day Google reset path is worth avoiding.

## Section 5 — GitHub Secrets population

GitHub → repo → Settings → Secrets and variables → Actions →
New repository secret. Paste the raw value (no quotes, no trailing
newline).

| Secret                          | Value source                                                                                     |
| ------------------------------- | ------------------------------------------------------------------------------------------------ |
| `ANDROID_KEYSTORE_BASE64`       | Output of `base64 -i palateful-upload.jks \| tr -d '\n'` from Section 4                          |
| `ANDROID_STORE_PASSWORD`        | The `-storepass` used in Section 4                                                               |
| `ANDROID_KEY_ALIAS`             | Literal `upload` (matches Section 4 `-alias`)                                                    |
| `ANDROID_KEY_PASSWORD`          | The `-keypass` used in Section 4                                                                 |
| `PLAY_STORE_JSON_KEY`           | Service-account JSON from Section 6                                                              |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | Same JSON as `PLAY_STORE_JSON_KEY` (one GCP SA, three roles — locked decision)                   |

Cross-reference: `.github/workflows/mobile-builds.yml` consumes
`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`,
`ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, and
`PLAY_STORE_JSON_KEY` today. `FIREBASE_SERVICE_ACCOUNT_JSON` is
consumed by the Crashlytics native-symbol upload step wired under
`ach-3` (epic-android-ci-hardening).

## Section 6 — Single GCP service account for CI

One service account holds three roles: Play Store release-manager,
Firebase Crashlytics upload, Firebase Test Lab access. This is the
**locked cross-epic decision** — one JSON, one rotation surface.

1. Open [https://console.cloud.google.com](https://console.cloud.google.com).
2. Create project `palateful-prod` (or select it if it already
   exists from Cloudflare/Terraform setup).
3. IAM & Admin → Service Accounts → Create service account.
   - Name: `palateful-ci`
   - ID: `palateful-ci` (auto-generated from name)
   - Description: `CI: Play Store upload + Firebase Crashlytics + Test Lab`
4. Grant the four roles below. Run each `gcloud` command with the
   project set to `palateful-prod`:

   ```bash
   PROJECT=palateful-prod
   SA=palateful-ci@${PROJECT}.iam.gserviceaccount.com

   # Android Publisher (Play Store upload)
   gcloud projects add-iam-policy-binding "$PROJECT" \
     --member="serviceAccount:$SA" \
     --role="roles/androidpublisher.user"

   # Firebase Crashlytics (mapping + native symbol upload via Gradle plugin)
   gcloud projects add-iam-policy-binding "$PROJECT" \
     --member="serviceAccount:$SA" \
     --role="roles/firebase.crashlytics.access"

   # Firebase Test Lab (Robo crawl in CI)
   gcloud projects add-iam-policy-binding "$PROJECT" \
     --member="serviceAccount:$SA" \
     --role="roles/firebase.testlab.access"

   # Cloud Trace agent — optional, for debugging CI-side API calls
   gcloud projects add-iam-policy-binding "$PROJECT" \
     --member="serviceAccount:$SA" \
     --role="roles/cloudtrace.agent"
   ```

5. Keys tab → Add Key → JSON → download. File lands in
   `~/Downloads/palateful-ci-<timestamp>.json`.
6. **Immediately**:
   - Base64-encode + paste into 1Password as secure note
     `palateful-ci service-account JSON`.
   - Paste the raw JSON content into both GitHub Secrets
     (`PLAY_STORE_JSON_KEY` + `FIREBASE_SERVICE_ACCOUNT_JSON`).
   - Delete the local `~/Downloads/…` file. Do not leave the JSON
     on disk.

## Section 7 — Link service account to Play Console

Prerequisite: Developer account is verified (Section 3) + the
service account exists (Section 6). Then:

1. Play Console → Setup → API access.
2. Accept the Google Cloud project link prompt (one-time pairing).
3. Find `palateful-ci@palateful-prod.iam.gserviceaccount.com` in the
   service-accounts list.
4. Grant access. Role: **Release manager**.
5. App permissions: check "All apps in your account" (simpler for a
   single-app Play Console account).
6. Invite → Accept.

## Section 8 — Create Play Console app

1. Play Console home → **Create app**.
2. Fill the creation form with these literals:
   - **App name:** `Palateful`
   - **Default language:** `English (United States)`
   - **App or game:** `App`
   - **Free or paid:** `Free`
3. Declarations: agree to developer program policy + US export laws.
4. Click **Create app**.

Once the app exists, fill the top-bar fields (they become locked
after first upload but can be edited until then):

- **App category:** `Food & Drink`
- **Tags** (up to 5): `recipes`, `meal planning`, `kitchen`,
  `cooking`, `grocery list`
- **Contact details:** email `support@palateful.app`. Phone optional —
  leave blank for v1.
- **Privacy Policy URL:** `https://palateful.app/privacy`

## Section 9 — Play App Signing enrollment

Automatic on first upload. No manual step required — just confirm
during Section 10 that the Play Console upload UI shows "Play App
Signing" as the signing method. If asked whether to use the legacy
unrestricted signing flow, choose **Play App Signing** (the default
for new apps since 2021).

## Section 10 — First manual AAB upload

Fastlane cannot create a new Play Console app — the first upload
must go through the Play Console web UI. After Sections 4–9 are
complete:

```bash
cd ~/personal/palateful/app

# Write keystore paths for Gradle's signingConfigs.release block.
# Values come from 1Password — do NOT paste them into shell history.
# (app/android/.gitignore covers key.properties — safe to keep
# locally during the build, but delete after.)
cat > android/key.properties <<'EOF'
storePassword=<ANDROID_STORE_PASSWORD from 1Password>
keyPassword=<ANDROID_KEY_PASSWORD from 1Password>
keyAlias=upload
storeFile=/Users/<you>/personal/palateful/app/android/palateful-upload.jks
EOF

flutter build appbundle --release
```

Output: `app/build/app/outputs/bundle/release/app-release.aab`.

> **Three traps in this step.** All three were measured on 2026-12-11
> (andbld1, PR #141).
>
> 1. **A missing `key.properties` does not fail the build. It signs the
>    bundle with the DEBUG key.** `app/android/app/build.gradle.kts` falls
>    back to `signingConfigs.debug` when the file is absent, misnamed or in
>    the wrong directory. The build exits 0 and writes the artifact with
>    nothing red. You would only find out when Play rejects the upload, or,
>    for a sideloaded APK, not at all. Check the signer **before uploading**:
>
>    ```bash
>    jarsigner -verify -verbose -certs \
>      build/app/outputs/bundle/release/app-release.aab | grep -m1 'CN='
>    # an APK: ~/Library/Android/sdk/build-tools/<ver>/apksigner verify --print-certs <apk>
>    ```
>
>    If that prints `CN=Android Debug`, stop. Fix `key.properties` and
>    rebuild.
> 2. **Every release build uploads a Crashlytics mapping file to the
>    production Firebase project.** `mappingFileUploadEnabled = true` (arh-5)
>    makes R8's mapping go to Firebase as part of the build. Here that is
>    intended. A local `--release` build run just "to see if it compiles"
>    does the same, so for a test build turn `mappingFileUploadEnabled` and
>    `nativeSymbolUploadEnabled` off in an uncommitted edit and revert it
>    afterwards.
> 3. **Without the Android SDK Command-line Tools, `flutter build appbundle
>    --release` exits 1 even though the bundle is fine.** Flutter checks that
>    native debug symbols were stripped by running `apkanalyzer`. If it cannot
>    find `cmdline-tools`, it fails closed with "Release app bundle failed to
>    strip debug symbols" after Gradle has already written the `.aab`. Install
>    them (Android Studio → SDK Manager → SDK Tools → Android SDK Command-line
>    Tools) and rebuild. To check a bundle that is already built:
>    `unzip -l build/app/outputs/bundle/release/app-release.aab | grep libflutter.so.sym`
>    must list one entry per ABI.

Upload via Play Console:

1. Play Console → Testing → Internal testing → **Create new release**.
2. App bundles → Upload → pick `app-release.aab`.
3. Release name: auto-generated from version code (e.g., `1.0.17 (30)`).
4. Release notes (English US):

   ```
   Initial internal-track release. Tester-only preview — please
   report anything broken to support@palateful.app or file a GitHub issue
   at https://github.com/<your-user>/palateful/issues.
   ```

5. Save. **Do not click "Review release" yet** — the Data Safety
   form (Section 15) has to be filled first, or Play review will
   block the rollout.

Immediately after save — delete the keystore passwords file. They
live in 1Password + GitHub Secrets; no need on disk:

```bash
rm app/android/key.properties
```

## Section 11 — Retrieve SHA-256 fingerprint

Play Console → Setup → App integrity → **App signing key certificate**
→ copy the `SHA-256 certificate fingerprint`.

Format: `AA:BB:CC:DD:…:11:22` (95 characters including 31 colons).
This is **not** the same as the upload certificate fingerprint — use
the **App signing** one, not the upload one.

## Section 12 — Commit real SHA-256 into `assetlinks.json`

The placeholder fingerprint committed by `arh-4`
(`epic-android-release-hardening`) lives in
`app/web/.well-known/assetlinks.json`. Replace it with the real
value from Section 11:

```bash
cd ~/personal/palateful
$EDITOR app/web/.well-known/assetlinks.json
# Replace the sha256_cert_fingerprints array entry with the literal
# fingerprint copied from Play Console (keep the colons; upper case is fine).

git add app/web/.well-known/assetlinks.json
git commit -m "chore(app): apl-1 — commit real Play App Signing SHA-256"
git push origin main
```

The `deploy-web` job in `.github/workflows/ci.yml` rebuilds + ships
everything under `app/web/` (including `.well-known/`) on the next
main-branch push. Its built-in smoke step verifies `/privacy`,
`/support` and `/terms` are the real pages, not the SPA shell
(`tools/web-pages-check.py`, stweb1), but does **not** check
`/.well-known/assetlinks.json` — do the check yourself once CI is green.
Note that a bare 200 proves nothing on this site: Pages answers every
unknown path with the SPA shell and 200, so check the body too:

```bash
curl -sI https://palateful.app/.well-known/assetlinks.json | head -1
curl -s  https://palateful.app/.well-known/assetlinks.json | jq .
```

Expect `HTTP/2 200` and a JSON array containing `com.palateful.palateful`
+ the just-committed SHA-256.

Until this commit ships, Android App Links **do not auto-verify** and
`https://palateful.app/recipes/...` links fall back to the browser
chooser. Acceptable for internal-track v1; must be fixed before
public launch.

---

# Day 3 — Forms + testers + first tag (90 minutes)

## Section 13 — Store listing

Play Console → Store presence → Main store listing. Paste-ready
values:

- **App name:** `Palateful`
- **Short description** (≤ 80 chars):

  ```
  Your kitchen's recipe memory — save, plan, cook, and share.
  ```

- **Full description** (≤ 4000 chars):

  ```
  Palateful is a kitchen app that remembers your recipes, plans
  your meals, and shops for your ingredients — so you can focus on
  the cooking.

  • Save recipes from the web, your camera roll, or paste them
    in. Palateful extracts ingredients and steps automatically.
  • Organize into personal and shared recipe books. Household
    members stay in sync in real time.
  • Plan meals on a calendar. Aggregate a shopping list from a
    week of meals in one tap.
  • Cooking mode: large-text steps, concurrent timers, voice
    input when your hands are busy.
  • AI assistant that searches your library by vibe ("something
    warm for a rainy night") and adds notes to recipes hands-free.

  Palateful is designed for the household, not just the
  individual. Forked recipes keep lineage. Shared shopping lists
  update live. Meal plans sync across devices.

  Contact: support@palateful.app
  Privacy: https://palateful.app/privacy
  ```

Asset uploads (paths relative to repo root — produced by `apl-2`):

- **App icon (512×512):** `app/android/play-store-assets/icon-512.png`
- **Feature graphic (1024×500):** `app/android/play-store-assets/feature-graphic-1024x500.png`
- **Phone screenshots** (portrait, ≥ 1080×1920, 2–8 required):
  - `app/android/play-store-assets/screenshots/phone-1.png` — home + recipes
  - `app/android/play-store-assets/screenshots/phone-2.png` — recipe detail
  - `app/android/play-store-assets/screenshots/phone-3.png` — meal calendar
  - `app/android/play-store-assets/screenshots/phone-4.png` — cooking mode + timer

Assets are version-controlled so re-upload from a clean checkout is
idempotent — no "where did I put that PNG" hunt.

## Section 14 — Content Rating (IARC)

Play Console → Store presence → Content rating → **Start
questionnaire**.

- **Category:** `Reference, News, or Educational` (Food & Drink
  falls under this IARC top-level — not "Game").
- **Email:** `leonid@ac93.org`.
- **Answer key** (reviewed against the shipped feature set
  2026-04-18):

| Question                                                      | Answer                                                                                                  |
| ------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| Violence — cartoon / fantasy / realistic                      | **No**                                                                                                  |
| Sexual content                                                | **No**                                                                                                  |
| Crude humor                                                   | **No**                                                                                                  |
| Drug, alcohol, or tobacco reference                           | **Yes** — recipes may include alcoholic ingredients (wine, beer, spirits used in cooking)               |
| Simulated gambling                                            | **No**                                                                                                  |
| User-generated content shared between users                   | **Yes** — household members share recipes and notes                                                     |
| Unrestricted internet access (i.e. web browser)               | **No** — app communicates with a fixed Palateful backend + sign-in providers + subprocessors (Auth0, S3, Firebase, OpenAI, Anthropic) |
| Location sharing                                              | **No**                                                                                                  |
| Digital purchases                                             | **No** — Palateful is free, no in-app purchases, and committed to staying that way                      |

**Expected rating:** Teen (13+) in ESRB / IARC 12+ in most regions,
due to the alcohol ingredient reference.

## Section 15 — Data Safety form

Path: **Play Console → App content → Data safety**. Each block below
maps 1:1 to a "Data type" row in the form. Every subprocessor listed
in `app/web/privacy.html` has a corresponding block — consistency
between this form and the privacy policy is what Play reviewers
check first. You can skip Block 8 (Play Billing — Palateful is free,
no in-app purchases, and committed to staying that way); the form
accepts "not currently collected" for that data type.

**Re-read against the policy before pasting.** Blocks 1–7 were rewritten
by `pvpol1` (2026-12-11) to match privacy policy v1.1, whose sentences
are each tied to a code path in `docs/PRIVACY_POLICY_CLAIMS.md`. The
earlier blocks said diagnostics were anonymous, that no PII reached
Crashlytics, that deletion was by email only, and that AI meant only the
chat assistant; none of that was true of the code. A block here may only
say what a claim in that file says.

Account deletion (all blocks): in the app, **Profile → Delete account**
(`DELETE /v1/users/me`, feat/account-deletion), or by email via the
**Delete account URL** `https://palateful.app/delete-account`. What it
deletes, hands over and keeps is privacy policy section 7.

### Block 1 — Firebase Crashlytics (crash diagnostics)

```
Data type:            Crash logs + User IDs (Palateful account ID) + Device or other IDs
Collected:            Yes
Shared:               No
Optional / Required:  Required (app functionality — crash reporting)
Purpose(s):           Analytics
Encrypted in transit: Yes
Deletion request:     Not deleted by account deletion. Firebase keeps
                      crash reports for 90 days and then starts deleting
                      them; the policy says so (section 7) rather than
                      promising deletion.
Notes:                Firebase Crashlytics SDK (Google LLC) captures
                      uncaught exceptions, native crashes and
                      breadcrumb logs. Each report carries the user's
                      Palateful account ID (setUserIdentifier,
                      app/lib/main.dart), device model, OS and app
                      version, the error and stack trace, the current
                      screen, recent navigation and app-event
                      breadcrumbs, and the failing request's method,
                      path and status (custom keys,
                      app/lib/core/services/error_reporter.dart).
```

### Block 2 — Firebase Messaging (push notification delivery)

```
Data type:            Device or other IDs (FCM registration token)
Collected:            Yes
Shared:               No
Optional / Required:  Optional (user must grant POST_NOTIFICATIONS)
Purpose(s):           App functionality
Encrypted in transit: Yes
Deletion request:     Account deletion deletes the stored push tokens
                      (users.push_tokens). Logging out unregisters the
                      device's token.
Notes:                Tokens are used only to deliver push
                      notifications (shared list/book activity,
                      invitations, friend requests, meal events,
                      import results). The notification text — names of
                      people, lists, items and recipe books — passes
                      through Firebase Cloud Messaging (and APNs for
                      iPhones). No ad targeting.
```

### Block 3 — Auth0 (authentication + account management)

```
Data type:            Personal info — Email address, Name, User IDs
Collected:            Yes
Shared:               Yes — with Auth0, Inc. / Okta, Inc. (identity provider)
Optional / Required:  Required (account creation)
Purpose(s):           Account management
Encrypted in transit: Yes
Deletion request:     Yes — in the app (Profile → Delete account): the
                      Auth0 identity and the Palateful account are
                      deleted immediately. Or by email, per
                      https://palateful.app/delete-account.
Notes:                Auth0 is our OIDC identity provider. Its token's
                      sub, email, name, picture URL and email_verified
                      are mirrored into Palateful's users table, plus a
                      snapshot of the token's other profile claims
                      (users.auth0_profile). Palateful never receives a
                      password. A SHA-256 of the deleted identity's sub
                      is kept (deleted_identities) so a pre-deletion
                      token cannot re-create the account.
```

### Block 4 — S3 user-uploaded media (photos, audio, video)

```
Data type:            Photos + Videos + Audio files (voice or sound recordings, other audio files)
Collected:            Yes
Shared:               Yes — with Amazon Web Services (storage processor). With
                      OpenAI only when the user has granted AI consent (Block 6).
Optional / Required:  Optional (recipe photos, and files the user imports)
Purpose(s):           App functionality
Encrypted in transit: Yes
Encrypted at rest:    Yes (S3 SSE, AES-256)
Deletion request:     Import uploads expire after 30 days. Recipe photos
                      and OCR files: nothing deletes them in normal use
                      (deleting a photo, recipe or book leaves the file).
                      Account deletion removes the uploads and the photos
                      of recipes deleted with it; with PR #160 applied,
                      storage deletes those copies after 30 days. Photos
                      of recipes in books deleted earlier, and files a
                      failed purge left, stay with no set date
                      (debug-s3orph1). Keep this line and policy
                      section 4 in step.
Notes:                Private buckets: parser inputs (recipe photos,
                      photos uploaded to import), parser outputs (text
                      recognised from those photos, on our own AWS
                      Batch), imports (raw import uploads: photos,
                      PDFs, audio, video). Audio and video are import
                      sources only; recipes do not store them.
```

### Block 5 — Google / Apple Sign-In (federated OAuth)

```
Data type:            Personal info — Email address, Name, User IDs
Collected:            Yes (through Auth0's hosted sign-in, google-oauth2 and apple connections)
Shared:               No (beyond the provider's own use per their policies)
Optional / Required:  Optional — Auth0's own sign-in page is also offered.
Purpose(s):           Account management
Encrypted in transit: Yes
Deletion request:     Yes — same as Block 3. Palateful stores only the
                      resulting Auth0 user.
Notes:                The app opens Auth0's hosted sign-in with the
                      google-oauth2 or apple connection
                      (app/lib/features/auth/login_screen.dart); no
                      Google or Apple sign-in SDK is embedded. Whether
                      deleting the Auth0 user revokes Sign in with Apple
                      tokens is unverified (MANUAL.md, account deletion).
```

### Block 6 — OpenAI / Anthropic — AI features (with consent)

```
Data type:            Messages (other in-app messages) + Photos + Videos +
                      Audio files + App activity (in-app search history,
                      other user-generated content: recipe text)
Collected:            Yes
Shared:               Yes — with OpenAI, L.L.C. (every AI feature today). The
                      assistant and suggestions can be switched to
                      Anthropic, PBC; it is not configured in production.
Optional / Required:  Optional — nothing is sent until the user grants AI
                      consent (one switch, Profile → AI features; aicns1/2).
Purpose(s):           App functionality + Personalization
Encrypted in transit: Yes
Deletion request:     Assistant conversations: deleted with the account.
                      Deleting one in the app only marks it deleted
                      (delete_thread.py sets archived_at; debug-softdel1).
                      Copies the providers kept are not deleted by
                      Palateful.
Notes:                What is sent, per feature, is docs/AI_CONSENT.md's
                      inventory (17 paths): imported photos (as OCR
                      text), shared images, audio/video files, video
                      links, web pages without JSON-LD (32 kB), JSON-LD
                      ingredient lines, PDF text (16 kB); recipe name +
                      description (vibes) and + tags/vibe (embeddings);
                      search queries; assistant messages, history and
                      looked-up recipes; pantry/expiring items/
                      preferences for suggestions. Personalization =
                      suggestions from the user's pantry and
                      preferences. Photo OCR runs on our own AWS Batch.
```

### Block 7 — Diagnostic performance data (cla-epic-perf-client-analytics)

```
Data type:            App info and performance — Diagnostics + Other app
                      performance data; Device or other IDs
Collected:            Yes
Shared:               Yes — with Google Firebase (Performance Monitoring)
Optional / Required:  Required (app functionality — diagnostics)
Purpose(s):           Analytics
Encrypted in transit: Yes
Deletion request:     Linked to the account while it exists; account
                      deletion unlinks it (client_latencies.user_id SET
                      NULL, error_logs.user_id nulled). Rows are purged
                      about 30 days after they are recorded
                      (cleanup_latency_samples, cleanup_error_logs).
                      Firebase Performance data is not deleted by
                      account deletion.
Notes:                Not anonymous. Client samples (cold start, screen
                      paint, request latency, frame jank, MetricKit and
                      JankStats raw payloads, web timings) carry the
                      account's user_id when signed in, plus app
                      version, platform and device class; routes and
                      endpoints are redacted to templates
                      (/recipes/:id). App-side error records
                      (service="client") also carry user_id. Firebase
                      Performance receives the FULL request URL,
                      including query strings such as search text
                      (firebase_http_metric_interceptor.dart) — not
                      the redacted template.
```

### Block 8 — Play Billing (reserved; not currently collected)

```
Data type:            Financial info — purchase history
Collected:            No (Palateful is free, no in-app purchases —
                      and committed to staying that way)
Shared:               N/A
Optional / Required:  N/A
Purpose(s):           N/A
Encrypted in transit: N/A
Deletion request:     N/A
Notes:                Block kept on file because Play's "Financial
                      info" data type is enumerated in the form.
                      Palateful does not collect Play Billing data;
                      the free-forever commitment is enforced by
                      tools/copy-grep-guard.sh in CI (story pos-6a).
                      No flip to "Yes" is anticipated.
```

## Section 16 — Sensitive Permissions Declaration

Path: **Play Console → App content → Sensitive app permissions →
+ Add declaration**. Each block below is one textarea. Paste
verbatim; no edits required (each block is sized under the Play
Console ~600-char soft cap).

### Block 1 — `android.permission.SCHEDULE_EXACT_ALARM`

```
Cooking mode runs concurrent kitchen timers (e.g., pasta + sauce +
roast at the same time). ±1-second firing is a core user-facing
feature — inexact alarms drift under Doze/App-Standby by several
minutes and ruin the dish. Exact alarms are scheduled only in
response to the user tapping "Start timer" and cancelled on timer
completion, cancellation, or app exit. No background work, no
passive or silent use.
```

### Block 2 — `android.permission.POST_NOTIFICATIONS`

```
User-initiated pushes only: recipe-import completion, meal-plan
reminders the user scheduled, and household activity (co-member
shared a recipe). Runtime consent prompt shown during onboarding
on Android 13+. No marketing or re-engagement pushes.
```

### Block 3 — `android.permission.CAMERA`

```
User-initiated only: recipe hero-photo capture and printed-cookbook
OCR scan. Camera opens when the user taps the capture button; no
continuous capture, no background use, no video. Frames are saved
only after the user confirms "Save."
```

### Block 4 — `android.permission.RECORD_AUDIO`

```
User-initiated only: (1) voice memos attached to a recipe during
cooking mode, recorded while the user holds a record button; (2)
voice commands to the AI assistant, captured only while the
speech-to-text modal is open. Never always-listening; never
background.
```

## Section 16 — Sensitive Permissions Declaration

*Content below is owned by `apl-3` — paste-ready justification
blocks for `SCHEDULE_EXACT_ALARM`, `POST_NOTIFICATIONS`, `CAMERA`,
and `RECORD_AUDIO`. Each block is sized for the Play Console
sensitive-permission justification textarea.*

*(apl-3 content appends here — placeholder until that story lands.)*

## Section 17 — Tester recruitment

Goal: populate the Play Console Internal testing track with 12+
active testers so the 14-day gate starts accruing the day the first
AAB lands.

### 17.1 — Create a Google Group for testers

Play Console's Internal testing track accepts up to 100 individual
email addresses — but managing those by hand is fragile. A single
Google Group address is the supported way to scale tester
recruitment without re-typing emails per invite.

1. Visit [https://groups.google.com/](https://groups.google.com/).
2. Click **Create group**.
3. Fill:
   - **Group name:** `Palateful Android Testers`
   - **Group email:** `palateful-android-testers` (domain
     auto-fills to `googlegroups.com`)
   - **Description:** `Internal testers for the Palateful Android app. Members opt in via the Play Console internal-testing URL.`
4. Access settings:
   - **Who can see group:** Public (anyone can find — helps testers
     verify the group is real).
   - **Who can join:** Anyone can ask.
   - **Who can post:** Group members only.
   - **Who can view conversations:** Members only (don't leak
     tester emails to search).
5. → **Create group**.
6. Final group address:
   `palateful-android-testers@googlegroups.com`.

### 17.2 — Wire the Google Group to Play Console Internal testing

1. Play Console → Testing → **Internal testing** → **Testers** tab.
2. Click **Manage testers** → **Create email list** (or use an
   existing list).
3. Add `palateful-android-testers@googlegroups.com` as the sole
   tester. Save.
4. Enable the list for this track. Save again.
5. Under **How testers join your test**, copy the **Opt-in URL**.
   Format (real value assigned by Google — read from Play Console,
   do not guess):

   ```
   https://play.google.com/apps/internaltest/<app-specific-id>
   ```

   The `<app-specific-id>` is a long numeric string Play Console
   generates per-app per-track. It's stable for the life of the
   track; bookmark it in 1Password as
   `Palateful / Android Internal Opt-in URL`.

### 17.3 — Outreach email template

Send to prospective testers individually (so testers can forward to
their own Google account if the address they gave you is a work
one). Paste into Gmail / Mail:

```
Subject: Palateful internal-testing — install on your Android phone

Hi <name>,

I'm publishing Palateful (the kitchen + recipes app I've been
building) to the Google Play Store internal-testing track. Would
love your help breaking it.

To install:

1. Join the tester group by emailing this address and waiting for
   approval: palateful-android-testers@googlegroups.com
   (subject/body can be empty — I just need you on the group).

2. Once approved (I'll approve within a few hours), open this
   opt-in URL on your Android phone, signed into the same Google
   account you used to join the group:

   <PASTE OPT-IN URL FROM SECTION 17.2 STEP 5>

3. Accept the tester opt-in, then install from the Play Store
   listing that opens.

If anything breaks, reply to this email or file a GitHub issue at
https://github.com/<your-user>/palateful/issues — either works.

Thanks!
Leo · leonid@ac93.org
```

Notes for the operator before sending:

- Replace `<your-user>` with your actual GitHub username.
- Paste the real opt-in URL from 17.2 into step 2.
- Use the same Google account between the group join and the
  phone's Play Store — Google matches them by account, not by the
  tester's email address.

### 17.4 — Expectation-setting block for testers

Pasted verbatim into the outreach email above (or sent as a
follow-up once testers confirm they've installed). Google requires
the closed-test gate before a new developer account can publish to
production:

```
Heads-up on Google's rules for new developer accounts: we need at
least 12 people to install the app and keep it installed for 14
days before Google lets us push to the production track. Please
keep Palateful installed even if you only open it once or twice —
every active install counts toward the gate.

Thanks for testing!
```

### 17.5 — Operator-side target (internal note — not for testers)

Budget: aim for **15–20 invitations** to reliably land 12 active
testers on day 14. Empirical rule of thumb: 60–70% install-and-keep
rate among friends/family asked cold. If day-7 headcount is below 8,
send a second wave.

Tracking:

- Play Console → Testing → Internal testing → **Statistics** → shows
  daily active install count per track.
- Firebase Crashlytics → User segments → filters by app version.
- Backend: `push_tokens` row count per user (proxy for "installed
  and signed in").

## Section 18 — First CI-driven release (tag → internal track)

Pre-flight — make sure `main` is green and the pubspec version is
bumped:

1. `git pull origin main` — ensure you're on the latest.
2. Edit `app/pubspec.yaml`: `version: 1.0.<NEW>+<NEW>`. Both numbers
   **must** advance (Play Store requires a strictly increasing
   version code, i.e. the `+<build>` integer).
3. From `app/`: run `flutter test` — green.
4. Commit + push:

   ```bash
   git commit -am "chore(app): bump to 1.0.<NEW> for tag"
   git push origin main
   ```

5. Wait for `.github/workflows/ci.yml` to finish green on main.

Tag:

```bash
git tag v1.0.<NEW>
git push origin v1.0.<NEW>
```

This triggers `.github/workflows/mobile-builds.yml` → `android-build`
job. Within ~10 minutes the signed AAB lands on Play Console
internal track. A `::notice::` annotation on the workflow summary
page links back to the Play Console build listing (wired by
`ach-1`, `epic-android-ci-hardening`).

Watch the workflow for:

- `flutter analyze` or `flutter test` failure → fix on main before
  re-tagging. The tag must point at a green commit.
- Play upload failure due to duplicate version code → the build
  number didn't advance. Bump pubspec, commit, re-tag with a new
  `v*.*.*`.
- Crashlytics symbol upload failure → `FIREBASE_SERVICE_ACCOUNT_JSON`
  secret is missing or scoped without `firebase.crashlytics.access`.

### 18.1 — YOLO acceptance (first tag push as pipeline verification)

There is deliberately no pre-production end-to-end test of the
"tag → Play upload" pipeline. The first real `v*.*.*` tag push **is**
the end-to-end verification. This keeps the CI contract honest — any
regression shows up the first time the pipeline runs for real, and
every subsequent tag validates the same path.

Acceptance for that first run:

1. Watch the Actions tab for the `mobile-builds.yml` run.
2. The workflow summary should show two `::notice::` annotations at
   completion:
   - `Firebase Test Lab: Robo crawl results: <URL>` (soft — may be
     absent if Test Lab glitched; doesn't block).
   - `Play Store Internal Track: Build vX.Y.Z uploaded. Review at
     https://play.google.com/console/…` (hard — if absent, the upload
     didn't happen).
3. If something breaks — fix the root cause on `main` in a follow-up
   commit, bump `app/pubspec.yaml` `version: 1.0.<NEW>+<NEW>`, and
   push a **new** tag (`v1.0.<NEW>`). Do not try to re-push the old
   tag; Play Store rejects duplicate version codes, so rolling a new
   tag is always cheaper than reverting.
4. No rollback is needed for a failed upload: if the AAB never reached
   Play Console, there is nothing to revert. The version code is only
   "burned" once Play Store accepts it.

## Section 19 — Verify Pre-Launch Report

Play Console → Testing → Pre-launch report. The first report lands
~30 min after the AAB is fully processed (not just uploaded).

**Pre-Launch Report success criteria** — so the first few reports
don't trigger unnecessary alarm:

1. **Zero critical crashes** — required. Any crash in this category
   holds the release until the root cause is fixed.
2. **Zero app-signing errors** — required. Any signing error means
   the keystore diverged somewhere; see Section 21 Troubleshooting.
3. **Accessibility warnings** — acceptable for v1. Address in a
   later polish story.
4. **Performance warnings** — acceptable for v1. Track in a
   post-launch polish epic if any recur.

Only (1) and (2) block the release.

---

# Post-launch

## Section 20 — Closed test → production promotion

The 14-day × 12-tester gate is a hard Google requirement for new
developer accounts' first production release. Don't plan an earlier
production launch — the tester metrics have to accrue first.

To promote an existing internal-track AAB to closed or production
(no rebuild):

1. GitHub → Actions → **Promote Android** workflow
   (`.github/workflows/promote-android.yml`, owned by `ach-5`).
2. Run workflow → pick `source_track: internal`,
   `target_track: closed` (or `production` after 14-day gate).
3. If promoting to production, GitHub prompts for `production`
   environment approval (same pattern `ci.yml` uses for prod
   infrastructure).
4. The Fastlane `android promote` lane calls
   `upload_to_play_store(track: "internal", track_promote_to: "...")`
   — moves the existing AAB by version code, does not rebuild.
5. Play Console shows the AAB on the target track within ~5 min.

**Rollout percentage** — set manually in Play Console UI for
production. Staged rollout UI is Play's strength; duplicating it in
CI adds fragility with no upside.

---

# Troubleshooting

## Section 21 — Troubleshooting + disaster recovery

- **"Upload failed: duplicate version code."** Bump the build
  number in `app/pubspec.yaml` (`+30` → `+31`), commit, re-tag.

- **"Certificate fingerprint doesn't match."** The local keystore
  and the one in `ANDROID_KEYSTORE_BASE64` diverged. Re-export:

  ```bash
  base64 -i palateful-upload.jks | tr -d '\n' | pbcopy
  ```

  Re-paste into the GitHub Secret.

- **Play App Signing enrollment stuck at "Pending."** Usually a
  5–15 minute delay after first upload. If > 1 hour, contact Play
  support via Console → Help → Contact us.

- **Service-account JSON rotation.** GCP → IAM → Service Accounts
  → `palateful-ci` → Keys → Add new → JSON. Paste into both GitHub
  Secrets (`PLAY_STORE_JSON_KEY` + `FIREBASE_SERVICE_ACCOUNT_JSON`).
  Then delete the old key in the Keys tab. Rotate at least annually,
  or whenever someone with 1Password access leaves the project.

- **Upload keystore lost.** Because we use Play App Signing, this is
  **recoverable** — losing the upload key is inconvenient, not
  fatal:

  1. Play Console → Setup → App Integrity → **Request upload key
     reset**.
  2. Google re-issues the upload key. Takes 2–3 business days.
  3. Generate a new keystore (repeat Section 4). Update all GitHub
     Secrets (Section 5). Re-upload the base64 to 1Password.
  4. Next release uses the new upload key; Play re-signs it under
     the same app-signing key transparently for users. Existing
     installs keep updating without a "reinstall" prompt.

  **Prevention:** 1Password has both the keystore passwords and the
  base64-encoded keystore file. An offline encrypted copy (e.g., an
  external drive) is a belt-and-suspenders extra layer —
  recommended but not strictly required given the Play-managed
  reset path.

---

# Cross-epic references

- **`epic-android-privacy-policy-page`** — owns `https://palateful.app/privacy`
  + the `_redirects` rule that makes the URL resolve.
- **`epic-android-release-hardening`** — owns the adaptive icon
  (via `flutter_launcher_icons`), `POST_NOTIFICATIONS` manifest
  entry + runtime prompt + FCM channel, the `assetlinks.json`
  placeholder file this runbook replaces in Section 12, and the
  Crashlytics native-symbol Gradle config (`mappingFileUploadEnabled`
  + `nativeSymbolUploadEnabled`).
- **`epic-android-ci-hardening`** — owns `mobile-builds.yml`
  Flutter pinning + Gradle cache + analyze/test gate + Crashlytics
  native-symbol upload + Firebase Test Lab soft-smoke +
  `promote-android.yml` workflow + the `::notice::` build-link
  annotation.
- **`apl-2`** — owns `app/android/play-store-assets/` graphics
  (512×512 icon, 1024×500 feature graphic, 4 phone screenshots).
- **`apl-3`** — owns Section 15 (Data Safety paste blocks) + Section
  16 (Sensitive Permissions justifications) content.
- **`apl-4`** — owns Section 17 (tester recruitment checklist).
