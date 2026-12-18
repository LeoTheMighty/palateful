---
hash: pvnote1
type: dev
created: 2026-12-11T21:00:00-07:00
title: The app tells people when the privacy policy changes materially
from: dev/dev-pvpol1-2026-12-11T13:00-privacy-policy-v1-1.md
status: ready
owner: null
branch: feat/dev-pvnote1
---

## Goal

Privacy policy v1.1 §9 (PR #158) promises: "When we make a material change
— collecting a new kind of data, sharing it with a new company, or using it
in a new way — the app tells you the next time you open it, with a link to
this page." Leo chose an in-app notice over email on 2026-12-11. Palateful's
servers cannot send email (no sending code anywhere;
`docs/PRIVACY_POLICY_CLAIMS.md` row 2.14). Nothing in the app does this
today. This story builds it, and v1.1 itself is its first use: people on
v1.0 who update the app see it once.

## Acceptance criteria

- [ ] One policy version the app knows about (for example
      `kPrivacyPolicyVersion = '1.1'`), and a CI check that it equals the
      `Version X.Y` on `app/web/privacy.html`. A check that cannot fail is
      not one: ship its negative control.
- [ ] A signed-in user who has not yet been told about the current version
      sees, once, a non-blocking notice: "We updated our Privacy Policy",
      the "What changed in X.Y" points in one or two lines, and a link that
      opens `https://palateful.app/privacy`. Dismissing it, or opening the
      link, records that they were told.
- [ ] Where "told" is recorded is decided and written down. Recommended:
      server-side on the user (e.g. `privacy_policy_version_notified`), so
      it holds across devices and is evidence of notice; a device-only flag
      is the fallback. A brand-new account is recorded as told about the
      current version at creation, without the notice.
- [ ] It does not stack with the AI-consent prompt (aicns2,
      `resolveAuthRedirect`): if both are due, consent goes first and the
      notice shows after it.
- [ ] Widget tests: shown once per version; not shown to a new account;
      shown again after a version bump; the link target. If server-side, API
      tests at the 100% coverage pin.
- [ ] `docs/PRIVACY_POLICY_CLAIMS.md` row for §9 moves from **promise** to
      **code**, citing this.

## Technical notes

- A UI change. It reaches nobody until a mobile release carries it, so
  `iship1` must include it (CLAUDE.md "A UI change is not shipped until it
  is on a phone"). Pvpol1's v1.1 must not go live before the release that
  ships this, or §9 is untrue on day one.
- Web gets the same notice; it costs nothing extra there.
- Rebase warning: `app_router.dart` is shared with aicns2 and shake-to-report.

## Status log

- 2026-12-11T21:00 — filed by pvpol1 from Leo's §9 decision ("In-app notice", AskUserQuestion 2026-12-11).
