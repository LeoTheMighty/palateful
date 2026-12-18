#!/usr/bin/env python3
"""pvnote1 — the privacy-policy version is one value in three places.

Policy §9 ("the app tells you the next time you open it") is kept by an in-app
notice whose copy describes one policy version:

  - `kPrivacyPolicyVersion`   app/lib/core/privacy_policy/privacy_policy.dart
  - `PRIVACY_POLICY_VERSION`  libraries/utils/utils/models/user.py
                              (stamped on new accounts; the server refuses to
                              record notice of any other version)
  - `Version X.Y`             app/web/privacy.html — the header line under the
                              title AND the footer ("Privacy Policy vX.Y")

If the page moves and the constants do not, nobody is told. If a constant moves
and the page does not, the notice describes a page that is not live. Nothing at
runtime compares them, so this does, on every PR.

Exit 0: every source parsed and all agree (each value printed).
Exit 1: parsed, but they disagree (each value printed).
Exit 2: a source could not be read or parsed — a check that cannot find its
        input must not pass.

`--self-test` copies the three files to a scratch root, edits one at a time,
and drives this same check into every verdict: a check that cannot fail is not
one. CI runs the self-test before the check (`.github/workflows/ci.yml`).

Usage: python3 tools/privacy-policy-version-check.py [--root DIR] [--self-test]
"""
from __future__ import annotations

import argparse
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

PAGE = Path("app/web/privacy.html")
DART = Path("app/lib/core/privacy_policy/privacy_policy.dart")
PY = Path("libraries/utils/utils/models/user.py")
FILES = (PAGE, DART, PY)

VERSION = r"(\d+\.\d+)"
# `… · Version 1.1</p>` — the effective-date line under the <h1>.
PAGE_HEADER_RE = re.compile(r"·\s*Version\s+" + VERSION + r"\s*<")
# `Palateful · Privacy Policy v1.1 · Last updated …` — the footer.
PAGE_FOOTER_RE = re.compile(r"Privacy Policy v" + VERSION)
DART_RE = re.compile(r"^const String kPrivacyPolicyVersion\s*=\s*'" + VERSION + r"';", re.M)
PY_RE = re.compile(r'^PRIVACY_POLICY_VERSION\s*=\s*"' + VERSION + r'"', re.M)


class Unparseable(Exception):
    pass


class Disagreement(Exception):
    def __init__(self, rel: Path, what: str, values: list[str]):
        super().__init__(f"{rel}: {what} has several values: {', '.join(values)}")


def _read(root: Path, rel: Path) -> str:
    path = root / rel
    if not path.is_file():
        raise Unparseable(f"{rel}: not found")
    return path.read_text(encoding="utf-8")


def _one(pattern: re.Pattern[str], text: str, rel: Path, what: str) -> str:
    found = pattern.findall(text)
    if not found:
        raise Unparseable(f"{rel}: {what} not found")
    distinct = sorted(set(found))
    if len(distinct) > 1:
        # Two different values inside one source is a disagreement, not a
        # parse failure — report it as one so the fix is obvious.
        raise Disagreement(rel, what, distinct)
    return distinct[0]


def versions(root: Path) -> dict[str, str]:
    page = _read(root, PAGE)
    return {
        f"{PAGE} header": _one(PAGE_HEADER_RE, page, PAGE, "'· Version X.Y' header line"),
        f"{PAGE} footer": _one(PAGE_FOOTER_RE, page, PAGE, "'Privacy Policy vX.Y' footer"),
        f"{DART} kPrivacyPolicyVersion": _one(DART_RE, _read(root, DART), DART, "kPrivacyPolicyVersion"),
        f"{PY} PRIVACY_POLICY_VERSION": _one(PY_RE, _read(root, PY), PY, "PRIVACY_POLICY_VERSION"),
    }


def check(root: Path) -> int:
    try:
        found = versions(root)
    except Disagreement as exc:
        print(f"privacy-policy-version-check: FAIL — {exc}")
        return 1
    except Unparseable as exc:
        print(f"privacy-policy-version-check: ERROR — {exc}", file=sys.stderr)
        return 2
    width = max(len(k) for k in found)
    for key, value in found.items():
        print(f"  {key.ljust(width)}  {value}")
    distinct = sorted(set(found.values()))
    if len(distinct) > 1:
        print(
            "privacy-policy-version-check: FAIL — the policy version differs "
            f"between sources ({', '.join(distinct)}). Bump all of them in the "
            "PR that changes the policy (and kPrivacyPolicyWhatChanged)."
        )
        return 1
    print(f"privacy-policy-version-check: OK — version {distinct[0]} in every source")
    return 0


