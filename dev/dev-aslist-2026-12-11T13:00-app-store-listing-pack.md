---
hash: aslist
type: dev
created: 2026-12-11T13:00:00-07:00
title: App Store listing, privacy-label and review-notes pack
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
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
