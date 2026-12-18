#!/usr/bin/env bash
# pos-6a — CI guard against paywall language in user-facing copy.
# cgkey1 — allowlist keyed by content, and stale entries fail.
#
# Rationale: Palateful is committed to "free forever" — no premium tier,
# no paywall, no in-app purchases. This guard catches accidental
# regressions when a future story (human-or-agent-authored) introduces
# paywall-shaped vocabulary in a user-visible surface.
#
# We scan user-facing surfaces only. The forbidden-strings list is
# deliberately narrow: false positives in technical contexts (e.g. a
# Dart `subscription` to a Stream, or `upgrade` referring to a Flutter
# SDK upgrade in a comment) would force the allowlist to bloat past
# usefulness, so we limit the regex to words that almost-always mean
# paywall in copy.
#
# Patterns:
#   - \b(premium|paywall)\b   — case-insensitive. Almost never used
#     outside paywall context in copy or markup.
#   - \bPro\b                 — case-sensitive, standalone. Catches
#     "Pro plan", "Recime Pro", "Pro Tier"; ignores Profile, Provider,
#     Process, etc.
#   - v1[ \-_]+purchases      — the "v1 — Palateful is free, no in-app
#     purchases" hedge phrasing the epic rejected.
#
# Notes intentionally NOT in the regex:
#   - subscription / upgrade / unlock — collide with technical Dart code
#     (Stream subscription, SDK upgrade, file unlock) too often. If a
#     future regression slips them into copy, the broader phrasing will
#     also pull in `premium` or `paywall` (because they cluster together
#     in marketing copy) and the guard will catch the broader intent.
#
# Scanned surfaces (USER-FACING ONLY):
#   - app/lib/**/*.dart       — Flutter source.
#   - app/web/                — current Flutter web shell + privacy.
#   - app/web-landing/        — pos-3 static landing.
#   - ANDROID.md, README.md   — operator-facing docs that double as
#                               positioning surfaces.
#
# Deliberately NOT scanned:
#   - _bmad-output/**         — PRDs, investigations, UX specs, and
#     every other planning artifact freely discuss competitor pricing,
#     paywall analysis, "Pro" tier comparisons, etc. — that's the work,
#     not a regression. Allowlisting 50+ legitimate planning mentions
#     would bury actual regressions. The guard's purpose is catching
#     USER-FACING regressions (because user-facing copy is what the
#     "free forever" commitment is *about*), and planning docs don't
#     ship to users. If a future positioning epic touches user-facing
#     copy with paywall language, the user-facing scan paths above will
#     catch it.
#   - tools/copy-grep-guard.sh, tools/copy-grep-allowlist.txt — the
#     guard and its allowlist necessarily contain forbidden tokens.
#
# Allowlist: tools/copy-grep-allowlist.txt, one row per approved line:
#
#     path:"substring":rationale
#
#   The row is split at the FIRST `:"` (so a path may contain colons —
#   spec filenames carry `T18:00`) and at the first `"` after it, which
#   must be followed by `:`. The substring is a fixed string that occurs
#   on exactly ONE line of that file and may not contain a double quote.
#   The rationale is required and may contain anything.
#
#   Keyed by content, not line number (cgkey1): before this, an edit
#   anywhere above an allowed line renumbered its entry — on 2026-12-16
#   one entry was 878, 887 and 896 on three parallel branches and all
#   three PRs conflicted on it — and an entry whose line number matched
#   nothing was accepted silently, standing by to exempt whatever landed
#   on that line next. Now an entry that matches no line, more than one
#   line, a line with no forbidden token, a missing file or a file this
#   guard does not scan FAILS the run, the way
#   tools/no-silent-catch-check.sh fails an entry that no longer marks a
#   silent catch. Proof suite with negative controls:
#   tools/copy-grep-self-test.sh (CI, every PR).
#
#   Reviewer sign-off required for new entries (same convention as
#   tools/silent-catch-allowlist.txt).
#
# Portable: bash 3.x compatible (macOS default), no ripgrep, no
# associative arrays.
#
# Exit codes:
#   0 — clean
#   1 — at least one violation outside the allowlist, or an allowlist
#       entry that names no flagged line (see above)
#   2 — tooling error (missing allowlist, malformed row)

set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ALLOWLIST="$ROOT/tools/copy-grep-allowlist.txt"
ALLOWLIST_REL="tools/copy-grep-allowlist.txt"