# --- self-test --------------------------------------------------------------


def _scratch_copy() -> Path:
    scratch = Path(tempfile.mkdtemp(prefix="pvnote1-check-"))
    for rel in FILES:
        dest = scratch / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(ROOT / rel, dest)
    return scratch


def _edit(root: Path, rel: Path, fn) -> None:
    path = root / rel
    path.write_text(fn(path.read_text(encoding="utf-8")), encoding="utf-8")


def _run(root: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "-I", str(Path(__file__).resolve()), "--root", str(root)],
        capture_output=True, text=True, check=False,
    )


def self_test() -> int:
    live = versions(ROOT)
    current = sorted(set(live.values()))
    if len(current) != 1:
        print("self-test: the live tree already disagrees; fix it before trusting the self-test:")
        for key, value in live.items():
            print(f"  {key}: {value}")
        return 1
    (current,) = current
    major, minor = current.split(".")
    bumped = f"{major}.{int(minor) + 1}"
    older = f"{major}.{int(minor) - 1}" if int(minor) > 0 else f"{int(major) - 1}.9"

    def page_all(text: str) -> str:
        text = PAGE_HEADER_RE.sub(lambda m: m.group(0).replace(m.group(1), bumped), text)
        return PAGE_FOOTER_RE.sub(f"Privacy Policy v{bumped}", text)

    def page_header_only(text: str) -> str:
        return PAGE_HEADER_RE.sub(lambda m: m.group(0).replace(m.group(1), bumped), text)

    def page_without_header(text: str) -> str:
        return PAGE_HEADER_RE.sub("· <", text)

    def dart_older(text: str) -> str:
        return DART_RE.sub(f"const String kPrivacyPolicyVersion = '{older}';", text)

    def py_older(text: str) -> str:
        return PY_RE.sub(f'PRIVACY_POLICY_VERSION = "{older}"', text)

    def dart_without_pin(text: str) -> str:
        return DART_RE.sub("// pin removed", text)

    cases = [
        # (name, expected exit, edits as (rel, fn) or ("rm", rel))
        ("control: untouched copies agree", 0, []),
        ("page bumped, constants not", 1, [(PAGE, page_all)]),
        ("app constant lags the page", 1, [(DART, dart_older)]),
        ("server constant lags the page", 1, [(PY, py_older)]),
        ("page header bumped but footer not", 1, [(PAGE, page_header_only)]),
        ("page has no version header line", 2, [(PAGE, page_without_header)]),
        ("app pin missing", 2, [(DART, dart_without_pin)]),
        ("server model missing", 2, [("rm", PY)]),
    ]

    failed = 0
    for name, expected, edits in cases:
        scratch = _scratch_copy()
        try:
            for edit in edits:
                if edit[0] == "rm":
                    (scratch / edit[1]).unlink()
                else:
                    _edit(scratch, edit[0], edit[1])
            result = _run(scratch)
        finally:
            shutil.rmtree(scratch, ignore_errors=True)
        ok = result.returncode == expected
        failed += 0 if ok else 1
        print(f"[{'ok' if ok else 'FAIL'}] {name}: exit {result.returncode} (expected {expected})")
        if name.startswith("page bumped") or not ok:
            # Always show the disagreement case's output: this is what a red
            # CI step will look like, pasted here so it is seen before it is
            # needed.
            for line in (result.stdout + result.stderr).rstrip().splitlines():
                print(f"       | {line}")
    print("self-test:", "FAIL" if failed else "OK", f"({len(cases) - failed}/{len(cases)} cases behaved)")
    return 1 if failed else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", type=Path, default=ROOT, help="repo root (default: this checkout)")
    ap.add_argument("--self-test", action="store_true", help="drive the check into every verdict")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    return check(args.root.resolve())


if __name__ == "__main__":
    sys.exit(main())
