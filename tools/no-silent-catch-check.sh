#!/usr/bin/env bash
# rp-5 — CI guard against silent catch blocks.
#
# Two sections, one scanner — tools/silent_catch_scan.py, which walks each
# catch body's own braces:
#   1. feature services (every .dart under `app/lib/features/**/services/`)
#      — the original rp-5 guard: an offender must be allowlisted by
#      file:lineno in tools/silent-catch-allowlist.txt.
#   2. `app/lib/core/**` (G12, authrep1) — a shrink-only ratchet against
#      tools/silent-catch-core-baseline.txt. Core is where the auth path
#      lives, so the guard could not see the file that swallowed most.
#
# Rationale: every catch block in those files must either
#   - rethrow / throw — surface the failure to the UI, OR
#   - call `showMutationFailureSnackbar(` — centralize the user-facing
#     copy (epic Design Principle #6), OR
#   - call `emitMutation(` — we're mid-lowering a transport frame,
#     failure is informational, OR
#   - call `ErrorReporter.report(` / `ErrorReporter.reportPreAuth(` —
#     logged to Crashlytics (and, for report, the server mirror), OR
#   - appear in `tools/silent-catch-allowlist.txt` (file:lineno:rationale).
# The call must sit in the catch's OWN body: one in a comment, a string, a
# nested catch or the next function does not count. The token list lives
# in the scanner (SAFE_TOKEN); this file deliberately has none of its own.
#
# Section 1 used to take the 40 lines after each catch header and accept a
# token anywhere in them, so a swallow passed whenever a NEIGHBOURING catch
# or function reported — on shk102 it missed 2 of feedback_launcher.dart's
# 3 catches. Its header regex also never matched an inline
# `try { … } catch`, a `catch` on its own line, `on Foo {` without a
# binding, or a prefixed type (`on http.ClientException catch`). The
# self-test's "guard, end to end" cases run THIS file against planted
# services, so neither can come back quietly.
#
# Portable: bash 3 (macOS default) — no associative arrays, no ripgrep.
#
# Exit codes:
#   0 — clean
#   1 — an unlisted silent catch, an allowlist entry that no longer marks
#       one, or a core file off its baseline (full list printed to stderr)
#   2 — tooling error (missing or malformed allowlist / baseline, missing
#       scanner, or a scan that saw too few files to be looking)

set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ALLOWLIST="$ROOT/tools/silent-catch-allowlist.txt"
SCANNER="$ROOT/tools/silent_catch_scan.py"

if [ ! -f "$ALLOWLIST" ]; then
  echo "no-silent-catch-check: allowlist $ALLOWLIST not found" >&2
  exit 2
fi
if [ ! -f "$SCANNER" ]; then
  echo "no-silent-catch-check: scanner $SCANNER not found" >&2
  exit 2
fi

ALLOW_SET="$(mktemp)"
FEATURE_ACTUAL="$(mktemp)"
CORE_ACTUAL="$(mktemp)"
trap 'rm -f "$ALLOW_SET" "$FEATURE_ACTUAL" "$CORE_ACTUAL"' EXIT

# ---------------------------------------------------------------------
# Section 1 — feature services (rp-5).
# ---------------------------------------------------------------------

# The allowlist as a set of `relative/path.dart:lineno`, one per line.
#
# Split at the FIRST `.dart:`, never `IFS=:`. A path may hold a colon (spec
# filenames carry `T18:00`) and a rationale often does (`see ci.yml:748`);
# every scanned file ends in `.dart`, so the first `.dart:` closes the path
# whatever either side contains. A row with no line number or an empty
# rationale is a tooling error, not a pass: an unexplained exemption is the
# thing this file exists to refuse.
allow_malformed=""
while IFS= read -r arow || [ -n "$arow" ]; do
  arow="${arow#"${arow%%[![:space:]]*}"}"
  case "$arow" in ''|'#'*) continue ;; esac
  case "$arow" in
    *.dart:*:*) ;;
    *) allow_malformed="${allow_malformed}  ${arow}"$'\n'; continue ;;
  esac
  afile="${arow%%.dart:*}.dart"
  arest="${arow#"$afile":}"
  aline="${arest%%:*}"
  awhy="${arest#*:}"
  case "$aline" in
    ''|*[!0-9]*) allow_malformed="${allow_malformed}  ${arow}"$'\n'; continue ;;
  esac
  case "$awhy" in
    *[![:space:]]*) ;;
    *) allow_malformed="${allow_malformed}  ${arow}"$'\n'; continue ;;
  esac
  printf '%s:%s\n' "${afile#"$ROOT"/}" "$aline" >> "$ALLOW_SET"
