#!/usr/bin/env bash
# authrep1 (G12) — self-test for the silent-catch scanner, the guard's
# feature-services section, and the core ratchet.
#
# "Tests for the test." A guard that silently matches nothing passes exactly
# as loudly as one that matches everything, so the scanner is exercised
# against planted fixtures with known answers:
#
#   silent.dart    — 2 swallowing catches, 1 reporting, 1 rethrowing.
#   neighbour.dart — a swallowing catch whose *next function* reports. The
#                    old 40-line window accepted this; brace-matching must
#                    not.
#   strings.dart   — braces inside strings, interpolation and comments.
#   reported.dart  — every catch reports; must be clean.
#   nested.dart    — an outer catch that swallows while a NESTED catch
#                    reports. The nested report handles the nested
#                    exception, not the outer one, so the outer block is
#                    still silent. `api_client.dart`'s 401 interceptor and
#                    `AuthService.logout()` are both this shape.
#
# Then the GUARD, end to end: its exact bytes copied into throwaway repo
# trees with planted feature services — the neighbour and shk102 shapes,
# every layout the window's header regex never matched, the allowlist
# (honoured, stale, malformed, colon-bearing) and the file floor. Until
# fix/silent-catch-guard nothing here ran the guard against a planted file,
# so the window's hole passed this suite while its header described it.
#
# Plus the ratchet's three failure directions, and the colon-in-path parse
# (spec filenames carry `2026-09-22T18:00`, and a first-colon split turns
# the path into a prefix — the bug PR #47 hit in tools/stale-pointer-check.py).
#
# Exit codes:
#   0 — every expectation held.
#   1 — an expectation failed.
#   2 — tooling error.

set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCANNER="$ROOT/tools/silent_catch_scan.py"

if [ ! -f "$SCANNER" ]; then
  echo "silent-catch-self-test: scanner $SCANNER missing." >&2
  exit 2
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/app/lib/core/services"

failures=0

expect_eq() {
  # expect_eq <label> <expected> <actual>
  if [ "$2" = "$3" ]; then
    echo "  ok: $1"
  else
    echo "  FAIL: $1" >&2
    echo "    expected: $2" >&2
    echo "    actual:   $3" >&2
    failures=$((failures + 1))
  fi
}

cat > "$TMP/app/lib/core/services/silent.dart" <<'DART'
class Silent {
  void a() {
    try {
      risky();
    } catch (e) {
      debugPrint('swallowed: $e');
    }
  }

  void b() {
    try {
      risky();
    } catch (e, st) {
      ErrorReporter.report(e, st, area: 'x');
    }
  }

  void c() {
    try {
      risky();
    } on StateError catch (e) {
      debugPrint('also swallowed: $e');
    }
  }

  void d() {
    try {
      risky();
    } catch (e) {
      rethrow;
    }
  }
}
DART

cat > "$TMP/app/lib/core/services/neighbour.dart" <<'DART'
class Neighbour {
  void dispatch() {
    try {
      handle();
    } catch (e) {
      debugPrint('dropped frame: $e');
    }
  }

  void handleError(Object e, StackTrace st) {
    ErrorReporter.report(e, st, area: 'ws');
  }
}
DART

cat > "$TMP/app/lib/core/services/strings.dart" <<'DART'
class Strings {
  void a() {
    try {
      risky();
    } catch (e) {
      // A brace in a comment: }
      final s = 'literal } brace';
      final t = "interpolated ${map['k']} value";
      debugPrint('$s$t');
    }
  }

  void b() {
    try {
      risky();
    } catch (e, st) {
      final msg = 'failed } with ${e.runtimeType}';
      ErrorReporter.reportPreAuth(e, st, area: 'auth', operation: msg);
    }
  }
}
DART

cat > "$TMP/app/lib/core/services/nested.dart" <<'DART'
class Nested {
  void outerSwallows() {
    try {
      risky();
    } catch (e) {
      debugPrint('outer swallowed: $e');
      try {
        cleanup();
      } catch (e2, st2) {
        ErrorReporter.report(e2, st2, area: 'x');
      }
    }
  }

