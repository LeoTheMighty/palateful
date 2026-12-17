# App Store listing pack — Palateful for iPhone, v1

Leo fills App Store Connect by hand from this file. Every field is ready to
paste, and every privacy and age-rating answer names the code that makes it
true and the privacy-policy sentence that says it. Story `aslist`
(`dev/dev-aslist-2026-12-11T13:00-app-store-listing-pack.md`).

**Scope.** This is the iPhone app only: v1 is iPhone-only (Leo, 2026-12-11;
`ipadf1`). Google Play has its own forms (`ANDROID.md` §14–15).

**What this was checked against (2026-12-17).**

| Source | Where | State |
|---|---|---|
| App code | `main` at `b6cafc5b` | ugcrb1, ugcrb2, aicns1, aicns2, iospm1, ipadf1 merged |
| Privacy policy **v1.1** | `app/web/privacy.html` on `feat/dev-pvpol1` (PR #158) at `a38f717b` | **not merged**; the live site still serves v1.0, which this label contradicts |
| Policy claims ledger | `docs/PRIVACY_POLICY_CLAIMS.md` on the same branch | each claim → code line |
| Account deletion | `feat/account-deletion` (PR #152) | **not merged** |
| Terms, support pages | `feat/dev-stweb1` (PR #147) | **not merged** |

**Submit only after** #158 (policy v1.1), #147 (`/support`, `/terms`) and
#152 (in-app deletion) are deployed, **and the build has neither
`firebase_performance` (story `deps1`) nor the microphone and speech
permissions (#168)**. If the policy v1.1 is not live, this label contradicts
the live policy. If #152 is not in the build, the review notes describe a
button that is not there. If `firebase_performance` is still in the build, the
label under-declares (§0 D1).

Where the policy and the code disagree, this file says so in §0 and does not
pick one. "NOT VERIFIED" means nobody checked it; each one says what would
settle it.

---

## 0. Open items and Leo's decisions

**Placeholders to fill (do not invent):**

- `[DEMO ACCOUNT EMAIL]`, `[DEMO ACCOUNT PASSWORD]`, and the second account's
  names in §5. Seeding list: §5.2. `MANUAL.md` "Create the App Review demo
  account in prod" is the same task.
- App Review contact (first name, last name, phone, email): §5.1.
- Screenshots: §7. These are story `asshot`, which needs a device.

**Policy versus code — what was found, and Leo's decisions (2026-12-17):**

| # | What | Code / fact | Policy v1.1 | Decision |
|---|---|---|---|---|
| D1 | **Coarse location from IP (Firebase Performance)** | Firebase's own disclosure page says Performance Monitoring always collects "IP addresses … for geography-based segmentation of performance data" ([Firebase](https://firebase.google.com/docs/ios/app-store-data-collection), read 2026-12-17). Apple: "Declare the relevant data types based on how you use IP address, such as … coarse location". Nothing else in the app or our servers uses an IP for location: the API reads a client IP only to rate-limit anonymous performance samples, in memory (`services/api/src/api/v1/client_latency/ingest.py:109-128`). | §2 "Firebase Performance" and §3 "Google" name the SDK; neither mentions location. | **Drop Firebase Performance** (Leo). Story `deps1` removes the SDK. The label below is re-derived without it: **Coarse Location is not collected**. Search History and Performance Data stay, because other code collects them (§3.2). **Follow-up for pvpol1:** once `deps1` lands, policy v1.1 must drop its "Firebase Performance" bullet (§2) and the name in §3 "Google". Otherwise the policy describes collection the code no longer does (the ledger's rule: a sentence with no code path is deleted). |
| D2 | **Microphone and speech-recognition permission text with no feature behind it** | `app/ios/Runner/Info.plist` declared `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` ("hands-free voice input while cooking"). No code records audio or recognises speech, and the Voice Memo tile, which said "Record or import a voice recording", only picks a file (`audio_import_screen.dart:91-93`). | Not a policy claim: nothing is collected. | **Remove both permissions; keep the tile without "Record"** (Leo). **#168** removes the two keys and renames the tile **"Audio File" — "Import a recipe from an audio recording"**. Audio-file import still works. It proves that nothing requests either permission (Dart, every iOS target, and all plugin sources; `permission_handler_apple` compiles both out). `docs/APP_STORE_RELEASE.md` §3.4's ✅ is corrected in this PR. |
| D3 | **Video links and Apple 5.2.3** | From Link reads a video's title, description and captions **without downloading it** (`libraries/utils/utils/services/recipe_extractors/video_extractor.py:28-48`, `skip_download`). If they hold no recipe, the server **downloads the audio track** with yt-dlp to a temporary file, transcribes it, and deletes it (`audio_extractor.py:18-49`, `_cleanup_audio` in `finally` at `:184-185`). The recipe may show the video's thumbnail by its remote URL (`video_extractor.py`, `image_url = thumbnail_url`). | §3 "From a video link: the video's title, description and captions, or its audio." | **Keep the audio fallback. Leo accepted the risk knowingly (2026-12-17).** The risk, plainly: Apple 5.2.3 says apps may not "include the ability to save, convert, or download media from third-party sources (e.g. … YouTube …) without explicit authorization from those sources". Our server downloads a third-party video's audio track without such authorization, even though it is temporary and never reaches the user. App Review may reject the app on that ground. The review notes (§5.3, point 4) say exactly what happens so the reviewer is not misled. If Apple rejects: turn off `use_audio_fallback` for third-party links (an app change), then resubmit. |
| D4 | AI providers named on the consent screen | `ai_consent_screen.dart:228,242` names "OpenAI and Anthropic". Prod sets only the OpenAI key (ledger 3.3). | §3: "Today every AI feature uses OpenAI. The assistant and recipe suggestions can be switched to Anthropic." | Consistent: the consent covers both possible recipients. The label does not name providers. Noted only. |

**Judgment calls in the label** (recommendation first; the Apple definition
is quoted in §3.3):

| # | Question | Recommend | Why |
|---|---|---|---|
| J1 | Do friends and invited email addresses count as **Contacts**? | **Yes** | Apple: "a list of contacts in the user's phone, address book, **or social graph**". Palateful stores your friends and the email addresses you invite. Declaring it costs nothing; leaving it out can be called under-declaring. |
| J2 | Do per-screen performance samples count as **Product Interaction**? | **Yes** | Each sample records the screen it measured and is linked to your account (policy §2), and Crashlytics records "the screens and events just before" a crash. Apple's Product Interaction includes "app launches, taps … or other information about how the user interacts with the app". |
| J3 | Coarse Location (D1) | **Moot** | Leo dropped Firebase Performance (D1), so nothing collects location. |
| J4 | Age rating: does Palateful have "social media capabilities"? | **No** | Apple's definition: "redistribute, amplify, or interact with user-generated content through a social feed or similar discovery method". Palateful has no feed, likes, comments, follows or reshares. Discovery is recipe search. The 13+ override (§4) gives the same rating either way. |

---

## 1. App information and settings

| Field | Value | Notes |
|---|---|---|
| Name | `Palateful` | 9 / 30. Alternative if the name is taken: `Palateful: Recipe Keeper` (24 / 30). The App Store record's current name is NOT VERIFIED (release plan Q-A5). |
| Subtitle | `Share recipes, meals & pantry` | 29 / 30. **No pricing** (Apple 2.3.7; Leo: "free" in the description only). Alternative: `Recipe keeper & meal planner` (28 / 30). |
| Primary category | Food & Drink | |
| Secondary category | none | Optional. Lifestyle would fit. |
| Content rights | "Yes, it contains, shows, or accesses third-party content", and "Yes, I have the rights" | **Leo attests.** The app shows what people import from websites and videos (text, and a video's thumbnail by its remote URL), and public recipes other users post. Terms §3 tells users to import only content they may use, for their own cooking. This is a legal attestation; this file does not make it. |
| Age rating | Calculated **4+**, then **Override to Higher Age Rating → 13+** | §4 |
| Privacy Policy URL | `https://palateful.app/privacy` | Must serve v1.1 at submission (#158). |
| Privacy Choices URL | `https://palateful.app/delete-account` | Optional field. The page comes with #158 (`pvpol1`). Leave it blank if #158 is not live. |
| License Agreement | Apple's standard EULA | Palateful's own terms live at `/terms` and are linked in the description. Pasting them as a custom EULA is optional. |
| Price | Free (no price tier) | A setting, not copy. No in-app purchases. |
| Devices | iPhone only | `TARGETED_DEVICE_FAMILY = 1` (`ipadf1`, #148). No iPad screenshots. |
| Copyright | `2026 Leonid Belyi` | Apple's format: year and owner, no ©. Same operator as Terms §1 (an individual). |

## 2. Version information — paste-ready

Character counts come from `python3 -c "print(len(open(f).read()))"` on each
block's exact text. Re-count after any edit.

### 2.1 Promotional text (≤ 170) — 146 characters

```
Save recipes from links, videos, photos and PDFs. Plan meals and share recipe books, shopping lists and your pantry with the people you cook with.
```

### 2.2 Description (≤ 4000) — "free" appears here only

```
Palateful keeps your recipes, meal plans, pantry and shopping lists in one place, and shares them with the people you cook with.

SAVE RECIPES FROM ANYWHERE
• Paste a link to a recipe website, or to a TikTok, Instagram or YouTube video
• Take a photo of a cookbook page or a recipe card
• Import a PDF, a spreadsheet, an audio recording or a video file
• Share a recipe to Palateful from Safari or another app
• Or type it in yourself

COOK TOGETHER
• Share recipe books, shopping lists, pantries and calendars with family, roommates and friends
• Invite people by username, email or an invite link
• Get a notification when an import finishes, or when someone updates a book or list you share

PLAN AND SHOP
• Plan meals on a calendar you can share
• Add a meal's ingredients to your shopping list
• Keep track of what is in your pantry

FIND IT AGAIN
• Search your recipes, and public recipe books from other cooks
• Export your whole collection at any time

AI FEATURES, ONLY IF YOU SAY YES
Reading recipes from photos, videos and audio recordings, and smart search, use AI services from OpenAI. Palateful asks once before any of your content is sent, and you can change your answer at any time in Profile → AI features. If you say no, everything else still works: web pages with recipe data, pasted text, PDFs, spreadsheets and the recipes you type in.

SAFETY AND CONTROL
• Report or block another person from search, an invitation or a member list, and report a recipe
• Delete your account in the app: Profile → Delete account
• Your recipes are yours. We do not sell your data, and there are no ads.

Palateful is free to use.

Terms of Use: https://palateful.app/terms
Privacy Policy: https://palateful.app/privacy
Support: https://palateful.app/support
```

Count: 1,762 characters. Every line is checked in the claim table in §2.6.

### 2.3 Keywords (≤ 100) — 96 characters, no "free", no competitor names

```
recipe,recipes,meal plan,meal planner,pantry,grocery list,shopping list,cookbook,kitchen,cooking
```

### 2.4 URLs

| Field | Value |
|---|---|
| Support URL | `https://palateful.app/support` |
| Marketing URL | leave blank. `/` serves the web app's shell, not a landing page (release plan D6). |

### 2.5 What's New

Not shown for a first version. Leave it empty.

### 2.6 Claim check for the description

| Line | Code |
|---|---|
| Link, incl. TikTok, Instagram, YouTube | `app/lib/features/recipes/add_recipe/add_recipe_sheet.dart:82-87` ("Any URL — websites, TikTok, Instagram, YouTube"); `video_extractor.py` |
| Photo | `add_recipe_sheet.dart:93-98` (snap or upload) |
| PDF, spreadsheet, audio recording, video file | `add_recipe_sheet.dart` More Options: "PDF / Document", "Audio File" (#168; "Voice Memo" before it), "From Spreadsheet", "Video File" |
| Share from Safari or another app | `app/ios/PalatefulShare/` (share extension) |
| Share books, lists, pantries, calendars | policy §2 "What other people can see"; ledger 2.9-2.10 |
| Invite by username, email, invite link | `docs/BLOCK_AND_REPORT.md` (invitations "by id, username or email"; invite links) |
| Notifications | `Info.plist:74-75` purpose string; policy §2 "Notifications" |
| Meal's ingredients to shopping list | `app/lib/features/meals/meal_detail_screen.dart`, `meals/services/meal_service.dart` |
| Search public recipe books | ledger 2.12 (`search/unified_search.py`) |
| Export | Profile → Export Collection (`profile_screen.dart:779`; ledger 6.1) |
| AI: OpenAI, asks once, Profile → AI features, what keeps working | policy §3 "AI providers, only with your permission"; `ai_consent_settings_tile.dart:110` ("AI features") |
| Report / block surfaces | ugcrb2 (#164, `b6cafc5b`): search people and public recipes, received invitations, invite-link preview, book and calendar member lists; "Report recipe" in someone else's book (`recipe_detail_screen.dart`) |
| Delete account | #152 (ledger 7.1) — **must be in the build** |
| No selling, no ads | policy §3 last paragraph; ledger 3.20-3.21 |

**Removed from the pos-5 draft, and why:**

- "Free forever" in the subtitle, the promotional text and a keyword, and
  the competitor price line "$39.99–$59.99/yr". Reason: Apple 2.3.7 and
  Leo's decision.
- "Cook a recipe, your list updates" and "pantry-aware shopping". No code
  takes cooked ingredients out of the pantry or updates a list (grep for
  pantry deduction, 2026-12-17: nothing).
- "AI helper — search your collection, get substitution ideas, scale
  recipes". The assistant's only entry is admin-only ("AI Assistant
  (internal)", `profile_screen.dart:820-834`).
- "Invite … your kids". Terms §2 requires users to be 13 or older.
- "Unlimited …". It is not checked in code, and "free" claims stay in one
  line.

---

## 3. App Privacy — answer key

### 3.1 Tracking

**"Do you or your third-party partners use data for tracking purposes?" → No.**

There are no advertising or attribution SDKs (`app/pubspec.yaml`; ledger
3.21). Both privacy manifests set `NSPrivacyTracking` to false
(`app/ios/Runner/PrivacyInfo.xcprivacy`, `app/ios/PalatefulShare/PrivacyInfo.xcprivacy`).
There is no `NSUserTrackingUsageDescription`, and no data is sent to data
brokers. Policy §3: "We do not sell your data or share it with advertisers,
and the app contains no advertising SDKs."

### 3.2 Data types

Answer **"Yes, we collect data from this app"**, then tick exactly the rows
marked **Collect** below. For every collected type:

- **Linked to the user: Yes.** Every collected type can be tied to the
  account, through the account ID, the push token or Firebase's installation
  ID. Apple counts data as linked unless it is de-identified before
  collection.
- **Used for tracking: No.**
- **Purpose: App Functionality only.**

Apple's App Functionality covers "authenticate the user, enable features,
prevent fraud, implement security measures, ensure server up-time, minimize
app crashes, improve scalability and performance, or perform customer
support". Nothing is used for advertising, marketing or personalisation (§3.4
says what would change that).

"Ledger" = `docs/PRIVACY_POLICY_CLAIMS.md` on `feat/dev-pvpol1`, which cites
the code line for each row.

| Apple data type | Answer | What, and the code (ledger row) | Policy v1.1 |
|---|---|---|---|
| **Contact Info — Name** | **Collect** | Name from the sign-in token; display name and username you set (2.2, 2.4) | §2 "Your account" |
| **Contact Info — Email Address** | **Collect** | Email from the sign-in token (2.2); emails of people you invite (2.13); shown to shared-list, calendar and meal-event members (2.10) | §2 "Your account", "What other people can see" |
| Contact Info — Phone Number | No | No phone field. Every non-technical sign-in claim is kept in `auth0_profile` (2.2). Apple, Google and Auth0's own sign-in send no phone number unless a connection adds one. NOT VERIFIED against the live Auth0 tenant: if any user's `auth0_profile` holds `phone_number`, this row becomes Collect. | — |
| Contact Info — Physical Address | No | None collected | — |
| Contact Info — Other User Contact Info | No | None collected | — |
| Health & Fitness — Health, Fitness | No | No HealthKit, and no health fields in `libraries/utils/utils/models/` (grep "allerg", "dietary": 0). Dietary needs appear only in what you type to the assistant, which is admin-only (§2.6). | — |
| Financial Info (all three) | No | No payments | — |
| Location — Coarse Location | No | Firebase Performance, the only IP-to-location collector, is dropped (D1, `deps1`). The API reads a client IP only to rate-limit anonymous performance samples, in memory (`client_latency/ingest.py:109-128`). Google Fonts receives the IP when fonts download (policy §2 "Fonts"); we do not use it. **If `firebase_performance` is still in the submitted build, tick this row (Linked: Yes).** | — |
| Location — Precise Location | No | No location purpose string in `Info.plist`, and no location plugin is used. `permission_handler_apple` compiles a location strategy in, but without a purpose string it cannot ask (iospm1 manifest note). | — |
| Sensitive Info | No | None collected | — |
| **Contacts** | **Collect — J1** | Friends and friend requests (2.15); email addresses you invite (2.13) | §2 "Friends, blocks and reports", "What other people can see" |
| User Content — Emails or Text Messages | No | No messaging between users. Conversations with the AI assistant are declared under Other User Content. | — |
| **User Content — Photos or Videos** | **Collect** | Recipe photos (2.5); photos uploaded to have their text read, kept (2.8); images shared into Palateful, sent to OpenAI with consent (3.4); video files uploaded to import, kept 30 days (2.7) | §2 "What you create", "What you import"; §3 "Imports" |
| **User Content — Audio Data** | **Collect** | Audio files you import (the "Audio File" tile): uploaded, kept 30 days (2.7), sent to OpenAI for transcription with consent (3.4, `audio_extractor.py:74`); the soundtrack of video files you import (3.4). There is no recording in the app (#168). | §2 "What you import"; §3 "Imports" |
| User Content — Gameplay Content | No | — | — |
| **User Content — Customer Support** | **Collect** | Feedback from Profile → Send Feedback or shake, with app version, platform and screen (2.18); reports (2.17) | §2 "Feedback", "Friends, blocks and reports" |
| **User Content — Other User Content** | **Collect** | Recipes, notes, books, meal plans, calendars, pantry, lists, cooking history, favorites, timers (2.5); assistant conversations (3.12); report details (2.17) | §2 "What you create"; §3 "What we keep" |
| Browsing History | No | The app has no browser. Every web link opens in Safari (`launchUrl(... LaunchMode.externalApplication)`: `recipe_detail_screen.dart:1220-1222`, `import_activity_detail.dart:266`, `ai_consent_screen.dart:173`; no webview package). A link you import is content you submit, declared above. | — |
| **Search History** | **Collect** | Search text is part of the request address in our server logs, kept about 30 days with the sign-in details (2.26), and is sent to OpenAI for smart search with consent (3.6). Firebase Performance also recorded it (2.25) until `deps1` removes it. | §2 "Server logs"; §3 "Searching" |
| **Identifiers — User ID** | **Collect** | Palateful account ID and Auth0 identifier (2.2); account ID set in Crashlytics (`app/lib/main.dart:228` `setUserIdentifier`; 2.24) | §2 "Your account", "Crash reports" |
| **Identifiers — Device ID** | **Collect** | Push token stored with the account (2.19); Firebase installation identifier (3.17a, **3p**) | §2 "Notifications"; §3 "Google" |
| Purchases | No | No in-app purchases | — |
| **Usage Data — Product Interaction** | **Collect — J2** | Performance samples name the screen measured and are linked when signed in (2.21); Crashlytics keeps recent screens and events (2.24) | §2 "Performance samples", "Crash reports" |
| Usage Data — Advertising Data | No | No ads (3.21) | — |
| Usage Data — Other Usage Data | No | Nothing else is stored. The share extension posts events to `/v1/events` (`app/ios/PalatefulShare/Telemetry.swift`), but **no server route exists** (grep of `services/api/src`, 2026-12-17), so nothing is kept. See §3.4. | — |
| **Diagnostics — Crash Data** | **Collect** | Firebase Crashlytics (2.24) | §2 "Crash reports" |
| **Diagnostics — Performance Data** | **Collect** | App samples, MetricKit and JankStats (2.21); server timings, not linked (2.22). Firebase Performance (2.25) goes with `deps1`. | §2 "Performance samples", "Request timings" |
| **Diagnostics — Other Diagnostic Data** | **Collect** | Error records (2.23); server logs (2.26) | §2 "Error records", "Server logs" |
| Surroundings, Body | No | — | — |
| Other Data | No | Other sign-in claims (locale, verification flag) are covered above. | — |

Ticked: **14 data types** (13 if Leo declines J1 or J2, 12 if he declines both).

### 3.3 Apple's definitions behind the judgment calls

From [App privacy details](https://developer.apple.com/app-store/app-privacy-details/), read 2026-12-17:

- **Collect:** "transmitting data off the device in a way that allows you
  and/or your third-party partners to access it for a period longer than what
  is necessary to service the transmitted request in real time".
- **Contacts:** "a list of contacts in the user's phone, address book, or
  social graph".
- **Product Interaction:** "app launches, taps, clicks, scrolling information …
  or other information about how the user interacts with the app".
- **IP address:** "Declare the relevant data types based on how you use IP
  address, such as precise location, coarse location, device ID, or
  diagnostics".
- **Third parties:** data collected by "third-party SDKs … whose code you've
  added to your app" must be declared. Data collected by Apple's own services
  is not yours to declare.

### 3.4 What would change this label

Change the label in the same PR as any of these:

- a `/v1/events` route that stores the share extension's events → **Other
  Usage Data**;
- the suggestions job scheduled (policy §3 "Suggestions, when we run them";
  no scheduled job today, ledger 3.7) → add **Product Personalization** to
  Other User Content;
- Firebase Analytics or any analytics SDK → **Analytics** purpose, Usage Data;
- the assistant opened to everyone → no new type (conversations are already
  declared), but say so in the description;
- `firebase_performance` back, or any SDK that turns an IP into a location → **Coarse Location**;
- microphone or speech recognition back (recording built) → **Audio Data** from recordings, and the permission keys #168 removed;
- location, contacts-book access, or email sending.

---

## 4. Age rating — answer key

Apple's questionnaire as published in
[Age ratings values and definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/)
and [Set an app age rating](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating/)
(read 2026-12-17). The exact wording in App Store Connect is NOT VERIFIED.
Answer each item by its descriptor name.

| Section | Item | Answer | Why |
|---|---|---|---|
| In-App Controls | Parental Controls | No | None |
| | Age Assurance | No | No age check. Terms §2 states the 13+ minimum. |
| Capabilities | Unrestricted Web Access (16+) | **No** | No in-app browser. Links open in Safari (§3.2 Browsing History row). |
| | User-Generated Content | **Yes** | Recipes, photos and recipe books that people create. Public books can be found by any signed-in user (ledger 2.12). |
| | Social Media (13+) | **No (J4)** | No feed. Discovery is recipe search. |
| | Messaging and Chat | No | No chat or messaging between users. Apple's definition includes "public posting", and a public recipe book is already covered by User-Generated Content. If Leo prefers to tick it, the rating is still 4+. |
| | Shared Location | No | — |
| | Advertising | No | — |
| Mature Themes | Profanity or Crude Humor | None | — |
| | Horror/Fear Themes | None | — |
| | Alcohol, Tobacco, or Drug Use or References | None | Palateful ships no recipes of its own; a new account gets an empty book. Users' recipes may list wine or beer. That is user-generated content, already declared. "Infrequent" would give 13+, the same result as the override. |
| | Dating and Relationships | None | — |
| Medical or Wellness | Health or Wellness Topics | No | — |
| | Medical or Treatment Information | None | — |
| Sexuality or Nudity | all | None | — |
| Violence | all, incl. Guns or Other Weapons | None | — |
| Chance-Based Activities | all | None / No | — |
| Age Categories and Override | **Override to Higher Age Rating → 13+** | Required | Apple: "If your app has a EULA with minimum age requirements that exceed the rating that Apple calculated, you must override to a rating that adheres to the requirements." Terms §2: "You must be at least 13". Privacy §5: "designated Teen (13+)". |
| | Made for Kids | No | — |
| | Age Suitability URL | `https://palateful.app/terms` (optional) | — |

**Expected result: calculated 4+, shown as 13+ after the override. Leo
confirms the calculated value in the form.** No AI-specific question appears in
Apple's published list; Apple's AI-related descriptor is about romantic or
sexual companions, which do not apply. If the live form asks about AI, answer
from §5.3 point 1.

---

## 5. App Review information

### 5.1 Fields

| Field | Value |
|---|---|
| Sign-in required | Yes |
| User name | `[DEMO ACCOUNT EMAIL — Leo creates it]` |
| Password | `[DEMO ACCOUNT PASSWORD — Leo creates it]` |
| Contact first / last name | `[Leo]` |
| Contact phone | `[Leo]` |
| Contact email | `[Leo]` (seen by Apple only) |
| Attachment | none |

The reviewer signs in through **"Other sign-in options"** (Auth0's sign-in
page, `app/lib/features/auth/login_screen.dart:281`) with email and password.
NOT VERIFIED: that the Auth0 tenant has email-and-password sign-up enabled.
Leo finds out when he creates the account.

### 5.2 Seed the demo accounts (Leo, in prod)

The reviewer tests Report and Block, so they need a second person to act on.
Create two accounts:

1. **Demo account** (the credentials above). Seed it with a few recipes, a
   planned week, and a shared book (`MANUAL.md` item; the same content as the
   `asshot` screenshots). Give it a username. **Leave the AI question
   unanswered**, so the reviewer sees the consent screen at first launch.
   The app shows it while the server reports `needs_prompt`
   (`app/lib/core/router/app_router.dart:188,238`), and only a tap on
   "Allow AI features" or "Not now" records an answer. So seed it without AI:
   type the recipes, or import them from web pages with recipe data or from
   pasted text. When the consent screen appears, close the app without
   answering. If the account ends up with an answer anyway, change the first
   sentence of note 1 to "Profile → AI features shows the consent screen and
   the current answer."
2. **Second account**, `[SECOND ACCOUNT DISPLAY NAME]` /
   `[SECOND ACCOUNT USERNAME]`. It needs:
   - its own book `[SHARED BOOK NAME]` with one recipe it wrote, shared with
     the demo account;
   - one **public** recipe book, so it appears in search;
   - one **pending invitation** to the demo account, to a recipe book or
     calendar.

### 5.3 Notes — paste-ready (≤ 4000)

```
Palateful is a recipe and meal-planning app for households. Sign-in is required. On the first screen tap "Other sign-in options" and use the demo account above. A second account, [SECOND ACCOUNT DISPLAY NAME] (username [SECOND ACCOUNT USERNAME]), is set up so you can test features that involve another person.

1. AI consent (5.1.2(i))
On first launch the demo account is asked once whether Palateful may send content to AI services (OpenAI and Anthropic). "Allow AI features" turns them on; "Not now" leaves them off and everything else keeps working. Change the answer at any time in Profile → AI features. With AI off, an AI import (From Photo or Audio File) explains why it is off and links to that setting; smart search falls back to ordinary search.

2. Block and report (1.2)
- Home → the "Search recipes..." bar: search for [SECOND ACCOUNT USERNAME]. People and public recipes in the results have a ⋮ menu with Report and Block.
- Profile → Invitations: the pending invitation from [SECOND ACCOUNT DISPLAY NAME] has ⋮ with Report and Block.
- Open the shared book [SHARED BOOK NAME] → Members: ⋮ on a member. Calendar members work the same way.
- In that book, open the recipe [SECOND ACCOUNT DISPLAY NAME] wrote → ⋮ → Report recipe.
Blocked people are listed in Profile → Blocked users, where they can be unblocked. Each report reaches us as a push notification and in our admin inbox. Our Terms of Use (https://palateful.app/terms) commit us to review every report within 24 hours.

3. Account deletion (5.1.1(v))
Profile tab → Account → Delete account (below Logout). The screen lists what will be deleted. Type DELETE and tap "Delete my account". Deletion is immediate and cannot be undone, and the same sign-in is refused for an hour afterwards. Please delete the demo account last, or test deletion with a new account made with Sign in with Apple. People who cannot use the app can follow https://palateful.app/delete-account.

4. Importing from video links (5.2.3)
From Link accepts recipe websites and links to TikTok, Instagram and YouTube videos. Palateful reads the video's title, description and captions to write the recipe. If they hold no recipe, our server fetches the audio track, transcribes it, and deletes the audio straight away. The app never downloads, saves, plays or offers the video or its audio; the recipe links back to the original video and may show its thumbnail.

5. Permissions
Camera and photo library: importing recipe photos. Notifications: when an import finishes, and when someone updates a book or list you share. Motion: shake to send feedback.

The app has no in-app purchases, subscriptions or ads, and it is for iPhone only.
```

Count: 2,676 characters with the placeholders as written. Real names leave
more than 1,300 to spare. Point 5 lists no microphone or speech recognition,
because #168 removes both permissions (D2). Point 4 is Leo's D3 decision: keep
it word for word.

---

## 6. Export compliance and other questions

| Question | Answer | Where |
|---|---|---|
| Encryption | Answered in the binary: `ITSAppUsesNonExemptEncryption = false` (`app/ios/Runner/Info.plist:5-6`). HTTPS only, so no question per build. | release plan §3.4 |
| Content rights | §1 (Leo attests) | — |
| Advertising identifier (IDFA) | Not used | §3.1 |
| Sign in with Apple | Offered alongside Google (4.8) | `login_screen.dart:256-266` |
| EU Digital Services Act trader status | Leo declares it as an **individual** (Terms §1), under the same name as the copyright line | `MANUAL.md` "Declare EU Digital Services Act trader status" |

## 7. Screenshots — slots (empty; story `asshot`)

iPhone only. Sizes, per `asshot`: **1320×2868** (6.9") and **1206×2622**
(6.3"), PNG, no alpha. No captions with pricing. Files go under
`app/ios/store-assets/screenshots/`.

| Slot | Scene (from pos-5 §C, corrected) | Caption | File |
|---|---|---|---|
| 1 | Recipe list with several recipes | `[asshot]` — not "Free forever — unlimited." | _empty_ |
| 2 | Recipe detail, a photogenic recipe | `[asshot]` — no "for free" | _empty_ |
| 3 | Meals calendar with a planned week | `[asshot]` | _empty_ |
| 4 | Pantry or shopping list | `[asshot]` — **not** "Cook → pantry updates → list rebuilds": no code does that (§2.6) | _empty_ |
| 5 | A shared book's members, or the AI consent screen | `[asshot]` — replaces "Free forever. Founder-funded." | _empty_ |

---

## 8. Checklist — each label row against the policy

Tick each before submitting. If a box cannot be ticked, the label and the
policy disagree. Fix one, never the form alone.

- [ ] Name, Email Address → policy v1.1 §2 "Your account"
- [ ] Contacts → §2 "Friends, blocks and reports", "What other people can see"
- [ ] Photos or Videos → §2 "What you create", "What you import"; §3 "Imports"
- [ ] Audio Data → §2 "What you import"; §3 "Imports"
- [ ] Customer Support → §2 "Feedback", "Friends, blocks and reports"
- [ ] Other User Content → §2 "What you create"; §3 "What we keep"
- [ ] Search History → §2 "Server logs"; §3 "Searching"
- [ ] User ID → §2 "Your account", "Crash reports"
- [ ] Device ID → §2 "Notifications"; §3 "Google"
- [ ] Product Interaction → §2 "Performance samples", "Crash reports"
- [ ] Crash Data → §2 "Crash reports"
- [ ] Performance Data → §2 "Performance samples", "Request timings"
- [ ] Other Diagnostic Data → §2 "Error records", "Server logs"
- [ ] Linked to you, all rows → §2 says each is stored with the account
- [ ] Tracking: No → §3 "We do not sell your data or share it with advertisers"
- [ ] Not collected (phone, address, health, financial, coarse and precise
      location, sensitive, messages, browsing, purchases, advertising, other
      usage) → the policy names none of them
- [ ] The build has no `firebase_performance` (`deps1`), and policy v1.1 no
      longer mentions Firebase Performance (pvpol1's follow-up, D1)
- [ ] The build has no microphone or speech-recognition keys, and the tile
      reads "Audio File" (#168)
- [ ] Policy v1.1 is live at `https://palateful.app/privacy` (#158 merged and
      deployed)
- [ ] Age rating 13+ → Terms §2, privacy §5