done < "$ALLOWLIST"

if [ -n "$allow_malformed" ]; then
  echo "no-silent-catch-check: malformed row(s) in $ALLOWLIST:" >&2
  printf '%s' "$allow_malformed" >&2
  echo "Every row must be 'path.dart:lineno:rationale', the rationale saying" >&2
  echo "why swallowing that exception is safe." >&2
  exit 2
fi

# The file set, as `--file` arguments in "$@" (bash 3 has no safe empty
# array under `set -u`; "$@" is exempt). Found relative to the root:
# matching `*/services/*` on an ABSOLUTE path would pull in every feature
# file for a checkout that happens to live under a `services` directory.
scanned=0
set --
while IFS= read -r -d '' rel; do
  set -- "$@" --file "$rel"
  scanned=$((scanned + 1))
done < <(cd "$ROOT" && find app/lib/features -type f -name '*.dart' \
           -path '*/services/*' -print0 2>/dev/null)

# A scan that silently sees nothing passes exactly as loudly as one that
# sees everything — and before this floor existed, a moved features tree
# made section 1 pass on zero files. 15 feature service files today; 10
# catches a wrong root or a moved tree, not an ordinary deletion.
FEATURE_MIN_FILES=10
if [ "$scanned" -lt "$FEATURE_MIN_FILES" ]; then
  echo "no-silent-catch-check: scanned only $scanned feature service file(s)," \
       "expected at least $FEATURE_MIN_FILES — the guard is not seeing the" \
       "tree it thinks it is (moved app/lib/features?)" >&2
  exit 2
fi

if ! python3 "$SCANNER" --root "$ROOT" "$@" > "$FEATURE_ACTUAL"; then
  echo "no-silent-catch-check: feature-services scanner failed" >&2
  exit 2
fi

violations=""
while IFS= read -r hit || [ -n "$hit" ]; do
  [ -z "$hit" ] && continue
  grep -Fxq -- "$hit" "$ALLOW_SET" && continue
  violations="${violations}  ${hit}"$'\n'
done < "$FEATURE_ACTUAL"

# An allowlist entry exempts a LINE, not a catch. Once the catch it named is
# fixed, deleted or moved, the entry waits to bless whatever silent catch
# lands on that line next. So an entry that no longer marks a silent catch
# fails, the way the core baseline fails a count that went down.
stale=""
while IFS= read -r entry || [ -n "$entry" ]; do
  [ -z "$entry" ] && continue
  grep -Fxq -- "$entry" "$FEATURE_ACTUAL" && continue
  stale="${stale}  ${entry}"$'\n'
done < "$ALLOW_SET"

# ---------------------------------------------------------------------
# Section 2 — app/lib/core/** + auth screens + main.dart ratchet (G12).
#
# Same scanner as section 1, but a per-file count instead of a line list:
# core started with debt, and a count only moves when a catch is added or
# fixed, where a line number moves on any edit above it.
# ---------------------------------------------------------------------
# Overridable so the self-test can drive the guard against a fixture
# baseline instead of copying over the tracked file (which a Ctrl-C or a CI
# timeout mid-run would leave perturbed).
CORE_BASELINE="${SILENT_CATCH_CORE_BASELINE:-$ROOT/tools/silent-catch-core-baseline.txt}"

if [ ! -f "$CORE_BASELINE" ]; then
  echo "no-silent-catch-check: core baseline $CORE_BASELINE not found" >&2
  exit 2
fi

# --min-files: a scan that silently sees nothing passes exactly as loudly
# as one that sees everything. app/lib/core holds 53 .dart files today; 40
# is a floor that catches a wrong root or a moved tree without tripping on
# ordinary deletions.
# The surface: all of app/lib/core, the auth feature screens (login_screen
# holds three of the auth path's catches and sits in no service directory),
# and main.dart, whose cold-start block logs the user out on a failed /me —
# an entrypoint file that belongs to no scanned directory at all.
if ! python3 "$SCANNER" --root "$ROOT" \
     --dir app/lib/core \
     --dir app/lib/features/auth \
     --file app/lib/main.dart \
     --count-by-file --min-files 40 > "$CORE_ACTUAL"; then
  echo "no-silent-catch-check: core scanner failed" >&2
  exit 2
