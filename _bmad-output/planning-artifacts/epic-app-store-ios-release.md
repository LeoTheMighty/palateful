<!-- filed 2026-12-11 from docs/APP_STORE_RELEASE.md (PR #140); D-8 stage skip: small, unambiguous stories go straight to dev specs -->
# Epic: App Store (iOS) public release

## Goal

A stranger can find "Palateful" in the Apple App Store, install it, sign up,
use it, and delete their account. Source of every finding and line reference:
`docs/APP_STORE_RELEASE.md` (PR #140).

**Android is out of scope** (Leo, 2026-12-11: hold off on the Android
release). That excludes the Play account, the `mobile-builds.yml` /
`Fastfile` / `promote-android.yml` fixes, and the Android 14 exact-alarm
fix. They stay documented in `docs/APP_STORE_RELEASE.md` §6.2–6.3 and A5.

## Locked decisions (Leo, 2026-12-11 — do not re-litigate)

1. **iPhone-only for v1.** `TARGETED_DEVICE_FAMILY = 1`; no iPad screenshots.
   iPad support can be added later; removing it after release is the hard
   direction.
2. **Build a minimal report + block, plus a short Terms page** (Apple 1.2
   insurance). "Report" reaches support; "Block" stops requests, invites and
   shares from that user.
3. **"Free" appears in the App Store description only** — not in the
   subtitle, keywords or screenshots (Apple 2.3.7).
4. **One AI-consent screen covers every AI feature** (Apple 5.1.2(i)). Shown
   once: in onboarding for new users, at first launch for existing users.
   Declining disables AI-backed imports, chat and smart search.

## Not a story here: account deletion

Owned by the session "account deletion for the stores", branch
`feat/account-deletion` (endpoint, in-app entry point, Auth0 Management
client, product questions such as hard delete vs. grace period). This epic
**does not** file a spec for it. Stories that depend on it say
`Blocked-by: feat/account-deletion`.

## Shared constraints

- **Version bump:** no story bumps `app/pubspec.yaml` except `iship1`, which
  carries the release. Editing `pubspec.yaml` on `main` fires Xcode Cloud
  (`docs/DEPLOYMENT.md`), and CLAUDE.md § "A UI change is not shipped until
  it is on a phone" lets a multi-story release defer the bump to its final
  merge.
- **Rebase warning:** shake-to-report (workstream f89791) is mid-flight in
  `app/lib/main.dart` and `app/lib/core/router/app_router.dart`. Stories that
  touch either file (`aicns2`, `ugcrb2`) should expect to rebase.
- Leo-only steps are in `MANUAL.md` § "App Store (iOS) public release";
  open decisions are in `INTERVIEW.md`.

## Stories (dependency order)

### ipadf1 — iPhone-only device family for v1
No dependencies.

### iospm1 — iOS privacy manifests for Runner and PalatefulShare
No dependencies.

### stweb1 — Real /support and /terms pages, contact email visible without JavaScript
No dependencies.

### aicns1 — Backend: record AI consent and refuse AI work without it
No dependencies.

### aicns2 — App: one AI-consent screen, a settings toggle, and gated AI entry points
Depends on `aicns1`.

### ugcrb1 — Backend: block a user and report a user or content
No dependencies.

### ugcrb2 — App: Report and Block on other users' surfaces
Depends on `ugcrb1`.

### pvpol1 — Privacy policy v1.1 matches the code, plus a /delete-account page
Depends on `feat/account-deletion`, `aicns1`, `ugcrb1`.

### aslist — App Store listing, privacy-label and review-notes pack
Depends on `pvpol1`, `stweb1`.

### asshot — iPhone App Store screenshots, reproducible from the repo
Depends on `ipadf1`.

### iosrel — App Store release runbook and a released-version guard
No dependencies.

### iship1 — Cut the first public iOS release candidate
Depends on every story above plus `feat/account-deletion`.

### dgate1 — Deploy comments claim an approval gate that does not exist
No dependencies. Decision pending in `INTERVIEW.md`.

### lndlk1 — Landing page links to the live App Store listing
Depends on `iship1` and the app being live.

### uiscn1 — Migrate iOS to the UIScene lifecycle before the April 2027 iOS 27 SDK floor
No dependencies. **Not a v1 blocker; the v1.1 deadline** (April 2027, day unpublished). Serialise with `ipadf1`/`iospm1` (shared pbxproj).

### iparet — Retro + LEARN.md updates (interim retro discipline)
Depends on every story above.
