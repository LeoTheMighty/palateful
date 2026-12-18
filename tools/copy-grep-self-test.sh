#!/usr/bin/env bash
# cgkey1 — proof suite for tools/copy-grep-guard.sh.
#
# Runs the guard's exact bytes against throwaway repo trees: the guard
# finds its root from its own path, so copying it into a scratch tree is
# enough — no env seam in the guard that a stray variable could point
# elsewhere (same shape as tools/silent-catch-self-test.sh).
#
# What is proved, each case against its own tree:
#   - a forbidden line with no entry is red, as before;
#   - an entry that matches no line is red (before cgkey1 it passed);
#   - an entry that matches two lines is red;
#   - an entry whose one line carries no forbidden token is red;
#   - inserting lines above an allowed line changes nothing (the reason
#     for keying by content);
#   - an entry is per file: the same text in a second file is not covered;
#   - the old `path:lineno:rationale` row is a tooling error, so a
#     half-migrated allowlist cannot pass by accident;
#   - a colon in the path or the rationale is fine;
#   - the three patterns still bite, and `Profile`/`Provider` still don't.
# Then the real guard runs against this checkout, so the live allowlist is
# proved to name one flagged line per entry on every PR.
#
# Exit codes:
#   0 — every expectation held.
#   1 — an expectation failed (each one printed).
#   2 — the guard is missing.

set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GUARD="$ROOT/tools/copy-grep-guard.sh"
if [ ! -f "$GUARD" ]; then
  echo "copy-grep-self-test: guard $GUARD missing." >&2
  exit 2
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failures=0
cases=0

# --- harness -----------------------------------------------------------

make_repo() {
  # make_repo <name> — a tree the guard scans: tools/ + app/lib/features/x/.
  # Prints the tree's path.
  local r="$TMP/$1"
  mkdir -p "$r/tools" "$r/app/lib/features/x"
  cp "$GUARD" "$r/tools/copy-grep-guard.sh"
  printf '# fixture allowlist\n' > "$r/tools/copy-grep-allowlist.txt"
  printf '%s\n' "$r"
}

allow() {
  # allow <repo> <row> — append one allowlist row.
  printf '%s\n' "$2" >> "$1/tools/copy-grep-allowlist.txt"
}

negation_dart() {
  # negation_dart <path> — a Dart file whose line 3 is an approved negation.
  cat > "$1" <<'DART'
// fixture: the canonical reassurance line
class Negation {
  static const line = 'Free forever. No premium tier, ever.';
}
DART
}

run_guard() {
  # run_guard <repo> — sets RC and OUT (stdout+stderr).
  set +e
  OUT="$(bash "$1/tools/copy-grep-guard.sh" 2>&1)"
  RC=$?
  set -e
}

expect_guard() {
  # expect_guard <label> <repo> <expected-rc> [needle ...]
  # Every needle must appear in the guard's output.
  local label="$1" repo="$2" want_rc="$3"
  shift 3
  cases=$((cases + 1))
  run_guard "$repo"
  local problems=""
  if [ "$RC" -ne "$want_rc" ]; then
    problems="${problems}      exit $RC, expected $want_rc"$'\n'
  fi
  local needle
  for needle in "$@"; do
    case "$OUT" in
      *"$needle"*) ;;
      *) problems="${problems}      output lacks: $needle"$'\n' ;;
    esac
  done
  if [ -z "$problems" ]; then
    echo "[ok] $label (exit $RC)"
  else
    failures=$((failures + 1))
    echo "[FAIL] $label"
    printf '%s' "$problems"
    printf '%s\n' "$OUT" | sed 's/^/      guard: /'
  fi
}

expect_not_in_output() {
  # expect_not_in_output <label> <needle> — after a run_guard/expect_guard.
  cases=$((cases + 1))
  case "$OUT" in
    *"$2"*) failures=$((failures + 1)); echo "[FAIL] $1: output names $2" ;;
    *) echo "[ok] $1" ;;
  esac
}