if [ ! -f "$ALLOWLIST" ]; then
  echo "copy-grep-guard: allowlist $ALLOWLIST not found" >&2
  exit 2
fi

HITS="$(mktemp)"       # one flagged line per row: `path:lineno<TAB>label`
SCANNED="$(mktemp)"    # every scanned path, relative to the root
ALLOW_SET="$(mktemp)"  # `path:lineno` of every line a valid entry names
trap 'rm -f "$HITS" "$SCANNED" "$ALLOW_SET"' EXIT

# ---------------------------------------------------------------------
# 1. Scan the user-facing surfaces.
# ---------------------------------------------------------------------

# Files we never scan (the guard + the allowlist).
SKIP_REL_PATHS="
tools/copy-grep-guard.sh
tools/copy-grep-allowlist.txt
"

is_skipped() {
  local rel="$1"
  for skip in $SKIP_REL_PATHS; do
    if [ "$rel" = "$skip" ]; then return 0; fi
  done
  return 1
}

scan_file() {
  local file="$1"
  local rel="${file#$ROOT/}"
  if is_skipped "$rel"; then return 0; fi
  printf '%s\n' "$rel" >> "$SCANNED"

  # Pattern 1: case-insensitive premium|paywall.
  while IFS=: read -r lineno _match; do
    [ -z "$lineno" ] && continue
    printf '%s:%s\tpremium|paywall\n' "$rel" "$lineno" >> "$HITS"
  done < <(grep -niE '\b(premium|paywall)\b' "$file" 2>/dev/null || true)

  # Pattern 2: case-sensitive standalone Pro.
  while IFS=: read -r lineno _match; do
    [ -z "$lineno" ] && continue
    printf '%s:%s\t\\bPro\\b\n' "$rel" "$lineno" >> "$HITS"
  done < <(grep -nE '\bPro\b' "$file" 2>/dev/null || true)

  # Pattern 3: "v1 — purchases" / "v1-purchases" hedge phrasing.
  while IFS=: read -r lineno _match; do
    [ -z "$lineno" ] && continue
    printf '%s:%s\tv1.*purchases\n' "$rel" "$lineno" >> "$HITS"
  done < <(grep -niE 'v1[ _-]+(.*)?purchases' "$file" 2>/dev/null || true)
}

scanned=0

# 1. Dart sources under app/lib/.
while IFS= read -r -d '' file; do
  scanned=$((scanned + 1))
  scan_file "$file"
done < <(find "$ROOT/app/lib" -type f -name '*.dart' -print0 2>/dev/null)

# 2. Web sources.
for dir in "$ROOT/app/web" "$ROOT/app/web-landing"; do
  if [ ! -d "$dir" ]; then continue; fi
  while IFS= read -r -d '' file; do
    scanned=$((scanned + 1))
    scan_file "$file"
  done < <(find "$dir" -type f \( -name '*.html' -o -name '*.css' -o -name '*.js' \) -print0 2>/dev/null)
done

# 3. Top-level operator docs.
for doc in "$ROOT/ANDROID.md" "$ROOT/README.md"; do
  if [ -f "$doc" ]; then
    scanned=$((scanned + 1))
    scan_file "$doc"
  fi
done

# ---------------------------------------------------------------------
# 2. Resolve every allowlist entry to exactly one flagged line.
#
# A row that cannot be parsed is a tooling error (exit 2): the old
# `path:lineno:rationale` shape has no `:"` and lands here, so a
# half-migrated allowlist cannot pass by accident. A row that parses but
# names no flagged line is stale (exit 1, with the others).
# ---------------------------------------------------------------------

malformed=""
stale=""
entries=0