  void outerReports() {
    try {
      risky();
    } catch (e, st) {
      ErrorReporter.report(e, st, area: 'x');
      try {
        cleanup();
      } catch (_) {
        debugPrint('nested swallow is its own offender');
      }
    }
  }
}
DART

# Every fixture below is a bug that shipped in a draft of this scanner and
# was caught in review. Each one is here so it cannot come back quietly.
cat > "$TMP/app/lib/core/services/tricky.dart" <<'DART'
class Tricky {
  void interpolationThenBrace() {
    try {
      risky();
    } catch (e) {
      debugPrint('payload {"err": ${e}} done');
      rethrow;
    }
  }

  void interpolationThenOpenBrace() {
    try {
      risky();
    } catch (e) {
      debugPrint('brace after interp: ${e} {');
    }
  }

  void rescuedByComment() {
    try {
      risky();
    } catch (e) {
      // We could rethrow here, but we deliberately don't.
      debugPrint('swallowed: $e');
    }
  }

  void rescuedByString() {
    try {
      risky();
    } catch (e) {
      debugPrint('see ErrorReporter.report( for the real one');
    }
  }

  void rawStringBackslash() {
    try {
      risky();
    } catch (e) {
      debugPrint(r'windows path C:\');
    }
  }

  void commentedOutCatch() {
    /*
    } catch (e) {
      nothing();
    }
    */
    ok();
  }

  void inlineOneLiner() {
    try { risky(); } catch (e) { debugPrint('silent one-liner'); }
  }

  void catchOnItsOwnLine() {
    try {
      risky();
    }
    catch (e) {
      debugPrint('silent, unformatted');
    }
  }

  void onTypeWithoutBinding() {
    try {
      risky();
    } on TimeoutException {
      debugPrint('silent, no binding');
    }
  }

  void prefixedGenericType() {
    try {
      risky();
    } on http.ClientException catch (e) {
      debugPrint('silent prefixed');
    }
  }
}
DART

cat > "$TMP/app/lib/core/services/reported.dart" <<'DART'
class Reported {
  void a() {
    try {
      risky();
    } catch (e, st) {
      ErrorReporter.reportPreAuth(e, st, area: 'auth');
    }
  }
}
DART

echo "scanner:"

actual="$(python3 "$SCANNER" --root "$TMP" --dir app/lib/core --count-by-file)"
expected="app/lib/core/services/neighbour.dart:1
app/lib/core/services/nested.dart:2
app/lib/core/services/silent.dart:2
app/lib/core/services/strings.dart:1
app/lib/core/services/tricky.dart:8"
expect_eq "per-file counts across the fixtures" "$expected" "$actual"

actual="$(python3 "$SCANNER" --root "$TMP" --dir app/lib/core \
          --path-contains silent.dart)"
expected="app/lib/core/services/silent.dart:5
app/lib/core/services/silent.dart:21"
expect_eq "line numbers point at the catch headers" "$expected" "$actual"

actual="$(python3 "$SCANNER" --root "$TMP" --dir app/lib/core \
          --path-contains neighbour.dart)"
expected="app/lib/core/services/neighbour.dart:5"
expect_eq "a report in the NEXT function does not rescue the catch" \
  "$expected" "$actual"

actual="$(python3 "$SCANNER" --root "$TMP" --dir app/lib/core \
          --path-contains reported.dart || true)"
expect_eq "a fully-reporting file is clean" "" "$actual"

actual="$(python3 "$SCANNER" --root "$TMP" --dir app/lib/core \
          --path-contains nested.dart)"
expected="app/lib/core/services/nested.dart:5
app/lib/core/services/nested.dart:22"
expect_eq "a report in a NESTED catch does not rescue the enclosing one" \
  "$expected" "$actual"

actual="$(python3 "$SCANNER" --root "$TMP" \
          --file app/lib/core/services/silent.dart --count-by-file)"
expect_eq "--file scans an individual entrypoint (main.dart's case)" \
  "app/lib/core/services/silent.dart:2" "$actual"

# The seven shapes that a draft of this scanner got wrong. Line numbers are
# the catch headers in tricky.dart above.
actual="$(python3 "$SCANNER" --root "$TMP" --dir app/lib/core \
          --path-contains tricky.dart)"
# 14 brace-after-interpolation (silent) · 22 rescued-by-comment ·
# 31 rescued-by-string · 39 raw-string backslash · 54 inline one-liner ·
# 61 catch on its own line · 69 `on Foo {` with no binding ·
# 77 prefixed+generic type. Absent, and that is the point: the
# rethrow-after-a-JSON-log catch at :7 (a false positive in review) and the
# commented-out catch at :48 (a false positive too).
expected="app/lib/core/services/tricky.dart:14
app/lib/core/services/tricky.dart:22
app/lib/core/services/tricky.dart:31
app/lib/core/services/tricky.dart:39
app/lib/core/services/tricky.dart:54
app/lib/core/services/tricky.dart:61
app/lib/core/services/tricky.dart:69
app/lib/core/services/tricky.dart:77"
expect_eq "string/comment/layout shapes classify correctly" \
  "$expected" "$actual"

set +e
python3 "$SCANNER" --root "$TMP" --dir app/lib/core --min-files 999 \
  > /dev/null 2>&1
rc=$?
set -e
expect_eq "--min-files fails a scan that sees too little" "2" "$rc"

echo "guard, end to end (feature services):"

# Everything above exercises the SCANNER. None of it proves the GUARD uses
# the scanner where it matters: section 1 of no-silent-catch-check.sh (every
# app/lib/features/**/services/** file) is a separate code path, and no case
# in this suite ever ran the guard against a planted file. The ratchet cases
# below run it against the real repo, which passes by construction. So the
# one failure this file's header names — neighbour.dart, "the 40-line window
# accepts this" — was only ever asserted against a component CI did not use
# for feature services.
#
# These cases run the guard's exact bytes against a throwaway repo tree:
# the guard finds its root from its own path, so copying it in is enough —
# no env seam in the guard that a stray variable could point elsewhere.

GUARD="$ROOT/tools/no-silent-catch-check.sh"
if [ ! -f "$GUARD" ]; then
  echo "silent-catch-self-test: guard $GUARD missing." >&2
  exit 2
fi

make_fixture_repo() {
  # make_fixture_repo <dir> — the smallest tree the guard accepts as a repo.
  local r="$1" i=1
  mkdir -p "$r/tools" "$r/app/lib/core" "$r/app/lib/features/x/services"
  cp "$GUARD" "$SCANNER" "$r/tools/"
  printf '# fixture allowlist\n' > "$r/tools/silent-catch-allowlist.txt"
  printf '# fixture baseline\n' > "$r/tools/silent-catch-core-baseline.txt"
  # Section 2 refuses a core scan of fewer than 40 files.
  while [ "$i" -le 40 ]; do
    printf 'class Core%s {}\n' "$i" > "$r/app/lib/core/c$i.dart"
    i=$((i + 1))
  done
  printf 'void main() {}\n' > "$r/app/lib/main.dart"
  # Section 1 refuses a scan of fewer than 10 feature service files.
  mkdir -p "$r/app/lib/features/stub/services"
  i=1
  while [ "$i" -le 10 ]; do
    printf 'class Stub%s {}\n' "$i" > "$r/app/lib/features/stub/services/s$i.dart"
    i=$((i + 1))
  done
}

guard_hits() {
  # guard_hits — the offender rows the last fixture run printed, one per line.
  printf '%s\n' "$FG_OUT" | sed -n 's/^  \(app\/lib\/[^ ]*:[0-9][0-9]*\)$/\1/p'
}

run_fixture_guard() {
  # run_fixture_guard <repo> — sets FG_RC and FG_OUT (stdout+stderr).
  set +e
  FG_OUT="$(bash "$1/tools/no-silent-catch-check.sh" 2>&1)"
  FG_RC=$?
  set -e
}

expect_guard() {
  # expect_guard <label> <repo> <expected-rc> [<file:line> that must be named]
  run_fixture_guard "$2"
  local verdict="rc=$FG_RC"
  if [ -n "${4:-}" ]; then
    case "$FG_OUT" in
      *"$4"*) verdict="$verdict, names $4" ;;
      *)      verdict="$verdict, does not name $4" ;;
    esac
  fi
  local want="rc=$3"
  [ -n "${4:-}" ] && want="$want, names $4"
  expect_eq "$1" "$want" "$verdict"
  if [ "$want" != "$verdict" ]; then
    printf '%s\n' "$FG_OUT" | sed 's/^/    guard: /' >&2
  fi
}

