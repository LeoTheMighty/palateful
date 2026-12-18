#!/bin/sh
# uiscn1 — host-run tests for app/ios/Runner/LifecycleWiring.swift.
#
# LifecycleWiring pins which launch hook does what under the UIScene
# lifecycle (plugins + both app-level channels at implicit-engine init; the
# APNs self-heal on scene activation). It imports only Foundation, so it
# compiles for the host with plain swiftc and
# app/ios/RunnerHostTests/LifecycleWiringTests.swift drives it with a
# recording platform — including a negative control that runs the
# pre-uiscn1 shape against the same scene-lifecycle facts and asserts both
# channels come out dead.
#
# Runs where swiftc exists (macOS: Xcode Cloud via ci_post_clone.sh, and
# locally). Skipped elsewhere, loudly. The GitHub lint job runs the static
# half instead: tools/ios-uiscene-check.py.
set -e
REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC="$REPO_ROOT/app/ios/Runner"
TESTS="$REPO_ROOT/app/ios/RunnerHostTests"
if [ "$(uname)" != "Darwin" ] || ! command -v xcrun >/dev/null 2>&1; then
  echo "--- lifecycle-wiring-tests: skipped (needs macOS + Xcode CLI tools) ---"
  exit 0
fi
BUILD_DIR=$(mktemp -d)
trap 'rm -rf "$BUILD_DIR"' EXIT
echo "--- lifecycle-wiring-tests: building ---"
xcrun swiftc -o "$BUILD_DIR/LifecycleWiringTests" \
  "$SRC/LifecycleWiring.swift" \
  "$TESTS/LifecycleWiringTests.swift"
echo "--- lifecycle-wiring-tests: running ---"
"$BUILD_DIR/LifecycleWiringTests"
