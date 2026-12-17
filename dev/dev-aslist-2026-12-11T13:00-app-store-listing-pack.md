---
hash: aslist
type: dev
created: 2026-12-11T13:00:00-07:00
title: App Store listing, privacy-label and review-notes pack
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: in-progress
owner: claude-session_01Dd56uA6vbu4mnPn9S46WDC
branch: feat/dev-aslist
---

## Goal

Leo fills App Store Connect by hand. Give him one file,
`docs/APP_STORE_LISTING.md`, where every field is paste-ready and every
answer is traceable to code, so the console session takes one sitting and
nothing contradicts the privacy policy.

## Acceptance criteria

- [ ] **Metadata** (character counts stated):
      - name (≤ 30);
      - subtitle (≤ 30) **with no pricing**;
      - promotional text (≤ 170);
      - description (≤ 4000). "Free" may appear here only.
      Drop the competitor-price line ("$39.99–$59.99/yr") from the pos-5
      draft. Keywords (≤ 100) without `free`. Category Food & Drink. Support
      URL `/support`, privacy URL `/privacy`. Copyright line. Start from
      `_bmad-output/implementation-artifacts/pos-5-app-store-and-play-console-listing-assets.md` §A.
- [ ] **App Privacy label answer key.** For every data type: collected?
      linked to the user? used for tracking (always No)? purposes? Each row
      is tied to a code path and to the matching `privacy.html` v1.1
      sentence (`pvpol1`). Start from `docs/APP_STORE_RELEASE.md` §3.4.
- [ ] **Age-rating answer key** for the current Apple questionnaire,
      including the 2025–2026 questions (user-generated content, messaging,
      AI). Note the expected result and leave it for Leo to confirm.
- [ ] **Review notes** (≤ 4000): demo account placeholder (Leo creates the
      account; `MANUAL.md`); where account deletion is; what the AI consent
      screen does; that video import **extracts a recipe from a link and
      never saves or offers the media** (Apple 5.2.3); and that Report and
      Block exist and where.
- [ ] **Export compliance:** `ITSAppUsesNonExemptEncryption = false`
      (`app/ios/Runner/Info.plist:5`) — no per-build question. Content rights
      answer for imported recipes.
- [ ] Nothing in the file contradicts `privacy.html` v1.1. A short checklist
      at the end of the file maps each label row to a policy section.

## Blocked-by

`pvpol1` (label must match the policy), `stweb1` (URLs must be real).

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` D4, D5, §3.4;
  Leo chose "free in the description only".
- 2026-12-17 — claimed by session 01Dd56uA6vbu4mnPn9S46WDC (orchestrator
  dispatch). No claim commit on `main`: `devx devx-helper claim` pushes to
  `origin/main`, and every push there deploys. The claim rides in this PR.
  Branch `feat/dev-aslist` off `main` `b6cafc5b`.
- phase 2: spec ACs direct; 6 ACs; workstream=none; red-artifacts=none.
  The label was checked against policy v1.1 on `feat/dev-pvpol1` `a38f717b`
  (not merged) and its claims ledger, and the code on `main` `b6cafc5b`.
- phase 3: `docs/APP_STORE_LISTING.md`. Character counts were measured with
  a script, not by hand. Removed pos-5 claims that no code supports: the
  pantry-aware list, the AI helper (admin-only), "invite your kids", every
  price. Found 3 policy-vs-code disagreements and left them for Leo
  (D1 Firebase Performance IP / coarse location, D2 microphone and
  speech-recognition purpose strings with no feature, D3 the 5.2.3
  audio-track fetch), plus 4 judgment calls (J1–J4). The age rating has to
  be overridden to 13+ because Terms §2 sets 13 as the minimum.
- phase 4: 1-agent single-pass adversarial review; 4 findings (2 HIGH, 1 MED,
  1 LOW); ALL fixed in place. (1) The review notes sent the reviewer to a
  "Search tab" that does not exist; the tabs are Home, Cart, Activity,
  Calendar and Profile, and search is the Home bar. (2) The stated character
  and row counts were off (147/1,770/2,894/17 against measured
  146/1,751/2,676/15). (3) Seeding the demo account through AI imports would
  have recorded a consent answer and hidden the first-launch screen the
  notes describe. (4) "Reaches us at once" overclaimed an async push.
  Re-review clean.
- phase 5: `tools/stale-pointer-check.py` OK; `tools/copy-grep-guard.sh` OK
  (`docs/` is not in its scope, so the pricing rule was checked by script:
  "free" appears only in the description block); every cited file exists at
  `b6cafc5b`.
- phase 7: PR https://github.com/LeoTheMighty/palateful/pull/166 against
  `main`, held (do not merge; Leo or the coordinator merges). The DEV.md row
  is flipped in this PR only.
- 2026-12-17 — Leo's decisions (relayed by the orchestrator; the Voice Memo
  tile choice answered by Leo in the stweb1/aslist tab):
  - D1: drop Firebase Performance (story deps1). Label re-derived: Coarse
    Location is not collected. The only other IP read is the in-memory
    rate limit in `client_latency/ingest.py:109-128`. Search History and
    Performance Data stay, from other code. 14 types collected. Follow-up
    for pvpol1: remove the policy's Firebase Performance sentences.
  - D2: remove the microphone and speech permissions and keep the tile
    without "Record": #168 (renamed "Audio File"; the iOS release build has
    no mic or speech API in any of its 47 binaries).
    `docs/APP_STORE_RELEASE.md` §3.4 ✅ corrected.
  - D3: keep the yt-dlp audio fallback. The 5.2.3 risk is recorded in §0;
    the review note is unchanged.
  Counts re-measured: description 1,762; notes 2,676.