# Control for the cases below: a feature service whose catches all report
# must pass. Without it, a RED below could be the fixture tree being wrong
# (a missing main.dart, the min-files floor) rather than the defect.
FX_CLEAN="$TMP/fx-clean"
make_fixture_repo "$FX_CLEAN"
cp "$TMP/app/lib/core/services/reported.dart" \
   "$FX_CLEAN/app/lib/features/x/services/reported_service.dart"
expect_guard "control: a fully-reporting feature service passes the guard" \
  "$FX_CLEAN" 0

# THE NEGATIVE CONTROL. A swallowing catch whose NEXT function reports. The
# 40-line window sees the neighbour's ErrorReporter.report( and passes it.
FX_NEIGHBOUR="$TMP/fx-neighbour"
make_fixture_repo "$FX_NEIGHBOUR"
cp "$TMP/app/lib/core/services/neighbour.dart" \
   "$FX_NEIGHBOUR/app/lib/features/x/services/neighbour_service.dart"
expect_guard "guard fails a feature-service swallow rescued only by a neighbour's report" \
  "$FX_NEIGHBOUR" 1 "app/lib/features/x/services/neighbour_service.dart:5"

# shk102's shape (feedback_launcher.dart, measured 2026-12-11): a method's
# catch swallows while the NEXT method's catch reports. Stripping the report
# from either of the launcher's first two catches left the guard at exit 0.
FX_SIBLING="$TMP/fx-sibling"
make_fixture_repo "$FX_SIBLING"
cat > "$FX_SIBLING/app/lib/features/x/services/launcher_service.dart" <<'DART'
class Launcher {
  Future<int> flush() async {
    try {
      return await send();
    } catch (e) {
      // Keep it queued; retried on the next resume.
      return 0;
    }
  }