while IFS= read -r row || [ -n "$row" ]; do
  row="${row#"${row%%[![:space:]]*}"}"       # trim leading whitespace
  case "$row" in ''|'#'*) continue ;; esac

  case "$row" in
    *':"'*) ;;
    *) malformed="${malformed}  ${row}"$'\n'"      no \`:\"\` — the row must be path:\"substring\":rationale (line numbers are no longer accepted)"$'\n'; continue ;;
  esac
  path="${row%%:\"*}"
  rest="${row#*:\"}"
  case "$rest" in
    *'"'*) ;;
    *) malformed="${malformed}  ${row}"$'\n'"      the substring's closing quote is missing"$'\n'; continue ;;
  esac
  sub="${rest%%\"*}"
  after="${rest#*\"}"
  case "$after" in
    :*) rationale="${after#:}" ;;
    *) malformed="${malformed}  ${row}"$'\n'"      the closing quote must be followed by \`:\` — a double quote inside the substring is not supported; choose a run of the line without one"$'\n'; continue ;;
  esac
  rationale="${rationale#"${rationale%%[![:space:]]*}"}"
  case "$path" in
    '')  malformed="${malformed}  ${row}"$'\n'"      empty path"$'\n'; continue ;;
    /*)  malformed="${malformed}  ${row}"$'\n'"      the path must be relative to the repo root"$'\n'; continue ;;
  esac
  if [ -z "$sub" ]; then
    malformed="${malformed}  ${row}"$'\n'"      empty substring"$'\n'; continue
  fi
  if [ -z "$rationale" ]; then
    malformed="${malformed}  ${row}"$'\n'"      empty rationale — say why the forbidden token is fine on that line"$'\n'; continue
  fi

  entries=$((entries + 1))
  key="${path}:\"${sub}\""

  if [ ! -f "$ROOT/$path" ]; then
    stale="${stale}  ${key} — file not found: delete the entry"$'\n'
    continue
  fi
  if ! grep -Fxq -- "$path" "$SCANNED"; then
    stale="${stale}  ${key} — ${path} is not a surface this guard scans: delete the entry"$'\n'
    continue
  fi

  matches="$(grep -nF -- "$sub" "$ROOT/$path" | cut -d: -f1 || true)"
  count="$(printf '%s' "$matches" | grep -c '^' || true)"
  if [ "$count" -eq 0 ]; then
    stale="${stale}  ${key} — matches no line of ${path} (the copy it allowed is gone or changed): delete the entry, or re-key it to the line that replaced it"$'\n'
    continue
  fi
  if [ "$count" -gt 1 ]; then
    lines="$(printf '%s\n' "$matches" | paste -sd, - | sed 's/,/, /g')"
    stale="${stale}  ${key} — matches ${count} lines of ${path} (${lines}): pick a longer substring that names exactly one"$'\n'
    continue
  fi
  lineno="$matches"
  if ! cut -f1 "$HITS" | grep -Fxq -- "${path}:${lineno}"; then
    stale="${stale}  ${key} — names ${path}:${lineno}, which has no forbidden token: the entry allows nothing; delete it"$'\n'
    continue
  fi
  printf '%s:%s\n' "$path" "$lineno" >> "$ALLOW_SET"
done < "$ALLOWLIST"

if [ -n "$malformed" ]; then
  echo "copy-grep-guard: malformed row(s) in $ALLOWLIST_REL:" >&2
  printf '%s' "$malformed" >&2
  echo "Every row must be 'path:\"substring\":rationale' — see the header of that file." >&2
  exit 2
fi

# ---------------------------------------------------------------------
# 3. Verdict.
# ---------------------------------------------------------------------

violations=""
while IFS=$'\t' read -r hitkey label || [ -n "$hitkey" ]; do
  [ -z "$hitkey" ] && continue
  if grep -Fxq -- "$hitkey" "$ALLOW_SET"; then continue; fi
  violations="${violations}  ${hitkey}: ${label}"$'\n'
done < "$HITS"

failed=0
if [ -n "$violations" ]; then
  count=$(printf '%s' "$violations" | grep -c '^' || true)
  echo "copy-grep-guard: $count paywall-language violation(s) found:" >&2
  printf '%s' "$violations" >&2
  echo >&2
  echo "Each match must either:" >&2
  echo "  - Be removed (Palateful is free forever; no premium tier ever), OR" >&2
  echo "  - Appear in $ALLOWLIST_REL as path:\"substring\":rationale, with reviewer sign-off." >&2
  failed=1
fi
if [ -n "$stale" ]; then
  count=$(printf '%s' "$stale" | grep -c '^' || true)
  echo "copy-grep-guard: $count stale allowlist entr$([ "$count" -eq 1 ] && echo y || echo ies) in $ALLOWLIST_REL:" >&2
  printf '%s' "$stale" >&2
  echo >&2
  echo "An entry must name exactly one flagged line; one that names nothing would exempt" >&2
  echo "whatever lands there next." >&2
  failed=1
fi
if [ "$failed" -ne 0 ]; then
  exit 1
fi

echo "copy-grep-guard: OK (scanned $scanned file(s); $entries allowlist entr$([ "$entries" -eq 1 ] && echo y || echo ies), each naming one flagged line)"
exit 0
