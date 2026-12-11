#!/usr/bin/env python3
"""iosrel — the App Store version-train guard.

Once Apple approves an App Store version, App Store Connect refuses new
builds that reuse its version name ("train closed", ITMS-90186), and every
later version must be higher than the last approved one (ITMS-90062). The
repo's habit is to bump only the build number (1.0.64+89 ... +92), which
stops working at the first App Store release. Any change to app/pubspec.yaml
on main fires Xcode Cloud (docs/DEPLOYMENT.md), so a PR that edits that file
while its version name is closed fires a build that is refused at upload,
and that refusal is visible only in App Store Connect.

This guard reads the committed record of approved version names,
app/ios/RELEASED_VERSIONS (written by Leo's release step), and refuses:

  train-closed     app/pubspec.yaml changed and its version name is recorded.
  below-released   app/pubspec.yaml changed and its version name is lower
                   than the highest recorded one.
  bad-version-name app/pubspec.yaml changed and its version name is not
                   MAJOR.MINOR.PATCH integers (App Store Connect rejects it).
  record-shrank    a name in the base's record is missing from this one.
                   A version that shipped cannot un-ship; deleting its line
                   is the reflexive way to turn this guard green.
  record-malformed a record line is not MAJOR.MINOR.PATCH.

"Changed" means `git diff <base> -- app/pubspec.yaml` is non-empty: ANY
edit, not just the version line, because Xcode Cloud's start condition is
any change to the file (c1d17843, a dependency-only edit, fired a build).

An EMPTY record (no names; comments and blank lines only) passes every
pubspec change: nothing has been approved, so every version name is open.
That is the record's starting state, and it is exactly why this guard is
worthless without its negative control
(tools/ios-version-train-check-self-test.py, and the "Negative control"
step of ci.yml's ios-version-train job). A MISSING record is not empty: it
exits 2, so renaming or deleting the file cannot read as "nothing released".

Base resolution:
  --base SHA        the PR's base sha, or the push's `before` sha in CI.
  (no --base)       merge-base of HEAD and origin/main, for local runs.
  --assume-changed  skip the diff and judge the version name as if a build
                    were about to fire (the pre-flight for a manual upload
                    with bin/prod-ios-deploy).
  If the base cannot be resolved (all-zero sha, unknown object, no
  origin/main), the guard assumes app/pubspec.yaml changed: an unknown
  base is judged strictly, never waved through. The grow-only check needs a
  base and says "not checked" when there is none.

Usage:
  python3 tools/ios-version-train-check.py [--base SHA] [--assume-changed]
                                           [--record PATH]
  --record overrides the record path; it exists for the negative control.

Exit codes:
  0  pass
  1  refused (a reason above; the last line starts "REFUSE <reason>")
  2  could not evaluate (no repo, no pubspec version line, missing record,
     git failure, or an unexpected error). The last line starts "ERROR".
"""
import argparse
import re
import subprocess
import sys
from pathlib import Path

PUBSPEC = "app/pubspec.yaml"
RECORD = "app/ios/RELEASED_VERSIONS"
NAME_RE = re.compile(r"(\d+)\.(\d+)\.(\d+)")
# Top-level key only: a column-0 `version:`. Indented keys (dependency
# constraints) and comments never match.
VERSION_LINE_RE = re.compile(r"^version:[ \t]*(.*?)[ \t]*$")
ZERO_SHA = re.compile(r"0+")


class Refuse(Exception):
    def __init__(self, reason, detail):
        super().__init__(detail)
        self.reason = reason
        self.detail = detail


class CannotEvaluate(Exception):
    pass


def git(root, *args, check=True):
    proc = subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True)
    if check and proc.returncode != 0:
        raise CannotEvaluate(f"git {' '.join(args)} failed ({proc.returncode}): {proc.stderr.strip()}")
    return proc


def as_tuple(name):
    m = NAME_RE.fullmatch(name)
    return tuple(int(g) for g in m.groups()) if m else None


def show(t):
    return ".".join(str(n) for n in t)


def pubspec_version(text):
    """(version name, build number or None) from pubspec text."""
    hits = [m.group(1) for line in text.splitlines() if (m := VERSION_LINE_RE.match(line))]
    if not hits:
        raise CannotEvaluate(f"{PUBSPEC} has no top-level `version:` line")
    if len(hits) > 1:
        raise CannotEvaluate(f"{PUBSPEC} has {len(hits)} top-level `version:` lines")
    value = hits[0]
    # Strip a trailing YAML comment, then optional quotes.
    value = re.sub(r"[ \t]+#.*$", "", value).strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
        value = value[1:-1].strip()
    if not value:
        raise CannotEvaluate(f"{PUBSPEC} `version:` is empty")
    name, _, build = value.partition("+")
    return name, (build or None)