  Future<bool> isOffline() async {
    try {
      return await probe();
    } catch (e, st) {
      ErrorReporter.report(e, st, area: 'feedback', operation: 'probe');
      return false;
    }
  }
}
DART
expect_guard "guard fails a swallow whose sibling method's catch reports (shk102)" \
  "$FX_SIBLING" 1 "app/lib/features/x/services/launcher_service.dart:5"

# Shapes the window's own header regex never matched, so section 1 never
# even looked at them — plus the two a raw-text window was rescued by.
# Each was RED against the window guard; each is named here by line.
FX_SHAPES="$TMP/fx-shapes"
make_fixture_repo "$FX_SHAPES"
cat > "$FX_SHAPES/app/lib/features/x/services/shapes_service.dart" <<'DART'
class Shapes {
  void rescuedByComment() {
    try {
      risky();
    } catch (e) {
      // We could ErrorReporter.report( this, but we deliberately don't.
      debugPrint('swallowed: $e');
    }
  }

  void rescuedByNestedCatch() {
    try {
      risky();
    } catch (e) {
      try {
        cleanup();
      } catch (e2, st2) {
        ErrorReporter.report(e2, st2, area: 'x');
      }
    }
  }

  void inlineOneLiner() {
    try { risky(); } catch (e) { debugPrint('silent one-liner'); }
  }