ENTRY='app/lib/features/x/negation.dart:"No premium tier, ever.":fixture — negation'

# --- control -------------------------------------------------------------

R="$(make_repo control)"
negation_dart "$R/app/lib/features/x/negation.dart"
allow "$R" "$ENTRY"
expect_guard "control: an allowed negation line passes" "$R" 0 \
  "copy-grep-guard: OK" "1 allowlist entry, each naming one flagged line"

# --- the guard still bites ---------------------------------------------

R="$(make_repo unlisted)"
negation_dart "$R/app/lib/features/x/negation.dart"
expect_guard "a forbidden line with no entry is red" "$R" 1 \
  "1 paywall-language violation" "app/lib/features/x/negation.dart:3: premium|paywall"

R="$(make_repo patterns)"
cat > "$R/app/lib/features/x/patterns.dart" <<'DART'
// fixture: every pattern, plus the words that must NOT trip \bPro\b
class Patterns {
  static const a = 'Upgrade to Palateful Pro today';
  static const b = 'v1 — Palateful is free, no in-app purchases';
  static const c = 'Profile, Provider, Process, PRO_MODE';
}
DART
expect_guard "the Pro and v1-purchases patterns still bite" "$R" 1 \
  "2 paywall-language violation" \
  "app/lib/features/x/patterns.dart:3: \\bPro\\b" \
  "app/lib/features/x/patterns.dart:4: v1.*purchases"
expect_not_in_output "Profile/Provider/Process/PRO_MODE do not trip \\bPro\\b" \
  "patterns.dart:5"

# --- stale entries are red (the cgkey1 point) ----------------------------

R="$(make_repo zero)"
negation_dart "$R/app/lib/features/x/negation.dart"
allow "$R" 'app/lib/features/x/negation.dart:"Unlock the premium tier":fixture — text that is not in the file'
expect_guard "an entry that matches no line is red" "$R" 1 \
  "1 stale allowlist entry" \
  'app/lib/features/x/negation.dart:"Unlock the premium tier" — matches no line'

R="$(make_repo two)"
cat > "$R/app/lib/features/x/twice.dart" <<'DART'
class Twice {
  static const title = 'No premium tier here';
  static const subtitle = 'No premium tier anywhere';
}
DART
allow "$R" 'app/lib/features/x/twice.dart:"No premium tier":fixture — ambiguous on purpose'
expect_guard "an entry that matches two lines is red" "$R" 1 \
  "1 stale allowlist entry" \
  'app/lib/features/x/twice.dart:"No premium tier" — matches 2 lines of app/lib/features/x/twice.dart (2, 3)'
expect_not_in_output "an ambiguous entry allows neither line" "copy-grep-guard: OK"

R="$(make_repo notoken)"
negation_dart "$R/app/lib/features/x/negation.dart"
allow "$R" "$ENTRY"
allow "$R" 'app/lib/features/x/negation.dart:"class Negation {":fixture — a line with nothing forbidden on it'
expect_guard "an entry whose one line has no forbidden token is red, even beside a valid entry" "$R" 1 \
  "1 stale allowlist entry" \
  'app/lib/features/x/negation.dart:"class Negation {" — names app/lib/features/x/negation.dart:2, which has no forbidden token'
expect_not_in_output "the valid entry beside it is not reported" '"No premium tier, ever." —'

R="$(make_repo gone)"
negation_dart "$R/app/lib/features/x/negation.dart"
allow "$R" "$ENTRY"
allow "$R" 'app/lib/features/x/gone.dart:"No premium tier":fixture — the file was deleted'
expect_guard "an entry for a missing file is red" "$R" 1 \
  '"No premium tier" — file not found'