def parse_record(text, strict):
    """{version tuple: first line number}. strict=False skips bad lines (the
    base's record: its malformations are not this change's fault)."""
    names, errors = {}, []
    for lineno, raw in enumerate(text.splitlines(), 1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        t = as_tuple(line)
        if t is None:
            hint = " (drop the +build part)" if "+" in line else ""
            errors.append(f"{RECORD}:{lineno}: {line!r} is not MAJOR.MINOR.PATCH{hint}")
            continue
        names.setdefault(t, lineno)
    if strict and errors:
        raise Refuse("record-malformed", "; ".join(errors))
    return names


def resolve_base(root, base_arg):
    """(sha or None, how it was chosen)."""
    if base_arg is not None:
        if not base_arg or ZERO_SHA.fullmatch(base_arg):
            return None, f"--base {base_arg or '(empty)'} is not a commit"
        proc = git(root, "rev-parse", "--verify", "--quiet", f"{base_arg}^{{commit}}", check=False)
        if proc.returncode != 0:
            return None, f"--base {base_arg} does not resolve in this clone"
        return proc.stdout.strip(), f"--base {base_arg[:12]}"
    proc = git(root, "merge-base", "HEAD", "origin/main", check=False)
    if proc.returncode != 0:
        return None, "no --base and no merge-base with origin/main"
    return proc.stdout.strip(), "merge-base(HEAD, origin/main)"


def evaluate(root, base_arg, assume_changed, record_path, lines):
    """Appends what it read to `lines` as it goes, so a refusal still shows
    the base, the record and the version name it was judged on."""

    pub_path = root / PUBSPEC
    if not pub_path.is_file():
        raise CannotEvaluate(f"{PUBSPEC} not found under {root}")
    name, build = pubspec_version(pub_path.read_text(encoding="utf-8-sig"))

    rec_path = Path(record_path) if record_path else root / RECORD
    if not rec_path.is_file():
        raise CannotEvaluate(
            f"record {rec_path} not found. A missing record is not an empty one: "
            f"restore {RECORD} (an empty record is a file with no version lines)."
        )
    released = parse_record(rec_path.read_text(encoding="utf-8-sig"), strict=True)

    base, base_how = resolve_base(root, base_arg)
    lines.append(f"base: {base_how}" + (f" -> {base[:12]}" if base else " -> none"))

    # Grow-only: every name the base recorded must still be recorded.
    if base is None:
        lines.append("record grow-only: not checked (no base)")
    else:
        exists = git(root, "cat-file", "-e", f"{base}:{RECORD}", check=False).returncode == 0
        base_text = git(root, "show", f"{base}:{RECORD}").stdout.lstrip("\ufeff") if exists else ""
        base_released = parse_record(base_text, strict=False)
        gone = sorted(set(base_released) - set(released))
        if gone:
            raise Refuse(
                "record-shrank",
                f"{', '.join(show(t) for t in gone)} recorded at base but missing now. "
                f"A released version cannot un-ship; restore the line. A typo'd entry is "
                f"fixed by bumping past it, not by deleting it.",
            )
        lines.append(f"record grow-only: ok ({len(base_released)} at base, {len(released)} now)")

    # Did this change touch app/pubspec.yaml?
    if assume_changed:
        changed, why = True, "assumed (--assume-changed)"
    elif base is None:
        changed, why = True, "assumed (no base: judged strictly)"
    else:
        rc = git(root, "diff", "--quiet", base, "--", PUBSPEC, check=False).returncode
        if rc not in (0, 1):
            raise CannotEvaluate(f"git diff --quiet {base[:12]} -- {PUBSPEC} exited {rc}")
        changed, why = (rc == 1), ("yes" if rc == 1 else "no")
    lines.append(f"{PUBSPEC} changed: {why}")

    top = max(released) if released else None
    lines.append(
        f"record: {len(released)} released"
        + (f", highest {show(top)}" if top else " (empty: nothing approved, every version name is open)")
    )
    lines.append(f"pubspec version name: {name}" + (f" (build {build})" if build else " (no build number)"))

    if not changed:
        lines.append("no build fires from this change, so the version name is not judged")
        return

    t = as_tuple(name)
    if t is None:
        raise Refuse(
            "bad-version-name",
            f"{PUBSPEC} version name {name!r} is not MAJOR.MINOR.PATCH integers; "
            f"App Store Connect will not accept it",
        )
    if t in released:
        raise Refuse(
            "train-closed",
            f"version name {name} is recorded as released ({rec_path.name} line {released[t]}), "
            f"so App Store Connect has closed its train and will refuse the build. Bump the version name above "
            f"{show(top)} (e.g. {top[0]}.{top[1]}.{top[2] + 1}), not just the build number.",
        )
    if top is not None and t < top:
        raise Refuse(
            "below-released",
            f"version name {name} is lower than the highest released, {show(top)}. "
            f"App Store Connect requires a version higher than the last approved one.",
        )


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--base")
    ap.add_argument("--assume-changed", action="store_true")
    ap.add_argument("--record")
    args = ap.parse_args(argv)

    lines = []
    try:
        top = git(Path.cwd(), "rev-parse", "--show-toplevel").stdout.strip()
        evaluate(Path(top), args.base, args.assume_changed, args.record, lines)
        verdict, rc = "PASS ios-version-train", 0
    except Refuse as r:
        verdict, rc = f"REFUSE {r.reason}: {r.detail}", 1
    except CannotEvaluate as e:
        verdict, rc = f"ERROR could-not-evaluate: {e}", 2
    except Exception as e:  # a crash must not read as a refusal (exit 1)
        verdict, rc = f"ERROR unexpected: {type(e).__name__}: {e}", 2
    for line in lines:
        print(f"  {line}")
    print(verdict)
    return rc


if __name__ == "__main__":
    sys.exit(main())