  void catchOnItsOwnLine() {
    try {
      risky();
    }
    catch (e) {
      debugPrint('silent, unformatted');
    }
  }

  void onTypeWithoutBinding() {
    try {
      risky();
    } on TimeoutException {
      debugPrint('silent, no binding');
    }
  }

  void prefixedType() {
    try {
      risky();
    } on http.ClientException catch (e) {
      debugPrint('silent, prefixed type');
    }
  }

  void reports() {
    try {
      risky();
    } catch (e, st) {
      ErrorReporter.report(e, st, area: 'x');
    }
  }
}
DART
run_fixture_guard "$FX_SHAPES"
# 5 comment-rescued · 14 nested-rescued · 24 inline one-liner ·
# 31 catch on its own line · 39 `on Foo {` · 47 prefixed type.
# Absent: 17 (the nested catch reports its own e2) and 55 (reports).
expect_eq "guard names every shape the window could not see" \
  "rc=1
app/lib/features/x/services/shapes_service.dart:14
app/lib/features/x/services/shapes_service.dart:24
app/lib/features/x/services/shapes_service.dart:31
app/lib/features/x/services/shapes_service.dart:39
app/lib/features/x/services/shapes_service.dart:47
app/lib/features/x/services/shapes_service.dart:5" \
  "rc=$FG_RC
$(guard_hits | sort)"

echo "guard, allowlist:"

# The allowlist cases use a swallow with NO safe token anywhere in the
# file. On the neighbour fixture the window guard passed them without ever
# reading the allowlist, so they could not tell a working reader from a
# broken one.
LONELY="$TMP/lonely.dart"
cat > "$LONELY" <<'DART'
class Lonely {
  void dispatch() {
    try {
      handle();
    } catch (e) {
      debugPrint('dropped frame: $e');
    }
  }
}
DART

# Control: unlisted, it fails — so a pass below is the allowlist's doing.
FX_UNLISTED="$TMP/fx-unlisted"
make_fixture_repo "$FX_UNLISTED"
cp "$LONELY" "$FX_UNLISTED/app/lib/features/x/services/lonely_service.dart"
expect_guard "control: the same swallow, unlisted, fails" \
  "$FX_UNLISTED" 1 "app/lib/features/x/services/lonely_service.dart:5"

FX_ALLOWED="$TMP/fx-allowed"
make_fixture_repo "$FX_ALLOWED"
cp "$LONELY" "$FX_ALLOWED/app/lib/features/x/services/lonely_service.dart"
echo "app/lib/features/x/services/lonely_service.dart:5:fixture — dropped frame is expected" \
  >> "$FX_ALLOWED/tools/silent-catch-allowlist.txt"
expect_guard "an allowlisted swallow passes" "$FX_ALLOWED" 0

# A colon in the path AND in the rationale. Split at the first colon (the
# old `IFS=:` reader), this entry keys to `…/services/T18` and the catch
# it names fails as unlisted.
FX_COLON="$TMP/fx-colon"
make_fixture_repo "$FX_COLON"
mkdir -p "$FX_COLON/app/lib/features/x/services/T18:00"
cp "$LONELY" "$FX_COLON/app/lib/features/x/services/T18:00/odd_service.dart"
echo "app/lib/features/x/services/T18:00/odd_service.dart:5:fixture — see ci.yml:748" \
  >> "$FX_COLON/tools/silent-catch-allowlist.txt"
expect_guard "an entry with a colon in its path and its rationale is honoured" \
  "$FX_COLON" 0

# An entry exempts a line, not a catch: once that catch is fixed or moves,
# the entry would bless whatever lands on the line next. So it fails.
FX_STALE="$TMP/fx-stale"
make_fixture_repo "$FX_STALE"
cp "$TMP/app/lib/core/services/reported.dart" \
   "$FX_STALE/app/lib/features/x/services/reported_service.dart"