fi

# Baseline lookup, colon-safe: match the row whose path (everything before
# the final colon) equals the file we are asking about.
baseline_count_for() {
  awk -v f="$1" '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*$/ { next }
    {
      idx = match($0, /:[0-9]+[[:space:]]*$/)
      if (idx == 0) next
      path = substr($0, 1, idx - 1)
      # `read` strips leading whitespace from the row it looks up, so an
      # indented baseline row would never match and read as "baseline 0".
      gsub(/^[[:space:]]+/, "", path)
      count = substr($0, idx + 1)
      gsub(/[[:space:]]/, "", count)
      # `exit` after the first hit: without it a duplicated row printed two
      # numbers, and `[ "$n" -gt "2\n2" ]` errors out inside an `if`, which
      # `set -e` does not catch — the file was silently exempted. Duplicates
      # are rejected up front too; this makes the lookup safe regardless.
      # (awk runs END even on `exit`, hence the found flag.)
      if (path == f) { print count; found = 1; exit }
    }
    END { if (!found) print 0 }
  ' "$CORE_BASELINE"
}

# Format validation, whole-file, BEFORE any comparison. Every non-comment
# row must be exactly `path:count`. Without this, a row someone hand-adds
# with a trailing rationale — `x.dart:3:kept for now, see ci.yml:748` —
# parses under last-colon anchoring as count `748` and silently keys to a
# file that does not exist. Making the format unextendable-by-accident is
# stronger than making each mis-split loud at the point of use.
# (Credit: palateful-4f, from the same bug in tools/stale-pointer-check.py.)
# A row is valid only as `path:count` with NO colon in the path — the
# strictest form, and the one that cannot be mis-split. Note a `case` glob
# like `*:[0-9][0-9][0-9]` does NOT work here: it happily matches the very
# row this rejects (`x.dart:3:see ci.yml:748` ends in `:748`).
malformed="$(grep -vE '^[[:space:]]*(#|$)' "$CORE_BASELINE" \
             | grep -vE '^[^:]+:[0-9]+$' || true)"

# Duplicate paths are the other way this file can fail OPEN: two rows for
# one path made the awk lookup print two numbers, `[ "$n" -gt "$allowed" ]`
# die with "integer expression expected" — which inside an `if` is exempt
# from `set -e` — and the file was silently exempted with the guard still
# exiting 0. A bad merge on this file is the obvious way in.
dupes="$(grep -vE '^[[:space:]]*(#|$)' "$CORE_BASELINE" \
         | sed 's/:[0-9]*$//' | sort | uniq -d || true)"
if [ -n "$dupes" ]; then
  echo "no-silent-catch-check: duplicate path(s) in $CORE_BASELINE:" >&2
  printf '%s\n' "$dupes" | sed 's/^/  /' >&2
  echo "One row per file. Two rows silently disable the ratchet for it." >&2
  exit 2
fi

if [ -n "$malformed" ]; then
  echo "no-silent-catch-check: malformed row(s) in $CORE_BASELINE:" >&2
  printf '%s\n' "$malformed" | sed 's/^/  /' >&2
  echo "Every row must be exactly 'path:count' — no rationale field," >&2
  echo "and no colon in the path." >&2
  exit 2
fi

core_problems=""

# Over / under baseline, per file that currently has offenders.
#
# Parsing note: split on the LAST colon, never `IFS=:`. Paths in this repo
# can contain colons (spec filenames carry `...2026-09-22T18:00-...`), and a
# first-colon split turns the path into a prefix and the count into garbage.
# The allowlist reader in section 1 splits at the first `.dart:` for the
# same reason.
while read -r core_row || [ -n "$core_row" ]; do
  [ -z "$core_row" ] && continue
  core_count="${core_row##*:}"
  core_file="${core_row%:*}"
  case "$core_count" in
    ''|*[!0-9]*)
      echo "no-silent-catch-check: malformed scanner row: $core_row" >&2
      exit 2 ;;
  esac
  allowed="$(baseline_count_for "$core_file")"
  if [ "$core_count" -gt "$allowed" ]; then
    core_problems="${core_problems}  ${core_file}: ${core_count} silent catch(es), baseline ${allowed} — report it or surface it"$'\n'
  elif [ "$core_count" -lt "$allowed" ]; then
    core_problems="${core_problems}  ${core_file}: ${core_count} silent catch(es), baseline ${allowed} — lower the baseline to ${core_count} in this commit"$'\n'
  fi
