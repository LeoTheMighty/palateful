# App Store + Google Play — public release plan

**Goal:** a stranger can search "Palateful" in the Apple App Store and in Google
Play, install it, sign up, use it, and delete their account.

**Written 2026-12-11** from the repo at `origin/main` `bff0ea2b`, public GitHub
data, public store lookups and Apple/Google documentation. Nobody logged into
App Store Connect, Play Console, Auth0, Cloudflare or AWS to write this. Anything
that lives only in those consoles is marked **NOT VERIFIED** with the check that
would settle it, and collected as questions in [§9](#9-questions-only-the-consoles-can-answer).

**Relationship to other docs.** This file does not repeat them:

- [`ANDROID.md`](../ANDROID.md) is the Play Console click-path runbook (keystore,
  service account, store listing, IARC answers, Data safety blocks, tester
  outreach). It is still the runbook to follow, **after** applying the
  corrections in [§8.2](#82-androidmd--stale-or-wrong). Several are blocking.
- [`docs/DEPLOYMENT.md`](DEPLOYMENT.md) § iOS is how a build reaches TestFlight
  (Xcode Cloud + `bin/prod-ios-deploy`).
- [`SHARE.md`](../SHARE.md) is the iOS share-extension on-device checks.

Legend: ✅ verified (the line says how) · ❌ missing · ⚠️ NOT VERIFIED (the line
says what would verify it).

---

## 0. Where things stand, in five lines

1. **Neither store lists the app.** Apple lookup for bundle id
   `com.palateful.palateful` returns 0 results; `play.google.com/store/apps/details?id=com.palateful.palateful`
   returns 404 (both checked 2026-12-11).
2. **iOS is close.** Apple account, App Store Connect record and a TestFlight
   pipeline exist (it last reported a build 2026-09-25 — see Q-A3). What is missing is store compliance, not plumbing:
   **in-app account deletion**, a support page, a corrected privacy policy,
   screenshots, and the review forms.
3. **Android has never produced a build.** No Play Console account is known to
   exist, none of the six release secrets exist, the debug build is red on
   `main` (`andbld1` — it first compiled in CI on 2026-12-11, on unmerged
   PR #141), no release build has ever been made, and the tag pipeline has at least four defects that would
   fail the first run even once the build is green ([§6.2](#62-android--tag--play-internal)).
4. **Google's closed-test gate is the long pole:** a new *personal* Play account
   needs **12 testers opted in to a closed test for 14 consecutive days**, then
   a production-access review (≤ 7 days). It cannot start until the account,
   a green release build and the store forms exist.
5. **Calendar:** iOS public around **5–12 Jan 2027**; Android public around
   **late Jan 2027**, with **mid-Feb 2027** as the date to plan around
   ([§10](#10-calendar-estimate)).

---

## 1. Leo must do these himself — nobody else can

Ordered by lead time. The first four start clocks that nothing else can
shorten, so they go first even before any code lands.

| # | Action | Why only Leo | Lead time | Hands-on |
|---|---|---|---|---|
| L1 | **Decide Play account type, then create it.** Personal: $25, government ID, identity verification. Organization: needs a legal entity and a D-U-N-S number, but is **exempt from the 12-tester/14-day gate**. Only worth it if an entity with a D-U-N-S already exists. | Identity, payment, legal entity | Personal: a few days for ID verification. Org: new D-U-N-S can take weeks | 30 min |
| L2 | **Get a physical Android phone (Android 10+, not rooted).** Google requires new *personal* accounts to verify access to a real device through the Play Console mobile app before publishing. `ANDROID.md` assumes "operator has no Android device". | Device, owner sign-in | Buy/borrow: 1–3 days | 5 min to verify |
| L3 | **Recruit ≥ 15 Android testers** (to land 12 who stay opted in for 14 days). They need an Android phone and a Google account. Start asking now; installs happen later. | Personal network | 1–2 weeks of asking | 2 h + follow-ups |
| L4 | **Apple: confirm membership is active and no agreement is pending.** Xcode Cloud reported on every `app/pubspec.yaml` commit through 2026-09-25 and **did not report on `bff0ea2b` (2026-11-25)**, which also changed `pubspec.yaml`. A pending agreement or lapsed membership is one of six possible causes, and ⚠️ NOT VERIFIED; Q-A3 lists all six and the one screen that tells them apart. See Q-A1–A3. | Account holder | Minutes, or a renewal | 10 min |
| L5 | **Apple: declare EU Digital Services Act trader status** (App Store Connect → Business). Required for every account; apps without it are not distributed in the EU. A free, no-revenue hobby app is plausibly "non-trader" — Leo's legal call. | Legal declaration | Verification can sit "In Review" for weeks (forum reports) | 10 min |
| L6 | **Auth0 dashboard:** (a) create a Machine-to-Machine app with `delete:users` on the Management API for in-app deletion ([§3.2](#32-account-deletion--blocks-both-stores)); (b) confirm the `apple` connection is configured with an Apple key (needed for Sign in with Apple and for token revocation); (c) confirm whether a username/password connection exists, for the review demo account. | Dashboard access | — | 30 min |
| L7 | **Secrets.** Generate the Android upload keystore, create the GCP service account, and paste six GitHub secrets (`ANDROID.md` §4–§7, with the corrections in §8.2). Put the Auth0 M2M secret into prod config. | Secrets | — | 1 h |
| L8 | **Merge, then confirm, the prod backend deploy** that carries account deletion. Apple tests against prod, so the endpoint must be live before submission. Note: there is **no approval prompt** — merging to `main` deploys unattended (§8.2). | Merge rights; reading prod | Same day | 10 min |
| L9 | **Create the App Review demo account** in prod, seed it with recipes/meals/a shared book, and keep it alive through review. Both stores ask for credentials (Apple "Sign-in required", Play "App access"). | Prod identity | — | 45 min |
| L10 | **Fill every store form** — App Privacy label, age rating, App Review contact (needs a phone number), content rights, export compliance on Apple; Data safety, content rating, target audience, ads, app access on Play. Drafts are in §3 and `ANDROID.md`. | Console access | — | Apple ~2 h, Play ~2 h |
| L11 | **Press the buttons:** push the first `v*.*.*` tag, roll out the closed test, click *Apply for production*, *Submit for Review*, and *Release*. | Console access, tags | — | minutes each |
| L12 | **Cloudflare:** turn off Email Obfuscation for `palateful.app`, or approve the repo-side `<!--email_off-->` fix. Live `/privacy` replaces the contact email with `[email protected]` + JavaScript. | Dashboard access | — | 5 min |
| L13 | **Sign off on the legal text** (privacy policy changes, terms if any). Leo is the publisher. | Accountability | — | 1 h reading |

Product decisions Leo must make (no console needed, but they change the work):
DEC1 iPhone-only vs. iPad ([§7](#7-things-that-will-block-a-first-submission-that-nobody-planned-for) #1) ·
DEC2 public contact email (personal address vs. an alias — it is shown publicly
on both listings) · DEC3 whether to write Terms of Use or rely on Apple's
standard EULA · DEC4 report/block for the friends feature · DEC5 "Free forever"
wording in store metadata.

**Decided by Leo, 2026-12-11:** DEC1 **iPhone-only for v1** · DEC4 **build a
minimal report + block, plus a short Terms page** (which also settles DEC3) ·
DEC5 **"free" stays in the description only** — not in the subtitle, keywords
or screenshots · B5 **one AI-consent screen covering every AI feature**, shown
once; declining disables AI-backed imports, chat and smart search. Open: DEC2.
The resulting dev specs are filed at the top of `DEV.md` under
`epic-app-store-ios-release`; account deletion is owned by branch
`feat/account-deletion`.

---

## 2. The checklist, in blocking order

Each phase lists what it unblocks. "Agent" = automatable by a coding session
in this repo; "Leo" = §1.

### Phase A — make release builds possible (blocks everything Android)

| # | Item | State today | Who | Time |
|---|---|---|---|---|
| A1 | Android debug build green | ⚠️ Red on `main`, **green on PR #141** (not merged). The `android-build` job (`flutter build apk --debug`, PR-only) passed at `a9dd1788`, CI run 48859964085, 2026-12-11 19:36:24–19:46:09 UTC. It is the first time anything in this repo has compiled Android in CI (verified via the GitHub jobs API). The fixes: AGP 8.7.3 → 8.11.1, Gradle 8.14.3, Kotlin 2.2.20, core-library desugaring, Auth0 manifest placeholders, `flutter_timezone` 5.1.1 (`2382300d` on `fix/andbld1-android-agp-upgrade`), plus the `receive_sharing_intent` JVM-target layer. Owned by the "andbld1 — Android build green" session. **Release (AAB) builds remain unproven — A2.** | Agent (other session) | merge #141 |
| A2 | Android **release** AAB builds and runs | ❌ Never built. andbld1 adds a PR-only **debug** APK job; nothing builds release (R8 shrinking, signing, Crashlytics upload). `arh-6`'s end-to-end smoke AC was never ticked. When someone does build one: `ANDROID.md` §10 (added by the andbld1 session on PR #141) documents three silent traps, each with a detection check: `apk --release` is **debug-signed** with exit 0 when `key.properties` is absent; a local release build **uploads a Crashlytics mapping file to production Firebase**; and `appbundle --release` fails in Flutter's verifier without SDK `cmdline-tools` (a tooling failure, not a compile one). `docs/DEPLOYMENT.md` has no Android build section at all. On the iOS side, the `flutter_timezone` 5.1.1 bump that the Android fix forced **compiles for iOS**: `flutter build ios` (codesigning off) produced `Runner.app` (35.7 MB), exit 0, on #141's exact `app/` tree (measured by the orchestrator session, 2026-12-11). That is a device build, not an archive, so release artifacts stay unproven on both platforms. | Agent + emulator | 0.5 d |
| A3 | Fix the tag pipeline (`mobile-builds.yml` + `Fastfile`) | ❌ Four defects, [§6.2](#62-android--tag--play-internal). One change fixes the worst two: build with `flutter build appbundle --release` instead of Fastlane's raw `gradle` action. | Agent | 0.5 d |
| A4 | Fix `promote-android.yml` track name + its fictional approval gate | ❌ [§6.3](#63-android--promotion). | Agent | 1 h |
| A5 | Exact-alarm handling on Android 14+ | ❌ `cook_timer_notification_service.dart:129` schedules with `exactAllowWhileIdle`; `SCHEDULE_EXACT_ALARM` is **denied by default** for fresh installs on Android 14+, and the `catch` at line 134 only `debugPrint`s. Cook-timer notifications will silently not fire for most new Android users. Needs `canScheduleExactNotifications()` + a settings prompt or an inexact fallback. ⚠️ NOT VERIFIED on a device. | Agent | 0.5 d |
| A6 | iOS: confirm Xcode Cloud still fires | ⚠️ NOT VERIFIED. Last status: `c1d17843`, 2026-09-25, success. None on `bff0ea2b`, which does touch `app/pubspec.yaml`. Six possible causes, one screen to separate them (Q-A3). | Leo (Q-A3) | 10 min |

### Phase B — compliance features (blocks submission on both stores)

| # | Item | State today | Who | Time |
|---|---|---|---|---|
| B1 | **In-app account deletion** | ❌ **Does not exist.** `services/api/src/routers/v1/user_router.py` has no `DELETE /users/me` (routes at lines 39–214); profile screen offers only *Logout* (`app/lib/features/profile/profile_screen.dart:615`). The only deletion path is the operator script `services/api/scripts/delete_user.py`. Spec in [§3.2](#32-account-deletion--blocks-both-stores). | Agent + Leo (L6, L8) | 3–5 d |
| B2 | Web deletion page (Google requires a URL) | ❌ `https://palateful.app/delete-account` returns 200 but is the Flutter SPA shell (same bytes as `/`). | Agent | 2 h |
| B3 | Support page (Apple requires a Support URL) | ❌ `/support` is the same SPA shell. Needs a static `app/web/support.html` with contact email, FAQ, link to deletion. | Agent | 1 h |
| B4 | Privacy policy corrections | ⚠️ Live and reachable, but **wrong in four places** ([§3.3](#33-privacy-policy-terms-support-and-deletion-urls)). Store reviewers compare it with the forms. | Agent drafts, Leo signs off | 0.5 d |
| B5 | Third-party-AI consent | ❌ Apple 5.1.2(i) now says apps must "clearly disclose where personal data will be shared with third parties, **including with third-party AI**, and obtain explicit permission before doing so." Chat goes to OpenAI/Anthropic, imports and search embeddings go to OpenAI. No consent prompt found in `app/lib/features/chat/`. Needs a one-time consent sheet before first AI use. | Agent | 1 d |
| B6 | iOS privacy manifest | ⚠️ No `PrivacyInfo.xcprivacy` anywhere in `app/ios` (0 references in `project.pbxproj`), yet `PalatefulShare/SharedState.swift:50` uses `UserDefaults`, a required-reason API. Xcode Cloud reported successful builds on 2026-09-20 through 09-25 (`8fdcaf43` … `c1d17843`), so uploads are not currently being rejected for it. Check the email for the last upload for **ITMS-91053**. If present, add a manifest to `PalatefulShare` (reason `1C8F.1`). | Leo checks, agent fixes | 1 h |

### Phase C — accounts and consoles (Leo; starts on day 1, in parallel with A/B)

L1, L2, L4, L5, L6, L7 from §1. Nothing in Phase D–F can be submitted without them.

### Phase D — store assets and metadata

| # | Item | State today | Who | Time |
|---|---|---|---|---|
| D1 | App icon | ✅ iOS 1024 marketing icon exists (`app/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png`); Play `icon-512.png` exists (512×512, no alpha, checked with `sips`). | — | — |
| D2 | Play feature graphic 1024×500 | ❌ Not in `app/android/play-store-assets/` (`apl-2` operator remainder). | Leo or design tool | 1 h |
| D3 | Screenshots | ❌ None exist for either store. Apple **requires** iPhone screenshots — its spec page names "iPhone with Dynamic Island (medium display)" (1206×2622 / 1179×2556) as required in its intro, while the table's fallbacks scale from the large sizes (1320×2868 / 1290×2796), so capture both 1320×2868 and 1206×2622 — **and 13" iPad (2064×2752 or 2048×2732) because the app is universal** (decision DEC1). Play needs 2–8 phone screenshots. No alpha. The pos-5 brief (`_bmad-output/implementation-artifacts/pos-5-app-store-and-play-console-listing-assets.md` §C) has scenes and captions — but see D5. | Agent can script simulator/emulator captures; Leo approves | 3–4 h |
| D4 | Listing copy | ✅ Drafted in `pos-5` (App Store subtitle, promo text, description, keywords; Play short/full). `ANDROID.md` §13 has an older, different Play description — pick one. | Leo | 30 min |
| D5 | Remove pricing claims from metadata | ⚠️ Apple 2.3.7: "Metadata such as app names, subtitles, screenshots, and previews should not include prices". pos-5's subtitle "Free forever. Pantry-aware.", keyword `free`, screenshot caption "Free forever — unlimited.", and the competitor-price line "$39.99–$59.99/yr" are rejection risks. Keep "free" in the description body at most. | Leo decides (DEC5) | 30 min |
| D6 | Fix landing-page store links | ❌ `app/web-landing/index.html:34,153` link `id000000000`; lines 35 and 154 link Play package `app.palateful`, which is **not** the app's package (`com.palateful.palateful`). Also, `/` currently serves the Flutter shell, not this landing page. Not a store blocker; fix once the real store IDs exist. | Agent | 15 min |

### Phase E — iOS submission

| # | Item | Who | Time |
|---|---|---|---|
| E1 | Bump `app/pubspec.yaml` (version **and** build), merge → Xcode Cloud → TestFlight ([§6.1](#61-ios--testflight--app-store)) | Agent PR, Leo merges | 30 min + ~20 min processing |
| E2 | TestFlight smoke on a real iPhone (and iPad if universal), including account deletion and the `SHARE.md` §2–§4 checks still open in `MANUAL.md` | Leo | 1–2 h |
| E3 | App Store Connect: create the version, attach the build, fill metadata, App Privacy, age rating, review notes + demo account, then *Submit for Review* | Leo | 2 h |
| E4 | Review: Apple's typical turnaround is 24–48 h; budget one rejection round on a first submission (+3–5 days) | — | 2–7 d |
| E5 | Release (manual release recommended for v1, so the backend can be watched) | Leo | 5 min |

### Phase F — Android testing ladder → production

| # | Item | Who | Time |
|---|---|---|---|
| F1 | Create the app in Play Console, fill **all** App content forms (privacy URL, app access, ads, content rating, target audience, data safety incl. the deletion URL) | Leo | 2 h |
| F2 | First AAB **manual** upload (Fastlane cannot create an app), enroll Play App Signing, **roll out** the internal release (see §6.2 defect 3) | Leo | 30 min |
| F3 | Commit the Play App Signing SHA-256 into `app/web/.well-known/assetlinks.json` (live file still has `FILL-IN-AFTER-PLAY-APP-SIGNING-ENROLLMENT`) | Agent, after Leo reads the value | 15 min |
| F4 | Create a **closed** testing track release and add the tester Google Group to it. **Internal testing does not count toward the gate.** First review of a new app's closed release can take days. | Leo | 30 min + review |
| F5 | 14 consecutive days with ≥ 12 testers opted in (a tester who opts out and back in restarts their count) | Testers | 14 d |
| F6 | *Apply for production* (three questionnaires about the test). Google: "usually takes seven days or less" | Leo | 30 min + ≤ 7 d |
| F7 | Production release + review, staged rollout % set in Play Console | Leo | 1–3 d |

---

## 3. Both stores

### 3.1 Identity facts (verified from the repo)

| Fact | Value | Where |
|---|---|---|
| iOS bundle id | `com.palateful.palateful` (+ `.share` extension) | `app/ios/Runner.xcodeproj/project.pbxproj:633,841,868` |
| Apple team | `H66YP2QFW2` | `project.pbxproj:626`, `bin/prod-ios-deploy:14` |
| Android package | `com.palateful.palateful` — **permanent after the first Play upload** | `app/android/app/build.gradle.kts:43` (line 42 still carries the template's "TODO: Specify your own unique Application ID") |
| Firebase project | `palateful` (not `palateful-prod`) | `app/android/app/google-services.json`, `app/firebase.json` |
| Version | `1.0.64+92` | `app/pubspec.yaml:19` |
| Android launcher label | `palateful` (lower case) | `app/android/app/src/main/AndroidManifest.xml:17` — cosmetic, but it is what users see under the icon |
| Sign-in | Google, Sign in with Apple (iOS only), "Other sign-in options" (Auth0 Universal Login) | `app/lib/features/auth/login_screen.dart:249,256-266,279` — satisfies Apple 4.8 as long as the Auth0 `apple` connection works (Q-A6) |

### 3.2 Account deletion — blocks both stores

**Rule.** Apple 5.1.1(v): apps that support account creation must let users
*initiate* deletion inside the app (in force since 2022-06-30); apps offering
Sign in with Apple should revoke the user's Apple tokens via the REST API.
Google: in-app deletion path **plus** a web URL where users can request
deletion without reinstalling, entered in the Data safety form.

**Today:** neither exists (B1, B2). The privacy policy's §7 says "email
leonid@ac93.org" (`app/web/privacy.html:348-356`), which satisfies neither store.

**What the feature has to do,** learned from `delete_user.py` and its notes in `CLAUDE.md`:

1. **Delete or block the Auth0 identity first, in the same request.**
   `get_current_user` re-provisions on every authed request, so deleting only
   the rows recreates the user on the next call. The repo has **no Auth0
   Management API client** — the deletion endpoint needs one (L6 provides the
   credentials).
2. Delete the user's rows by reusing `delete_user.py`'s FK-graph handling. Do
   not write a second copy. It already refuses admins and handles the blocking
   FK `ingredients.submitted_by_id`.
3. Decide what "deleted" means for `client_latencies` (761 rows on the QA
   identity survive as `SET NULL`) and `error_logs` (no FK). Say it in the
   policy and the store forms.
4. Revoke Apple tokens for Sign-in-with-Apple users. ⚠️ NOT VERIFIED whether
   Auth0 does this on user delete; check before building.
5. App side: *Profile → Delete account*, a confirmation that states what goes
   and what doesn't, then local logout. Delete S3 media.
6. Web page `/delete-account`: instructions + a mailto/request form for people
   who have uninstalled.

### 3.3 Privacy policy, terms, support and deletion URLs

Probed 2026-12-11 with `curl` against the public site (read-only GETs):

| URL | Result | Verdict |
|---|---|---|
| `https://palateful.app/privacy` | 200, `text/html`, matches `app/web/privacy.html` except Cloudflare rewrote all four `mailto:` links to `/cdn-cgi/l/email-protection` | ✅ reachable · ⚠️ contact email hidden without JS (L12) |
| `/privacy.html` | 308 → `/privacy` | ✅ |
| `/terms`, `/support`, `/delete-account` | 200, but byte-identical to `/` (1343-byte Flutter shell, title "palateful") | ❌ soft-404s — no real pages |
| `/.well-known/assetlinks.json` | 200 JSON, placeholder fingerprint | ❌ until F3 |

**The policy says things the code contradicts.** Reviewers check the policy against the forms.

| Policy says | Code says | Fix |
|---|---|---|
| "We do not persist AI chat content on our servers beyond the request lifecycle" (`privacy.html:224`) | Chat messages are stored in the `chats` table, per thread (`libraries/utils/utils/models/chat.py:19-23`) | Say they are stored, for how long, and how to delete them |
| Performance data is "aggregate, not per-person" (`privacy.html:173`) | `client_latencies.user_id` is a per-user column (`libraries/utils/utils/models/client_latency.py:92`); client errors and feedback are stored with `user_id` | Disclose as linked to the user; App Privacy "Diagnostics — linked" |
| Deletion by email only (§7) | — | Point to the in-app path and `/delete-account` |
| Recipe content is used "only … to provide the app's core features" | Imported text, photos, PDFs and audio go to OpenAI for extraction (`libraries/utils/utils/services/recipe_extractors/` — `ai_extractor.py`, `vision_extractor.py`, `pdf_extractor.py`, `audio_extractor.py` uses Whisper), and recipe text goes to OpenAI for search embeddings (`services/api/src/api/v1/search/generate_recipe_embedding.py`) | Name OpenAI as a processor of recipe content and photos, not only chat |

**Terms of Use:** not legally required by either store. Apple applies its
standard EULA if none is supplied. Apple 1.2 does require published terms and
"no tolerance for objectionable content" for user-generated-content apps
(§7 #5) — Leo's decision DEC3.

### 3.4 Store-form answers (drafts for Leo to confirm)

- **Encryption / export compliance (Apple):** ✅ answered in the binary —
  `ITSAppUsesNonExemptEncryption = false` (`app/ios/Runner/Info.plist:5`). Correct
  for HTTPS-only use. No per-build question.
- **ATT / IDFA:** ✅ not needed. No ads or attribution SDK: `app/pubspec.yaml`
  has none, `app/ios/Podfile.lock` has 0 matches for `GoogleAppMeasurement`/
  `FirebaseAnalytics`, no `AdSupport`/`AppTrackingTransparency` use in `Runner`
  or `PalatefulShare`, no `NSUserTrackingUsageDescription`. App Privacy →
  "Tracking: No".
- **App Privacy label (Apple) — draft, all "Linked to you, not used for tracking":**
  Contact Info (name, email) · User Content (photos/videos, audio — voice memos,
  customer support — feedback, other user content — recipes, notes, AI chat) ·
  Identifiers (user ID; device ID — FCM token, Crashlytics install id) ·
  Diagnostics (crash data, performance data, other diagnostic data). Decide
  whether per-route latency counts as Usage Data → Product Interaction.
- **Data safety (Play):** `ANDROID.md` §15 blocks, with the corrections in §8.2.
- **Age rating:** Apple's questionnaire changed in 2025–2026 (new 13+/16+/18+
  tiers; answers were mandatory from 2026-01-31; new descriptors from
  2026-11-16). Expect "infrequent alcohol references" (recipes) plus
  user-generated-content and AI questions. The outcome is computed by the form —
  ⚠️ NOT VERIFIED what rating results. Play IARC answers are in `ANDROID.md` §14.
- **Category:** Food & Drink on both stores.
- **Usage strings present** (`Info.plist`): camera, motion, photo library,
  notifications. ✅ Each matches a feature. *Corrected 2026-12-17:* this line
  also listed microphone and speech recognition as ✅. No feature uses either,
  and no code requests either. Leo's decision D2 (`docs/APP_STORE_LISTING.md`
  §0) removes both keys in #168.
  `UIBackgroundModes` = `remote-notification` only. ✅

---

## 4. Apple — item by item

| Item | Exists? (how checked) | Missing | Who | Time |
|---|---|---|---|---|
| Developer Program membership | ✅ active as of 2026-09-25: Xcode Cloud posted `success` statuses on `8fdcaf43`, `f729751e`, `d40e3869`, `c1d17843` (`gh api …/commits/<sha>/status`). ⚠️ individual vs. organization, renewal date, pending agreements: NOT VERIFIED (Q-A1, Q-A2) | Possibly an agreement or renewal (L4) | Leo | 10 min |
| App Store Connect app record | ✅ inferred: TestFlight needs a record, and ASC held build 88 on 2026-09-20 (DEPLOYMENT.md, read from ASC) with Xcode Cloud successes through 2026-09-25. Name/SKU/primary language: ⚠️ Q-A5 | Store metadata | Leo | — |
| Bundle id / App IDs | ✅ `com.palateful.palateful`; `.share` App ID confirmed by Leo 2026-09-20 (`MANUAL.md`) | — | — | — |
| Signing | ✅ No certificates in the repo. Xcode Cloud signs (cloud-managed); `bin/prod-ios-deploy` uses `-allowProvisioningUpdates` with automatic signing (`CODE_SIGN_STYLE = Automatic`). The Fastlane `ios beta` lane (`app/fastlane/Fastfile:27-63`, Match-based) is **dead code** — never run, removed from `mobile-builds.yml` by `tfship1`. | Delete the dead lane someday; not a blocker | — | — |
| Xcode Cloud workflow | ✅ exists only in ASC ("palateful \| Prod Deploy", start condition: `app/pubspec.yaml` changes on `main`, per DEPLOYMENT.md). Repo hooks: `app/ios/ci_scripts/ci_post_clone.sh` (Flutter pinned 3.50.3), `ci_post_xcodebuild.sh`. ⚠️ silent since 2026-11-25 (Q-A3) | — | Leo checks | 10 min |
| SDK minimum | Apple requires Xcode 26 / iOS 26 SDK for uploads since 2026-04-28. ⚠️ which Xcode the Xcode Cloud workflow pins: NOT VERIFIED (ASC → Xcode Cloud → workflow → Environment). Sept builds were accepted, so it was compliant then. | — | Leo checks | 2 min |
| TestFlight vs. App Store | TestFlight is a separate distribution. Internal testers (≤ 100) need no review; external testers need Beta App Review; builds expire after 90 days (the Sept builds expire around late December). App Store release is a separate submission with full metadata and App Review. | The App Store submission itself | Leo | E3 |
| App Review: demo account | ❌ Required by 2.1(a) for login-gated apps; the backend must be live during review | L9 | Leo | 45 min |
| App Review: age rating | ❌ not answered for a public version (§3.4) | — | Leo | 20 min |
| App Review: privacy label | ❌ (§3.4 draft) | — | Leo | 45 min |
| App Review: export compliance | ✅ `Info.plist:5` | — | — | — |
| IDFA / ATT | ✅ not applicable (§3.4) | — | — | — |
| Account deletion | ❌ (§3.2) | B1 | Agent + Leo | 3–5 d |
| Support URL | ❌ (§3.3) | B3 | Agent | 1 h |
| Screenshots | ❌ iPhone + iPad 13" (D3) | — | Agent + Leo | 3–4 h |
| EU DSA trader status | ⚠️ NOT VERIFIED (Q-A7) | L5 | Leo | 10 min |

## 5. Google — item by item

| Item | Exists? (how checked) | Missing | Who | Time |
|---|---|---|---|---|
| Play Console developer account | ⚠️ **No evidence it exists.** `MANUAL.md` item "Play Console launch runbook" is open; `ANDROID.md` Day 1 is unexecuted; 0 Android secrets in the repo (`gh secret list` → only `CLOUDFLARE_*`). Q-G1 | L1 | Leo | 30 min + verification wait |
| Personal vs. organization | ⚠️ Q-G1. **This decides whether the 14-day gate applies.** Personal accounts created after 2023-11-13 must run a closed test with **≥ 12 testers** (it was 20 when the rule launched; Google's page now says 12, so `ANDROID.md`'s 12 is right and "20" is outdated) opted in for **14 consecutive days**, then apply for production. | — | Leo | — |
| Device verification | ❌ Personal accounts must verify a physical Android 10+ phone via the Play Console app before publishing | L2 | Leo | 1–3 d to obtain |
| App record | ❌ | F1 | Leo | 10 min |
| Upload key + Play App Signing | ❌ No keystore; GitHub secrets absent. Use Google-generated app-signing key (default). Runbook: `ANDROID.md` §4, §9 | L7 | Leo | 15 min |
| CI service account | ❌ `ANDROID.md` §6 creates it in a new `palateful-prod` GCP project, but Firebase/Test Lab live in project **`palateful`** (`google-services.json`; `mobile-builds.yml:131,153`). Use `palateful`. | L7 | Leo | 20 min |
| Track ladder | internal (≤ 100 testers, optional, **does not count**) → **closed** (the gate) → open (optional) → production. `promote-android.yml` offers `closed` as a target; see §6.3 | F2–F7 | Leo | ~4 weeks |
| 12 testers × 14 days | ❌ No tester group. `ANDROID.md` §17 points it at **internal** testing — wrong track | L3, F4–F5 | Leo + testers | 14 d minimum |
| Data safety | ⚠️ Drafted in `ANDROID.md` §15, needs §8.2 fixes + the deletion URL | F1 | Leo | 45 min |
| Content rating (IARC) | ✅ answer key drafted (`ANDROID.md` §14) | F1 | Leo | 15 min |
| Target audience | 13+ per policy (`privacy.html` §5); not child-directed | F1 | Leo | 5 min |
| Target API level | ✅ Required since 2026-08-31: API 36 for new apps. `targetSdk = flutter.targetSdkVersion` (`build.gradle.kts`), which is **36** in the pinned Flutter 3.50.3 (`flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt:34`). `compileSdk` 37 (flutter_local_notifications 23 needs it), `minSdk` 26 (auth0_flutter 3 / Auth0.Android 4 floor; deps1, 2026-12-17). | — | — | — |
| 16 KB page size | ⚠️ Play's enforcement date for updates is reported as 2027-02-01 (secondary sources disagree). Flutter ≥ 3.32 engine is compliant; plugin native libraries are the risk. Check Play Console → App bundle explorer after F2. | — | Leo reads | 5 min |
| Exact alarms | ⚠️ `SCHEDULE_EXACT_ALARM` declared (`AndroidManifest.xml:2`), no runtime handling (A5). Do not switch to `USE_EXACT_ALARM`; Play reserves it for alarm-clock/calendar apps. | A5 | Agent | 0.5 d |

---

## 6. Release mechanics in this repo today

### 6.1 iOS — TestFlight → App Store

**What cuts a build:** a merged PR whose diff touches `app/pubspec.yaml` →
Xcode Cloud "Prod Deploy" (configured only in ASC) → archive → TestFlight
(DEPLOYMENT.md §"Xcode Cloud — the CI path"). Manual fallback: `bin/prod-ios-deploy`.

**What cuts a release:** nothing in the repo. The App Store submission and the
*Release* button are App Store Connect clicks (E3–E5). No tag, workflow or
script submits for review.

**Version bump wiring:**
- `app/pubspec.yaml:19` is the only source. Nothing bumps it; `bin/prod-ios-deploy:21` reads it and `:66` prints "Don't forget to commit the version bump!".
- The repo's habit is to bump **only the build number** (`+89` … `+92` all on `1.0.64`). **That stops working after the first App Store release:** once 1.0.64 is live, App Store Connect closes that version train and rejects new builds that reuse `1.0.64`. Every release after the first must bump the version name.
- A `pubspec.yaml` edit that is not a bump still fires Xcode Cloud: `c1d17843` (a dependency edit, version unchanged at `+92`) got `success`. That means either Xcode Cloud assigns its own build number or the second `+92` was not uploaded. ⚠️ Q-A4. Until answered, the repo's `+N` is not a reliable record of App Store Connect's build numbers — the drift DEPLOYMENT.md already describes.
- The `andbld1` merge edits `pubspec.yaml` (`flutter_timezone`) and will therefore fire Xcode Cloud. Harmless, but expected.
- **A plan PR put shake-to-report implementation on `main` and into prod.** #133 (`bff0ea2b`) is titled "plan: shake-to-report — devx workstream through Gate 4 (**do not merge yet**)" and merged on 2026-11-25. `git log -S` names it as the commit that introduced:
  - **the server half (Phase 1):** `shake_report_ring` in `services/api/src/config.py:83` (default `"admins"`, mirrored at `terraform/environments/prod/main.tf:256`) and the `shake_report` field in `services/api/src/api/v1/flags/get_perf_flags.py:47,68`;
  - **the recognizer (Phase 3):** `app/lib/core/shake/motion_source.dart` + `shake_recognizer.dart` with tests, `sensors_plus` (`app/pubspec.yaml:93`), and the motion string in `app/ios/Runner/Info.plist:74-75`.
  Its `main` run, CI run 45678162581, then ran `deploy-images` (api, worker, migrator, parser), `terraform-prod` and `deploy-services`, all `success`, 2026-11-25 19:17–19:33 UTC, with no approval prompt (see §8.2). So the ring has been live in prod since then, defaulting to `admins`. **No client reads it:** nothing in `app/lib` imports `core/shake/`; the only match is a doc comment inside the recognizer. Implementation code travelled past the workstream branch's isolation inside a plan PR. For this release, it means the first App Store build will carry a motion dependency and a motion usage string for a feature no user can reach — not a review blocker, since iOS shows the string only when motion is requested, but expect it unless the shake stories land first.

### 6.2 Android — tag → Play internal

**What cuts a build:** `git tag vX.Y.Z && git push origin vX.Y.Z` →
`.github/workflows/mobile-builds.yml:29-33` → `bundle exec fastlane android internal`
(`:117-125`) → Play **internal** track. 0 runs ever (`gh api …/workflows/mobile-builds.yml/runs` → `total_count: 0`); 0 tags exist locally, on the remote, or via the API.

**Version bump wiring:** none. The tag name is used only to print a notice
(`mobile-builds.yml:163-167`); nothing checks that it matches `pubspec.yaml`,
and nothing bumps either.

**Defects that would fail the first run, even with a green build.** The job
never calls `flutter build`. Its steps, in order: `flutter pub get`
(`mobile-builds.yml:96-98`) → `flutter analyze` (`:100-104`) → `flutter test`
(`:106-108`) → `bundle exec fastlane android internal` (`:117-125`), whose
`gradle(task: "bundle", build_type: "Release", project_dir: "android/")`
(`app/fastlane/Fastfile:77-87`) runs `android/gradlew bundleRelease` **directly**,
not through `flutter`. That one fact causes defects 1 and 2.

**Measured 2026-12-11** on a clean copy of `origin/main`'s `app/` (`git archive`,
then `flutter pub get`, Flutter 3.41.7): exit 0, **no `android/gradlew`**, and
`android/local.properties` holds only `sdk.dir` and `flutter.sdk` — no
`flutter.versionCode`, no `flutter.versionName`.

1. **`gradlew` is not in the repo, and nothing in the job creates it.**
   `app/android/.gitignore:4-5` ignores `/gradlew` and `/gradlew.bat`;
   `git ls-files app/android` confirms neither (nor `gradle-wrapper.jar`) is
   tracked. `flutter build` *does* regenerate the wrapper — but only on its
   Gradle-invoking paths: `injectGradleWrapperIfNeeded` runs from
   `GradleUtils.getExecutable` (`flutter_tools/lib/src/android/gradle_utils.dart:227-230`),
   whose only callers are `buildGradleApp`, `buildGradleAar` and
   `getBuildVariants` in `android/gradle.dart`. `pub get`, `analyze` and `test`
   reach none of them (measured above for `pub get`). Expected failure:
   Fastlane's `gradle` action cannot find `android/gradlew` (⚠️ the exact
   Fastlane error text is NOT VERIFIED — Fastlane is not installed here).
2. **Even with a wrapper, every CI AAB would be `versionCode 1`.**
   `build.gradle.kts:48` reads `flutter.versionCode`; the Flutter Gradle
   plugin takes it from `local.properties` and defaults to `"1"`
   (`FlutterPlugin.kt:129-130`). Only `flutter build` writes it there
   (`gradle_utils.dart:1162-1168`, called from `buildGradleApp`). So the first
   CI upload collides with the manual first upload (`92`), and the second CI
   upload duplicates the first.
   **Fix for 1 and 2 together:** build with `flutter build appbundle --release`,
   sign via a `key.properties` written from the secrets (the form
   `build.gradle.kts:52-63` already reads), and give Fastlane the `aab:` path
   for upload only.
3. **A draft app rejects non-draft releases.** `ANDROID.md` §10 step 5
   (line 335) says save the first manual release and *not* click review, which
   leaves the app in draft. The Play API then refuses `upload_to_play_store`
   without `release_status: "draft"` ("Only releases with status draft may be
   created on draft app"), and `Fastfile:90-94` sets none. Either roll out
   the first internal release by hand before the first tag, or set
   `release_status: "draft"` until the app has been published once.
4. **`FIREBASE_SERVICE_ACCOUNT_JSON` is a hard requirement.**
   `google-github-actions/auth@v2` (`mobile-builds.yml:91-94`) is not
   `continue-on-error`, so an absent secret fails the job before the build
   (also noted in `tfship1`). All six secrets are absent today.

Also unproven: R8 shrinking in release mode (Auth0, Firebase, JankStats bridge)
and Crashlytics symbol upload. A2 covers both.

### 6.3 Android — promotion

`.github/workflows/promote-android.yml` → `fastlane android promote`
(`Fastfile:102-121`), moving an AAB between tracks without rebuilding.

- **`target_track: closed` (`promote-android.yml:36-43`) is not a Play track
  name.** Google's API names production `production` and open testing `beta`;
  closed tracks have custom names, and the default closed track on phone apps
  is shown as "Closed testing – Alpha" (API name `alpha`). ⚠️ NOT VERIFIED
  against this account — read the track name in Play Console once it exists
  and use that.
- **The approval gate does not exist.** The header (`promote-android.yml:13-15`)
  and `ANDROID.md` §20 (line 950) say `environment: production` makes GitHub ask
  for approval. `gh api repos/LeoTheMighty/palateful/environments` shows
  `production` with **no protection rules**, and `MANUAL.md` § "Re-check the
  `production` environment before adding any reviewer to it" explains why
  adding one would break `deploy-freshness`. Today, anyone with write access
  can promote to production in one click. The same false claim covers every
  backend deploy (`ci.yml:8-10`, `force-deploy.yml:11-13` — §8.2). Use a separate environment
  (e.g. `play-production`) with Leo as the required reviewer.
- The lane promotes "the latest AAB on the source track" with no
  `version_code`. Pin it.

### 6.4 The sequence that should exist (after A1–A4)

1. PR: bump `app/pubspec.yaml` — the version name for every public release, the build number always. Merging it fires Xcode Cloud → TestFlight.
2. After main CI is green: Leo tags that merge commit `v<version>` (`version` = the pubspec version name). → `mobile-builds.yml` → Play internal.
3. Smoke both builds (TestFlight + internal track).
4. iOS: App Store Connect → submit that build for review → release.
5. Android: `promote-android.yml` internal → closed (until production access) → production, then set the rollout % in Play Console.

A cheap guard worth adding to `mobile-builds.yml`: fail when the tag ≠ `v` + the pubspec version name.

---

## 7. Things that will block a first submission that nobody planned for

1. **The iOS app is universal (iPhone + iPad).** `TARGETED_DEVICE_FAMILY = "1,2"`
   (`project.pbxproj:613,744,797`), plus iPad-only orientations in
   `Info.plist`. Apple then requires 13" iPad screenshots, and reviewers often
   test on iPad. Going iPhone-only (`"1"`) is safe **before the first public
   release**; dropping iPad support from an app already live on iPad is
   restricted (⚠️ NOT VERIFIED against Apple's current docs — check ASC help
   before treating it as reversible). Decision DEC1, before E3. Editing `app/ios/` belongs to a release
   PR, not this doc.
2. **No account deletion anywhere** (§3.2). An automatic rejection on Apple
   and a policy violation on Play. The single largest engineering item.
3. **Third-party AI consent** (B5). Apple added the "including with third-party
   AI" wording to 5.1.2(i). Palateful sends chat, recipe text and video
   transcripts to OpenAI/Anthropic with no consent prompt.
4. **The privacy policy contradicts the code** (§3.3). Store reviews compare
   the policy with the declared data types.
5. **User-generated content (Apple 1.2).** Users can search other users
   (`GET /users/search`), send friend requests (`friends_router.py:76`) and
   share recipe books. 1.2 requires filtering, reporting, blocking, and
   published contact info. There is unfriend (`friends_router.py:66`) and
   decline, but no report or block. Since sharing needs an accepted invitation
   a reviewer may not apply 1.2, but if they do, it is a rejection. Cheap
   insurance: "Report" (mail to support) and "Block" (stop requests) on a
   friend's profile, plus a short terms page. Decision DEC4.
6. **Social-video import uses `yt-dlp`** (`services/worker/pyproject.toml:20`,
   used from `libraries/utils/utils/services/recipe_extractors/`) to fetch
   TikTok/Instagram/YouTube media server-side. Apple 5.2.3 bars apps that
   "download media from third-party sources … without explicit authorization".
   Palateful never hands the media to the user, which is the defensible
   reading. Describe the feature as "extract a recipe from a video link" — never
   "download" — in the listing and in the review notes.
7. **Pricing in metadata** (item D5, decision DEC5). The pos-5 subtitle, keyword and screenshot
   captions put "free" in places 2.3.7 names, and the description quotes
   competitors' prices.
8. **Android timers break silently on Android 14+** (A5).
9. **Google identity is tied to Leo personally.** On a personal account the
   developer name is shown publicly, and any account email entered as
   "contact" is published. `ANDROID.md` hard-codes `leonid@ac93.org` as the
   public contact (DEC2).
10. **Holidays.** Starting on 2026-12-14 puts App Review, the first Play review
    and tester recruitment across Dec 23 – Jan 1. ⚠️ NOT VERIFIED whether Apple
    holds a holiday submission freeze this year; expect slower reviews either way.
11. **The backend must be fresh before review.** Prod ran a 52-day deploy
    freeze in Sept (`MANUAL.md`, `deploy-freshness`). Account deletion is a
    backend change, so the prod deploy (L8) is on the iOS critical path.
12. **The Sept 20–25 TestFlight builds expire 90 days after upload** — late
    December. Testers lose the app unless a new build ships (E1 handles it).
13. **Apple's UIScene lifecycle deadline — not a v1 blocker, a hard v1.1
    deadline, and possibly a live risk today.**
    - **The rule.** Apple, 2026-09-09: "Starting April 2027, apps and games
      uploaded to App Store Connect need to meet the following minimum
      requirements: iOS and iPadOS apps must be built with the iOS 27 &
      iPadOS 27 SDK or later" (day in April not published). Flutter's
      migration guide: "Beginning with Xcode 27 (iOS 27 SDK), Apple mandates
      the `UIScene` lifecycle for UIKit apps. Flutter apps built with Xcode 27
      that do not adopt `UIScene` fail to launch on startup." The failure is
      an app that does not open. No build, test or upload gate here catches it.
    - **Palateful is on the legacy lifecycle.** `app/ios/Runner/Info.plist`
      has no `UIApplicationSceneManifest`. `AppDelegate` subclasses
      `FlutterAppDelegate` without `FlutterImplicitEngineDelegate`, registers
      plugins in `didFinishLaunchingWithOptions` (`AppDelegate.swift:26`),
      and builds the push and MetricKit method channels from
      `window?.rootViewController` there (`:28-42`). The guide says that
      access "might crash" once scenes are on. Flutter 3.41 (our pin)
      auto-migrates "eligible" apps; ours was not migrated, and this is why.
      **So the migration is not a manifest key plus a flag.** It reworks how
      the push and MetricKit channels obtain their messenger (the guide's
      `FlutterImplicitEngineDelegate.didInitializeImplicitFlutterEngine`),
      and it must be proven by launching on a device, not by a green build.
      Size it as real work (`uiscn1`), not as a March one-liner. `flutter build ios`
      on #141's tree still prints the UIScene warning (measured by the
      orchestrator session, 2026-12-11).
    - **Calendar.** v1 (Jan 2027) can ship built with Xcode 26, which App
      Store Connect accepts until April 2027, so it is **not a v1 blocker**.
      Every upload from April 2027 must use the iOS 27 SDK, so the migration
      must land and be device-tested **before April 2027** — the deadline for
      v1.1 or any v1 hotfix.
    - **Why it may be live now.** Xcode 27 is out: App Store Connect release
      notes list Xcode 27.3 RC uploads as accepted on 2026-12-07. If the
      Xcode Cloud workflow is set to "latest release", or the Mac that runs
      `bin/prod-ios-deploy` updates to Xcode 27, the next build is built with
      the iOS 27 SDK and **will not launch** — and TestFlight processing will
      not flag it. Q-A8 (which Xcode the workflow uses) is therefore urgent.
      Pin the workflow to Xcode 26.x until the migration lands.

---

## 8. Status of prior planning, judged against the repo

### 8.1 Epics

Story files under `_bmad-output/implementation-artifacts/` still say
`ready-for-dev` for stories `sprint-status.yaml` marks `done` (all of
`arh-*`, `ach-*`, `app-*`, `apl-1/3/4`). The verdicts below come from the code,
not either status line.

| Epic | Verdict | Evidence |
|---|---|---|
| `epic-android-privacy-policy-page` | **Done, content now stale** | `/privacy` live (200), deploy smoke at `.github/workflows/ci.yml:643-658`. `_redirects` is deliberately empty (auto-strip works). Content wrong in four places (§3.3). |
| `epic-android-release-hardening` | **Code done; debug compiles (PR #141), release never built** | Manifest has `POST_NOTIFICATIONS` (line 8), no `READ_MEDIA_*`, an `autoVerify` https filter (line 56); `mipmap-anydpi-v26/ic_launcher.xml` and `flutter_launcher_icons` exist; channel `palateful_default` (`push_notification_service.dart:20`); Crashlytics config in `build.gradle.kts`; `key.properties.example` exists. Emulator ACs (arh-1, arh-4) and the release smoke (arh-6) were never run: until PR #141 nothing compiled, and a release build has still never been made. `assetlinks.json` fingerprint is still a placeholder. |
| `epic-android-ci-hardening` | **Written, never run, defective** | `mobile-builds.yml` has the pin, caches, analyze/test, auth, Test Lab and notice; `promote-android.yml` exists. 0 runs, 0 secrets, and the defects in §6.2–6.3. |
| `epic-android-play-console-launch` | **Partly written, not executed** | `ANDROID.md` has all sections, with the errors in §8.2. `apl-2` assets: feature graphic and 4 screenshots missing. No Play account. |
| `epic-ios-native` | **Partial, not in the build** | Story 1 (notification actions) is wired in Dart. `app/ios/PalatefulWidgets/` and `PalatefulNotificationService/` hold Swift sources, but `project.pbxproj` has **0 references** to either — the only native targets are Runner, RunnerTests and PalatefulShare. Widgets, Live Activities, Siri and Control Center do not ship. Not a release blocker. |
| `epic-share-ios-extension` | **Done in code; device checks open** | `PalatefulShare` target and App ID exist; shipped in TestFlight builds. `SHARE.md` §2–§4 open in `MANUAL.md`. |
| `epic-share-android-entrypoint` | **Done in code; never run** | Manifest has the MIME list and `SEND_MULTIPLE` filters (lines 67–156). No Android build has ever run it. |

### 8.2 `ANDROID.md` — stale or wrong

Apply these before following it.

| Where | Problem | Correction |
|---|---|---|
| §3 (line 119) | "Choose **Personal** … simpler" leaves out that personal = the 12×14 gate + device verification + no Android device | Make it decision L1 |
| §6 (lines 210–261) | GCP project `palateful-prod`; the Firebase project is `palateful`. Play access is granted in Play Console (§7 already does this); the `roles/androidpublisher.user` gcloud grant is at best redundant (⚠️ NOT VERIFIED that the role exists) | Use project `palateful`; drop the androidpublisher grant |
| §10 (line 335) | "Do not click Review release yet" leaves the app in draft → first tag fails (§6.2 #3) | Roll out internal once, or set `release_status: "draft"` |
| §15 Block 3 (line 539), Block 4 | Deletion = "email leonid@ac93.org" | In-app path + `/delete-account` URL |
| §15 Block 6 (line 596) | "in-app 'clear chat history' clears server-side copies" — the privacy policy says chats are never stored; the code stores them | Make the three agree (§3.3) |
| §15 Block 7 | "anonymous aggregates" — rows carry `user_id` | Linked to the user |
| §16 (lines 660 and 707) | Section 16 appears **twice**; the second is a leftover "placeholder until that story lands" | Delete the second |
| §16 Block 3 (line 688) | CAMERA justification, but the manifest declares no CAMERA permission | Drop it |
| §17 (line 718) | Testers go on the **Internal** testing track "so the 14-day gate starts accruing". Internal testing does not count; the gate needs a **closed** test | Closed track (F4) |
| §18 | Tag → internal "within ~10 minutes" | Will fail as written (§6.2) |
| §20 (line 950) | "GitHub prompts for `production` environment approval" | It does not (§6.3) |

**The same false gate is claimed outside `ANDROID.md`, and there it covers
every backend deploy.** `gh api repos/LeoTheMighty/palateful/environments/production`
returns `"protection_rules": []` (re-read 2026-12-11). These sentences are
therefore false, and have been for every deploy the repo has run:

| Where | Claim (verbatim) | Reality |
|---|---|---|
| `.github/workflows/ci.yml:8-10` | "every deploy-touching job sets `environment: production`, so GitHub's required-reviewer gate on that environment applies — nothing reaches AWS without approval." | The five deploy jobs (`deploy-web` :586, `deploy-images` :745, `terraform-prod` :798, `run-migrator` :953, `deploy-services` :1022) run on every push to `main` once CI passes, with no approval |
| `.github/workflows/force-deploy.yml:11-13` | "Every deploy-touching job sets environment: production, so GitHub's required-reviewer approval gate applies to each one — nothing reaches AWS without human approval." | Same |
| `.github/workflows/promote-android.yml:13-15` | "Gated by `environment: production` — GitHub prompts for reviewer approval" | Same |
| `docs/DEPLOYMENT.md:14-16, 23` | Deploy is `.github/workflows/deploy.yml`, "gated by manual approval in the GitHub 'production' environment"; "approve in GitHub when prompted" | `deploy.yml` does not exist (deploy jobs live in `ci.yml`); there is no prompt |

A comment asserting a gate that does not exist is worse than no comment: it is
what a reader checks *instead of* the environment. The fix is not simply
adding a reviewer to `production` — `MANUAL.md` § "Re-check the `production`
environment before adding any reviewer to it" explains that would stall
`deploy-freshness`. Either give deploys their own gated environment, or
correct the four comments to say deploys are unattended. Leo's call.
| `play-store-assets/README.md` | Calls the store-listing section "Section 12"; it is §13 | Cosmetic |

The other `ANDROID.md` content — the keystore commands, IARC answer key,
Data safety block structure and tester outreach templates — still holds.

---

## 9. Questions only the consoles can answer

Leo, these are reads, not actions. Each one changes the plan.

**Apple / App Store Connect**
- **Q-A1** Membership: active? Renewal date? Individual or organization (this decides the seller name shown on the store)? → developer.apple.com/account → Membership.
- **Q-A2** Any agreement waiting for acceptance? → App Store Connect → Business.
- **Q-A3** Why is there no Xcode Cloud status on `bff0ea2b` (2026-11-25)? ⚠️ NOT VERIFIED — the silence is consistent with at least six causes, and they lead to different fixes. What *is* verified: `bff0ea2b` does change `app/pubspec.yaml` (GitHub's commit API lists it among the 53 files; the diff adds `sensors_plus`), so under the start condition DEPLOYMENT.md recorded on 2026-09-20 it should have fired. It has 0 commit statuses and only `github-actions` check-runs.

  | Cause | What it means |
  |---|---|
  | Start condition changed in ASC since 2026-09-20 | Nothing is broken; the rule moved |
  | Workflow disabled | Re-enable it |
  | GitHub repository connection dropped / app access revoked | Reconnect in ASC → Xcode Cloud → Settings |
  | Build ran, but status reporting to GitHub broke | Builds may be fine; only the signal is gone |
  | Pending agreement or lapsed membership (Q-A1/A2) | Blocks builds and uploads |
  | Monthly compute hours exhausted | Waits for the reset |

  **One glance to tell them apart:** App Store Connect → Xcode Cloud → **Builds**. If a build for `bff0ea2b` is listed, it is the status-reporting cause (read its result there). If none is listed, open the workflow: the *Start Conditions* panel and an enable toggle are on that screen; an agreement or membership problem shows as a banner across the top of App Store Connect; the repository connection and usage are under Xcode Cloud → *Settings*. **Why it is near-term:** the `andbld1` merge edits `app/pubspec.yaml` (`flutter_timezone`), so whether that merge fires a build is the next real test.
- **Q-A4** Highest TestFlight build number, and does Xcode Cloud override `CFBundleVersion` with its own number? → ASC → TestFlight; Xcode Cloud → Settings.
- **Q-A5** App record name (is "Palateful" reserved?), primary language, SKU.
- **Q-A6** Auth0 `apple` connection configured with a Sign in with Apple key? Does deleting an Auth0 user revoke Apple tokens? → Auth0 dashboard.
- **Q-A7** EU DSA trader status declared?
- **Q-A8** **(urgent — §7 #13)** Which Xcode version does the "Prod Deploy" workflow use (Xcode 27 builds without UIScene do not launch), and does it have a TestFlight post-action with a tester group?
- **Q-A9** Did the last upload's email mention **ITMS-91053**?

**Google / Play Console**
- **Q-G1** Does a Play developer account exist? Personal or organization? Created when?
- **Q-G2** Can you get an Android 10+ phone for device verification?
- **Q-G3** Is there a legal entity with a D-U-N-S number (the organization route)?

**Auth0**
- **Q-G4** Is a username/password database connection enabled (for the review demo account), and what are the Android callback/logout URLs (`MANUAL.md` § btri01 already asks)?

---

## 10. Calendar estimate

Assumes Leo starts L1/L2/L4 on **Mon 2026-12-14**, an agent picks up A3–A5 and
B1–B5 the same week, and `andbld1` lands by Dec 18. Every date after a store
review is a range, because review time is Apple's and Google's.

| When | iOS | Android |
|---|---|---|
| Dec 14–18 | L4, L5, L6; B1–B5 built; DEC1 decided | L1 signup + ID verification starts; L2 phone; L3 asking testers; A1–A5 |
| Dec 21–24 | L8 prod deploy; E1 TestFlight; E2 smoke; D3 screenshots; **E3 submit** (best case) | Account verified (if Google is quick); F1 forms; F2 first upload; F3 assetlinks |
| Dec 28 – Jan 2 | Review + likely one rejection round (holiday-slowed) | F4 closed release in review; testers opt in as it goes live |
| **Jan 5–12, 2027** | **Public on the App Store** (realistic) | 14-day clock running (F5) |
| Jan 12–19 | — | Day 14 at the earliest; F6 apply for production |
| **Jan 19–29** | — | Production access granted (≤ 7 d), F7 release review → **public on Google Play** (realistic) |
| **before April 2027** (Apple has not published the day) | **UIScene migration landed and device-tested** (§7 #13; story `uiscn1`): from "April 2027" every upload must use the iOS 27 SDK. Any day in April is possible, so plan to finish by the end of March | — |
| **mid-Feb 2027** | — | Planning-safe date: allows a slow ID verification, a closed-release rejection, or a tester shortfall that restarts the 14 days |

**Best case** (everything first-time, no holidays): iOS ~Dec 24, Android ~Jan 15.
**Leo's hands-on time** end to end: roughly 12–16 hours spread over 6–8 weeks,
most of it in console forms, screenshots and tester follow-up.

**What would move the dates most:** (1) whatever silenced Xcode Cloud (Q-A3) —
most of its six causes are quick to fix once known, and all are invisible until checked;
(2) the Play account type — an existing organization with a D-U-N-S removes
the 14-day gate entirely; (3) account deletion slipping, since both stores
wait on it.

---

## Sources (store rules, retrieved 2026-12-11)

- Google Play — testing requirements for new personal accounts: <https://support.google.com/googleplay/android-developer/answer/14151465>
- Google Play — target API level (API 36 from 2026-08-31): <https://developer.android.com/google/play/requirements/target-sdk>
- Google Play — account deletion requirements: <https://support.google.com/googleplay/android-developer/answer/13327111>
- Google Play — device verification for personal accounts: <https://support.google.com/googleplay/android-developer/answer/14316361>
- Google Play Developer API — track names: <https://developers.google.com/android-publisher/tracks>
- Android — 16 KB page sizes: <https://developer.android.com/guide/practices/page-sizes>
- Android 14 — exact alarms denied by default: <https://developer.android.com/about/versions/14/changes/schedule-exact-alarms>
- Apple — App Review Guidelines (1.2, 2.1(a), 2.3.7, 4.8, 5.1.1(v), 5.1.2(i), 5.2.3): <https://developer.apple.com/app-store/review/guidelines/>
- Apple — account deletion guidance: <https://developer.apple.com/support/offering-account-deletion-in-your-app>
- Apple — screenshot specifications: <https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications>
- Apple — age rating updates: <https://developer.apple.com/support/upcoming-requirements/requirement-20260131a>
- Apple — SDK minimum (Xcode 26 / iOS 26 SDK): <https://developer.apple.com/news/upcoming-requirements/?id=04282026a>
- Apple — EU DSA trader requirements: <https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements>
- Fastlane `supply` (first upload must be manual; draft-app error): <https://docs.fastlane.tools/actions/supply/>
- Apple — "App Store submissions now open for the latest OS releases" (2026-09-09; iOS 27 SDK required from April 2027): <https://developer.apple.com/news/?id=k1mtkt1k>
- Flutter — UIScene migration guide (Xcode 27 apps without UIScene fail to launch): <https://docs.flutter.dev/release/breaking-changes/uiscenedelegate>
- App Store Connect release notes (Xcode 27.3 RC uploads accepted, 2026-12-07): <https://developer.apple.com/help/app-store-connect/release-notes/>