echo "app/lib/features/x/services/reported_service.dart:5:fixture — was silent once" \
  >> "$FX_STALE/tools/silent-catch-allowlist.txt"
expect_guard "an allowlist entry that no longer marks a silent catch fails" \
  "$FX_STALE" 1 "app/lib/features/x/services/reported_service.dart:5"

# An exemption with no reason is the thing this guard exists to refuse.
FX_NOWHY="$TMP/fx-nowhy"
make_fixture_repo "$FX_NOWHY"
cp "$LONELY" "$FX_NOWHY/app/lib/features/x/services/lonely_service.dart"
echo "app/lib/features/x/services/lonely_service.dart:5:" \
  >> "$FX_NOWHY/tools/silent-catch-allowlist.txt"
expect_guard "an allowlist entry with an empty rationale is a tooling error" \
  "$FX_NOWHY" 2 "malformed row(s)"

FX_NOLINE="$TMP/fx-noline"
make_fixture_repo "$FX_NOLINE"
echo "app/lib/features/x/services/lonely_service.dart:five:some reason" \
  >> "$FX_NOLINE/tools/silent-catch-allowlist.txt"
expect_guard "an allowlist entry without a numeric line is a tooling error" \
  "$FX_NOLINE" 2 "malformed row(s)"

echo "guard, file floor:"

# Before the floor, a moved features tree made section 1 pass on 0 files.
FX_EMPTY="$TMP/fx-empty"
make_fixture_repo "$FX_EMPTY"
rm "$FX_EMPTY/app/lib/features/stub/services/s1.dart"
expect_guard "a feature-services scan of fewer than 10 files fails" \
  "$FX_EMPTY" 2 "scanned only 9 feature service file(s)"

# The floor counts only services: a checkout whose own absolute path runs
# through a `services` directory must not drag non-service files in.
FX_NESTED="$TMP/services/fx-nested"
make_fixture_repo "$FX_NESTED"
mkdir -p "$FX_NESTED/app/lib/features/x/screens"
cp "$TMP/app/lib/core/services/neighbour.dart" \
   "$FX_NESTED/app/lib/features/x/screens/neighbour_screen.dart"
expect_guard "a checkout under a services/ directory scans only service files" \
  "$FX_NESTED" 0 "scanned 10 feature service files"

echo "colon-in-path parsing:"

# The parse under test, lifted verbatim from no-silent-catch-check.sh. A
# path with a colon in it must survive: `IFS=:` would yield file=`a/b-18`.
row="app/lib/core/services/spec-2026-09-22T18:00-thing.dart:4"
count="${row##*:}"
file="${row%:*}"
expect_eq "count from a colon-bearing row" "4" "$count"
expect_eq "path from a colon-bearing row" \
  "app/lib/core/services/spec-2026-09-22T18:00-thing.dart" "$file"

echo "ratchet:"

# The ratchet's three directions are exercised against the real repo by
# perturbing a copy of the baseline, so the test can never mutate the
# checked-in file.
BASELINE="$ROOT/tools/silent-catch-core-baseline.txt"
if [ ! -f "$BASELINE" ]; then
  echo "silent-catch-self-test: baseline $BASELINE missing." >&2
  exit 2
fi

run_guard_with_baseline() {
  # run_guard_with_baseline <baseline-file> [<text the output must hold>]
  #   -> prints "rc=N" or "rc=N, names TEXT" / "rc=N, does not name TEXT"
  #
  # Drives the guard against a fixture baseline via the env override. The
  # tracked tools/silent-catch-core-baseline.txt is never written to, so a
  # Ctrl-C or CI timeout mid-run cannot leave it perturbed.
  #
  # These runs scan the REAL repo, so section 1 runs too. An exit code
  # alone cannot tell "the ratchet fired" from "a feature service failed",
  # which is how a rc=1 expectation passes for the wrong reason — so the
  # failing cases also name the core row they are about.
  set +e
  local out
  out="$(SILENT_CATCH_CORE_BASELINE="$1" bash "$GUARD" 2>&1)"
  local rc=$?
  set -e
  if [ -z "${2:-}" ]; then
    echo "rc=$rc"
  else
    case "$out" in
      *"$2"*) echo "rc=$rc, names $2" ;;
      *)      echo "rc=$rc, does not name $2" ;;
    esac
  fi
}