done < "$CORE_ACTUAL"

# Baseline rows whose file is now clean, gone, or renamed.
# `|| [ -n … ]`: a hand-edited baseline saved without a trailing newline
# otherwise loses its last row from this check while the loop above still
# enforces it — half-enforced is worse than either extreme.
while read -r base_row || [ -n "$base_row" ]; do
  case "$base_row" in ''|'#'*) continue ;; esac
  base_count="${base_row##*:}"
  base_file="${base_row%:*}"
  case "$base_count" in
    ''|*[!0-9]*)
      echo "no-silent-catch-check: malformed baseline row: $base_row" >&2
      exit 2 ;;
  esac
  if [ ! -f "$ROOT/$base_file" ]; then
    core_problems="${core_problems}  ${base_file}: file no longer exists — drop its baseline row"$'\n'
    continue
  fi
  # Anchored both ends: an unanchored match would let
  # `x/foo.dart` be satisfied by a row for `x/foo.dart.bak` or
  # `other/x/foo.dart`.
  if ! grep -q "^$(printf '%s' "$base_file" | sed 's/[][\.*^$/]/\\&/g'):[0-9][0-9]*$" \
       "$CORE_ACTUAL"; then
    core_problems="${core_problems}  ${base_file}: 0 silent catch(es), baseline ${base_count} — drop its baseline row in this commit"$'\n'
  fi
done < "$CORE_BASELINE"

# Both sections report together. Exiting here on core problems meant a PR
# that regressed both got only the core list, fixed it, re-ran, and met a
# second, different failure it could have seen the first time.

failed=0

if [ -n "$violations" ]; then
  failed=1
  count=$(printf '%s' "$violations" | grep -c '^' || true)
  echo "no-silent-catch-check: $count silent catch block(s) in feature services:" >&2
  printf '%s' "$violations" >&2
  echo >&2
  echo "Each catch block in a feature service must rethrow/throw, or call" >&2
  echo "showMutationFailureSnackbar, emitMutation or ErrorReporter.report(PreAuth)" >&2
  echo "inside its OWN body — a call in a comment, a string, a nested catch or" >&2
  echo "the next function does not count. Otherwise list it in" >&2
  echo "tools/silent-catch-allowlist.txt with a rationale saying why it is safe." >&2
  echo >&2
fi

if [ -n "$stale" ]; then
  failed=1
  echo "no-silent-catch-check: allowlist entries that no longer mark a silent catch:" >&2
  printf '%s' "$stale" >&2
  echo >&2
  echo "Drop each one. If its catch only moved, re-point the entry at the new" >&2
  echo "line — after re-checking the body still fits its rationale." >&2
  echo >&2
fi

if [ -n "$core_problems" ]; then
  failed=1
  echo "no-silent-catch-check: app/lib/core is off its baseline:" >&2
  printf '%s' "$core_problems" >&2
  echo >&2
  echo "tools/silent-catch-core-baseline.txt is a shrink-only debt register." >&2
  echo "Regenerate the counts with:" >&2
  echo "  python3 tools/silent_catch_scan.py --root . --dir app/lib/core \\" >&2
  echo "    --dir app/lib/features/auth --file app/lib/main.dart --count-by-file" >&2
  echo >&2
fi

if [ "$failed" -ne 0 ]; then
  exit 1
fi

core_files=$(grep -c '^' "$CORE_ACTUAL" || true)
allowed=$(grep -c '^' "$ALLOW_SET" || true)
echo "no-silent-catch-check: OK (scanned $scanned feature service files," \
     "$allowed allowlisted catch(es); app/lib/core on baseline across" \
     "$core_files file(s) with known debt)"
exit 0