R="$(make_repo unscanned)"
negation_dart "$R/app/lib/features/x/negation.dart"
allow "$R" "$ENTRY"
mkdir -p "$R/docs"
printf 'Competitors charge for a premium tier.\n' > "$R/docs/notes.md"
allow "$R" 'docs/notes.md:"premium tier":fixture — a file the guard never reads'
expect_guard "an entry for a file the guard does not scan is red" "$R" 1 \
  "docs/notes.md is not a surface this guard scans"

# --- the reason for keying by content -----------------------------------

R="$(make_repo inserted)"
negation_dart "$R/app/lib/features/x/negation.dart"
allow "$R" "$ENTRY"
{ i=1; while [ "$i" -le 25 ]; do printf '// inserted line %s\n' "$i"; i=$((i + 1)); done
  cat "$R/app/lib/features/x/negation.dart"; } > "$R/app/lib/features/x/negation.dart.new"
mv "$R/app/lib/features/x/negation.dart.new" "$R/app/lib/features/x/negation.dart"
expect_guard "inserting 25 lines above the allowed line changes nothing (line 3 → 28)" "$R" 0 \
  "copy-grep-guard: OK"

R="$(make_repo perfile)"
negation_dart "$R/app/lib/features/x/negation.dart"
negation_dart "$R/app/lib/features/x/copy_of_negation.dart"
allow "$R" "$ENTRY"
expect_guard "an entry is per file: the same text in a second file is not covered" "$R" 1 \
  "1 paywall-language violation" "app/lib/features/x/copy_of_negation.dart:3: premium|paywall"
expect_not_in_output "the allowed file is not reported" "x/negation.dart:3"

R="$(make_repo colons)"
mkdir -p "$R/app/lib/features/x/T18:00"
negation_dart "$R/app/lib/features/x/T18:00/odd.dart"
allow "$R" 'app/lib/features/x/T18:00/odd.dart:"No premium tier, ever.":see ci.yml:748 — colons and "quotes" in the rationale are fine'
expect_guard "a colon in the path and colons/quotes in the rationale are honoured" "$R" 0 \
  "copy-grep-guard: OK"

# --- malformed rows are tooling errors, not passes -----------------------

R="$(make_repo oldformat)"
negation_dart "$R/app/lib/features/x/negation.dart"
allow "$R" 'app/lib/features/x/negation.dart:3:fixture — the pre-cgkey1 line-number row'
expect_guard "the old path:lineno:rationale row is a tooling error" "$R" 2 \
  "malformed row" "line numbers are no longer accepted"

R="$(make_repo norationale)"
negation_dart "$R/app/lib/features/x/negation.dart"
allow "$R" 'app/lib/features/x/negation.dart:"No premium tier, ever.":'
expect_guard "an empty rationale is a tooling error" "$R" 2 "empty rationale"

R="$(make_repo innerquote)"
negation_dart "$R/app/lib/features/x/negation.dart"
allow "$R" 'app/lib/features/x/negation.dart:"says "premium" here":fixture'
expect_guard "a double quote inside the substring is a tooling error" "$R" 2 \
  "a double quote inside the substring is not supported"

R="$(make_repo noallowlist)"
negation_dart "$R/app/lib/features/x/negation.dart"
rm "$R/tools/copy-grep-allowlist.txt"
expect_guard "a missing allowlist is a tooling error" "$R" 2 "not found"

# --- the live allowlist ---------------------------------------------------

cases=$((cases + 1))
set +e
LIVE="$(bash "$GUARD" 2>&1)"
LIVE_RC=$?
set -e
if [ "$LIVE_RC" -eq 0 ]; then
  echo "[ok] the real guard on this checkout: $LIVE"
else
  failures=$((failures + 1))
  echo "[FAIL] the real guard on this checkout (exit $LIVE_RC)"
  printf '%s\n' "$LIVE" | sed 's/^/      guard: /'
fi

if [ "$failures" -eq 0 ]; then
  echo "copy-grep-self-test: OK ($cases/$cases cases)"
  exit 0
fi
echo "copy-grep-self-test: FAIL ($failures of $cases cases)" >&2
exit 1
