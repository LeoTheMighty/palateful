---
hash: shgen1
type: debug
created: 2026-12-11T15:10:00-07:00
title: "add_share_extension.rb has drifted from the pbxproj: a re-run downgrades PalatefulShare to iOS 14.0 and omits FailureNotifier.swift"
from: dev/dev-iospm1-2026-12-11T13:00-ios-privacy-manifests.md
spawned: []
status: ready
owner: null
branch: null
---

## Goal

Running `ruby app/ios/scripts/add_share_extension.rb` against the current
`app/ios/Runner.xcodeproj` is a no-op (byte-identical pbxproj modulo
xcodeproj's own reserialisation), as its header promises ("idempotent").

## Observed (2026-12-11, iospm1 phase 4)

Run on a scratch copy of the hand-edited project, the generator wrote two
things the pbxproj does not have:

1. `IPHONEOS_DEPLOYMENT_TARGET = 14.0` on all three `PalatefulShare`
   configurations. The pbxproj has `15.0` (iosdt1 raised the whole project
   and the Podfile `platform :ios, '15.0'` floor on 2026-09-20; the
   generator's `DEPLOYMENT_TARGET = "14.0"` constant was not updated). A
   re-run would put the extension below the pod floor and reintroduce the
   81-error `pod install` failure iosdt1 fixed.
2. `SOURCE_FILES` lacks `FailureNotifier.swift`, which the pbxproj compiles
   into the target (`1F41A00000000000000000B1`). Harmless on the existing
   project (the script only adds), but a fresh wiring would not compile it.

ipadf1 fixed the same class of drift for `TARGETED_DEVICE_FAMILY` (PR #148)
and iospm1 kept the generator in step for `PrivacyInfo.xcprivacy`; these two
were noticed there and deliberately not fixed in that pbxproj-owning PR.

## Acceptance criteria

- [ ] `DEPLOYMENT_TARGET` in the generator reads `15.0`, with a comment
      pointing at the Podfile floor it must match.
- [ ] `FailureNotifier.swift` is in `SOURCE_FILES`.
- [ ] Proof: run the generator on a scratch copy of the current project
      (see iospm1's status log for the recipe) and diff; only xcodeproj
      reordering remains.

## Status log
- 2026-12-11T15:10 — filed from iospm1 phase 4 (noticed, not fixed: scope).
