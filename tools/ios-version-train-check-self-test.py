#!/usr/bin/env python3
"""iosrel — self-test for tools/ios-version-train-check.py, including its
negative control. Runs in CI (ci.yml job ios-version-train).

The guard starts life against an EMPTY record (nothing has been approved for
the App Store), where it passes every change. A guard that passes because it
has nothing to compare against looks exactly like one that cannot compare at
all, so green on the real repo proves nothing. This suite builds throwaway
git repos with a known answer each and runs the guard's own bytes in them,
in both directions:

  must REFUSE (the negative control; would catch a guard that never bites)
    - this repo's REAL app/pubspec.yaml, its version name recorded, and a
      non-version edit to the file (the c1d17843 shape: Xcode Cloud fires
      on any change). The recorded name is extracted the way
      bin/prod-ios-deploy reads it (grep + awk, then strip "+build"), not
      with the guard's regex, so a parsing bug in the guard cannot agree
      with itself here.
    - the repo's habit, literally: 1.0.64+92 -> 1.0.64+93 with 1.0.64
      recorded.
    - lower than released; numeric, not string, comparison (1.0.9 < 1.0.10);
      a quoted version with a YAML comment; an unresolvable base and
      --assume-changed (both judged strictly); a non-integer version name.
    - the record shrinking, including the reflexive "delete the line that
      makes it red" fix in the same change as the build-only bump.
    - a malformed record line; and record lines the guard must still read:
      no trailing newline, an inline comment, a byte-order mark.
  must PASS (would catch a guard that always bites)
    - the committed record's header with no names (the record as shipped,
      and still "empty" after names are added) with the real pubspec
      edited: the empty-record case, stated by the guard.
    - a version-name bump, the post-release record-only change, quoting,
      no build number, numeric order, an indented dependency `version:`.
  must ERROR (exit 2, never a pass)
    - the record file missing (absent is not empty); no version line.

Every expectation checks the guard's verdict TOKEN, not just its exit code:
a Python crash also exits 1, and a crash must not count as a refusal.

Exit codes: 0 every expectation held; 1 one failed; 2 tooling error.
Usage: python3 tools/ios-version-train-check-self-test.py
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GUARD = ROOT / "tools/ios-version-train-check.py"
PUBSPEC = "app/pubspec.yaml"
RECORD = "app/ios/RELEASED_VERSIONS"
ZERO = "0" * 40

# A clean environment: no inherited GIT_DIR / GIT_INDEX_FILE from a hook,
# no global config deciding the branch name or signing.
ENV = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
ENV.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
GIT = ["git", "-c", "user.name=iosrel-self-test", "-c", "user.email=self-test@invalid",
       "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"]


def tooling_error(msg):
    print(f"ios-version-train self-test: TOOLING ERROR: {msg}", file=sys.stderr)
    sys.exit(2)


def independent_version_name(pubspec):
    """The version name as bin/prod-ios-deploy reads it, not as the guard does."""
    proc = subprocess.run(
        ["bash", "-c", "v=$(grep '^version:' \"$1\" | awk '{print $2}'); printf '%s' \"${v%%+*}\"", "_", str(pubspec)],
        capture_output=True, text=True,
    )
    name = proc.stdout
    if proc.returncode != 0 or not re.fullmatch(r"\d+\.\d+\.\d+", name):
        tooling_error(f"could not read the version name from {pubspec} independently (got {name!r})")
    return name


for p in (GUARD, ROOT / PUBSPEC, ROOT / RECORD):
    if not p.is_file():
        tooling_error(f"{p} missing")
REAL_PUBSPEC = (ROOT / PUBSPEC).read_text()
REAL_RECORD = (ROOT / RECORD).read_text()
REAL_NAME = independent_version_name(ROOT / PUBSPEC)
# The committed record's comment header with every version line removed: the
# empty record as shipped. Built from the live file, so the header's own
# comments are proven to parse as "no names", and still an empty record after
# Leo starts appending names (a case keyed to the live record would turn red
# for every PR the day the first name lands).
HEADER = "".join(ln for ln in REAL_RECORD.splitlines(keepends=True) if not ln.split("#", 1)[0].strip())
if not HEADER.strip():
    tooling_error(f"{RECORD} has no comment header to build the empty record from")
if not HEADER.endswith("\n"):
    HEADER += "\n"


def plus(record, *names):
    """Append names as new lines, whether or not `record` ends in a newline."""
    if record and not record.endswith("\n"):
        record += "\n"
    return record + "".join(n + "\n" for n in names)


NON_VERSION_EDIT = "\n# iosrel self-test: a dependency-style edit; the version line is untouched\n"


def pubspec(version_value, extra=""):
    return (
        "name: palateful\n"
        "description: iosrel self-test fixture\n"
        f"version: {version_value}\n\n"
        "environment:\n  sdk: '>=3.7.0 <4.0.0'\n" + extra
    )


INDENTED_DEP = (
    "\ndependencies:\n  some_pkg:\n    hosted: https://pub.example.invalid\n"
    "    version: ^1.0.64\n"
)


def write(root, files):
    for rel, text in files.items():
        p = root / rel
        if text is None:
            if p.exists():
                p.unlink()
            continue
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)


def git(root, *args):
    proc = subprocess.run([*GIT, "-C", str(root), *args], capture_output=True, text=True, env=ENV)
    if proc.returncode != 0:
        tooling_error(f"git {' '.join(args)}: {proc.stderr.strip()}")
    return proc.stdout.strip()


def build_repo(root, base, head):
    """Commit `base`, then `head` on top. Returns the base sha."""
    git(root, "init", "-q")
    write(root, base)
    git(root, "add", "-A")
    git(root, "commit", "-q", "--allow-empty", "-m", "base")
    base_sha = git(root, "rev-parse", "HEAD")
    write(root, head)
    git(root, "add", "-A")
    git(root, "commit", "-q", "--allow-empty", "-m", "head")
    return base_sha


# (label, base files, head files, guard args, expected exit, verdict token, also-must-contain)
# "{base}" in guard args is replaced with the base commit's sha.
B = ["--base", "{base}"]
CASES = [
    # ── must REFUSE: the negative control ───────────────────────────────
    ("NEGATIVE CONTROL: real pubspec, its version name recorded, non-version edit",
     {PUBSPEC: REAL_PUBSPEC, RECORD: plus(REAL_RECORD, REAL_NAME)},
     {PUBSPEC: REAL_PUBSPEC + NON_VERSION_EDIT}, B, 1, "REFUSE train-closed", [REAL_NAME]),
    ("NEGATIVE CONTROL: real pubspec, name recorded in the same change as the edit",
     {PUBSPEC: REAL_PUBSPEC, RECORD: REAL_RECORD},
     {PUBSPEC: REAL_PUBSPEC + NON_VERSION_EDIT, RECORD: plus(REAL_RECORD, REAL_NAME)},
     B, 1, "REFUSE train-closed", [REAL_NAME]),
    ("the repo's habit after a release: 1.0.64+92 -> 1.0.64+93, 1.0.64 recorded",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {PUBSPEC: pubspec("1.0.64+93")}, B, 1, "REFUSE train-closed", ["1.0.64", "1.0.65"]),
    ("lower than the highest released",
     {PUBSPEC: pubspec("1.0.65+95"), RECORD: "1.0.63\n1.0.65\n"},
     {PUBSPEC: pubspec("1.0.64+96")}, B, 1, "REFUSE below-released", ["1.0.65"]),
    ("numeric order, not string order: 1.0.9 is below 1.0.10",
     {PUBSPEC: pubspec("1.0.8+1"), RECORD: "1.0.10\n"},
     {PUBSPEC: pubspec("1.0.9+2")}, B, 1, "REFUSE below-released", []),
    ("quoted version with a YAML comment does not blind it",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {PUBSPEC: pubspec('"1.0.64+93" # rc')}, B, 1, "REFUSE train-closed", []),
    ("unresolvable base (all-zero sha) is judged strictly",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {}, ["--base", ZERO], 1, "REFUSE train-closed", ["no base"]),
    ("no --base and no origin/main is judged strictly",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {}, [], 1, "REFUSE train-closed", ["no base"]),
    ("--assume-changed judges an unchanged pubspec (manual-upload pre-flight)",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {}, B + ["--assume-changed"], 1, "REFUSE train-closed", []),
    ("non-integer version name",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: HEADER},
     {PUBSPEC: pubspec("1.0.65-rc.1+93")}, B, 1, "REFUSE bad-version-name", []),
    ("record shrank",
     {PUBSPEC: pubspec("1.0.65+93"), RECORD: "1.0.64\n"},
     {RECORD: HEADER}, B, 1, "REFUSE record-shrank", ["1.0.64"]),
    ("reflexive fix: delete the line AND bump only the build",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {PUBSPEC: pubspec("1.0.64+93"), RECORD: HEADER}, B, 1, "REFUSE record-shrank", []),
    ("malformed record line",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: HEADER},
     {RECORD: plus(HEADER, "1.0.65+93")}, B, 1, "REFUSE record-malformed", ["drop the +build"]),
    ("record's last line has no trailing newline",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: HEADER + "1.0.64"},
     {PUBSPEC: pubspec("1.0.64+93")}, B, 1, "REFUSE train-closed", []),
    ("record line with an inline comment",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: plus(HEADER, "1.0.64  # approved 2027-01-05")},
     {PUBSPEC: pubspec("1.0.64+93")}, B, 1, "REFUSE train-closed", []),
    ("record saved with a UTF-8 byte-order mark",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "\ufeff1.0.64\n"},
     {PUBSPEC: pubspec("1.0.64+93")}, B, 1, "REFUSE train-closed", []),
    # ── must PASS: would catch a guard that always bites ────────────────
    ("EMPTY RECORD as shipped (header only): real pubspec edited, nothing released",
     {PUBSPEC: REAL_PUBSPEC, RECORD: HEADER},
     {PUBSPEC: REAL_PUBSPEC + NON_VERSION_EDIT}, B, 0, "PASS", ["empty: nothing approved", "changed: yes"]),
    ("version-name bump above the highest released",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {PUBSPEC: pubspec("1.0.65+93")}, B, 0, "PASS", ["changed: yes", "highest 1.0.64"]),
    ("post-release record-only change: pubspec untouched",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: HEADER},
     {RECORD: plus(HEADER, "1.0.64")}, B, 0, "PASS", ["changed: no"]),
    ("quoted version with a comment, open train",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {PUBSPEC: pubspec("'1.0.65+93' # rc")}, B, 0, "PASS", ["version name: 1.0.65 (build 93)"]),
    ("numeric order, not string order: 1.0.10 is above 1.0.9",
     {PUBSPEC: pubspec("1.0.9+1"), RECORD: "1.0.9\n"},
     {PUBSPEC: pubspec("1.0.10+2")}, B, 0, "PASS", []),
    ("version with no build number",
     {PUBSPEC: pubspec("1.0.65+93"), RECORD: "1.0.65\n"},
     {PUBSPEC: pubspec("1.0.66")}, B, 0, "PASS", ["no build number"]),
    ("an indented dependency `version:` is not the app's version",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {PUBSPEC: pubspec("1.0.65+93", INDENTED_DEP)}, B, 0, "PASS", ["version name: 1.0.65"]),
    # ── must ERROR: never a pass ─────────────────────────────────────────
    ("record file missing is not an empty record",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: "1.0.64\n"},
     {PUBSPEC: pubspec("1.0.64+93"), RECORD: None}, B, 2, "ERROR could-not-evaluate", ["not found"]),
    ("no top-level version line",
     {PUBSPEC: pubspec("1.0.64+92"), RECORD: HEADER},
     {PUBSPEC: "name: palateful\n"}, B, 2, "ERROR could-not-evaluate", ["no top-level"]),
]


def main():
    failures = ran = 0
    print(f"ios-version-train self-test — guard {GUARD.relative_to(ROOT)}; "
          f"this repo's version name (read independently): {REAL_NAME}")
    for label, base, head, args, want_rc, token, also in CASES:
        with tempfile.TemporaryDirectory(prefix="iosrel-") as tmp:
            root = Path(tmp)
            base_sha = build_repo(root, base, head)
            argv = [a.replace("{base}", base_sha) for a in args]
            proc = subprocess.run([sys.executable, str(GUARD), *argv], cwd=root,
                                  capture_output=True, text=True, env=ENV)
        ran += 1
        out = proc.stdout + proc.stderr
        last = out.strip().splitlines()[-1] if out.strip() else ""
        problems = []
        if proc.returncode != want_rc:
            problems.append(f"exit {proc.returncode}, expected {want_rc}")
        if not last.startswith(token):
            problems.append(f"verdict line {last!r} does not start with {token!r}")
        problems += [f"output lacks {s!r}" for s in also if s not in out]
        print(f"{'ok  ' if not problems else 'FAIL'} [{want_rc}] {label}")
        for line in out.rstrip().splitlines():
            print(f"         | {line}")
        for p in problems:
            print(f"         ! {p}")
        failures += bool(problems)
    if ran != len(CASES) or ran == 0:
        tooling_error(f"ran {ran} of {len(CASES)} cases")
    print(f"ios-version-train self-test: {ran} cases, {failures} failed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