cp "$BASELINE" "$TMP/baseline.entry"

first_row="$(grep -v '^#' "$BASELINE" | grep -v '^$' | head -1)"
first_file="${first_row%:*}"
first_count="${first_row##*:}"

# Over baseline: pretend the file is allowed one fewer.
awk -v f="$first_row" -v r="${first_file}:$((first_count - 1))" \
  '{ if ($0 == f) print r; else print }' "$BASELINE" > "$TMP/over.txt"
over_msg="${first_file}: ${first_count} silent catch(es), baseline $((first_count - 1))"
expect_eq "a new silent catch fails the guard" "rc=1, names $over_msg" \
  "$(run_guard_with_baseline "$TMP/over.txt" "$over_msg")"

# Under baseline: pretend the file is allowed one more.
awk -v f="$first_row" -v r="${first_file}:$((first_count + 1))" \
  '{ if ($0 == f) print r; else print }' "$BASELINE" > "$TMP/under.txt"
under_msg="${first_file}: ${first_count} silent catch(es), baseline $((first_count + 1))"
expect_eq "a fix without lowering the baseline fails the guard" \
  "rc=1, names $under_msg" \
  "$(run_guard_with_baseline "$TMP/under.txt" "$under_msg")"

# Stale row: a path that no longer exists.
{ cat "$BASELINE"; echo "app/lib/core/services/deleted_service.dart:2"; } \
  > "$TMP/stale.txt"
stale_msg="app/lib/core/services/deleted_service.dart: file no longer exists"
expect_eq "a baseline row for a deleted file fails the guard" \
  "rc=1, names $stale_msg" \
  "$(run_guard_with_baseline "$TMP/stale.txt" "$stale_msg")"

# Untouched baseline: the repo as committed must pass.
expect_eq "the committed baseline passes" "rc=0" \
  "$(run_guard_with_baseline "$BASELINE")"

# A row whose rationale itself cites a line number. Under last-colon
# anchoring this parses as count `748` and silently keys to a file that does
# not exist, so the format check has to reject it outright.
# (palateful-4f, from the same bug in tools/stale-pointer-check.py.)
{ cat "$BASELINE"; echo "app/lib/main.dart:4:kept for now, see ci.yml:748"; } \
  > "$TMP/rationale.txt"
expect_eq "a row with a rationale field is rejected as malformed" \
  "rc=2, names malformed row(s)" \
  "$(run_guard_with_baseline "$TMP/rationale.txt" "malformed row(s)")"

# Two rows for one path made the awk lookup print two numbers, which made
# both `[ -gt ]` and `[ -lt ]` die with "integer expression expected" —
# exempt from `set -e` inside an `if` — silently exempting the file while
# the guard still exited 0. The one failure mode that fails OPEN.
{ cat "$BASELINE"; echo "app/lib/main.dart:4"; } > "$TMP/dupe.txt"
expect_eq "a duplicated baseline row is rejected, not silently honoured" \
  "rc=2, names duplicate path(s)" \
  "$(run_guard_with_baseline "$TMP/dupe.txt" "duplicate path(s)")"

# The tracked baseline must be byte-identical to what it was on entry —
# fixtures go through the env override, never in place.
if cmp -s "$BASELINE" "$TMP/baseline.entry"; then
  echo "  ok: the tracked baseline is untouched by this run"
else
  echo "  FAIL: the self-test modified the tracked baseline" >&2
  failures=$((failures + 1))
fi

if [ "$failures" -ne 0 ]; then
  echo "silent-catch-self-test: $failures expectation(s) failed." >&2
  exit 1
fi

echo "silent-catch-self-test: OK"
exit 0
