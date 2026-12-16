#!/usr/bin/env python3
"""tsnote1 — the Terms of Use may not move until the app can announce a change.

app/web/terms.html §9 promises: "When we make a material change, the app tells
you the next time you open it, with a link to this page." Nothing in the app
can do that yet: pvnote1's notice fires on a privacy-policy version change
only. Leo's decision (2026-12-16, asked by stweb1): make the promise now and
build the mechanism — tsnote1 — before the Terms first change. A precondition
written as a note is a note; this check is the precondition.

Sources:
  - `Effective <date> · Version X.Y`            app/web/terms.html, the line
                                                under the <h1>
  - `Terms of Use vX.Y · Last updated <date>`   the same page's footer
  - `version=` and `effective=`                 tools/terms-notice-pin.txt —
                                                the Terms every account is
                                                taken to have seen, i.e. the
                                                last version the app can
                                                announce a change from

A `TODO(…)` release marker where a date should be reads as `unreleased`.

Exit 0: the page's version and date, header and footer, equal the pin (every
        value printed); or the page is not in this tree yet (stweb1 has not
        landed) — printed as such, and the pin still has to parse.
Exit 1: they differ. The message tells apart the one legitimate move — the
        go-live PR giving v1.0 its first date, which updates the pin in the
        same PR — from a change in the Terms, which needs tsnote1 first.
Exit 2: a source could not be read or parsed — a check that cannot find its
        input must not pass.

When tsnote1 ships it deletes the pin and points this check at the app's and
the server's constants, as tools/privacy-policy-version-check.py does.

`--self-test` builds a scratch tree (the live page when present, else a
fixture carrying the same header and footer lines) and drives this check into
every verdict, printing the red cases: a check that cannot fail is not one.

Usage: python3 tools/terms-version-check.py [--root DIR] [--self-test]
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

PAGE = Path("app/web/terms.html")
PIN = Path("tools/terms-notice-pin.txt")

VERSION = r"(\d+\.\d+)"
UNRELEASED = "unreleased"
# `<p class="effective-date">Effective 18 April 2026 · Version 1.0</p>`
PAGE_HEADER_RE = re.compile(
    r'<p class="effective-date">\s*Effective\s+(?P<date>[^·<]+?)\s*·\s*Version\s+(?P<version>' + VERSION[1:-1] + r")\s*</p>"
)
# `Palateful · Terms of Use v1.0 · Last updated 18 April 2026` — the footer.
PAGE_FOOTER_RE = re.compile(
    r"Terms of Use v(?P<version>" + VERSION[1:-1] + r")\s*·\s*Last updated\s+(?P<date>[^<\n]+?)\s*(?=<|$)", re.M
)
PIN_VERSION_RE = re.compile(r"^version=" + VERSION + r"\s*$", re.M)
PIN_EFFECTIVE_RE = re.compile(r"^effective=(\S.*?)\s*$", re.M)
TODO_MARKER_RE = re.compile(r"^TODO\(")


class Unparseable(Exception):
    pass


def _read(root: Path, rel: Path) -> str:
    path = root / rel
    if not path.is_file():
        raise Unparseable(f"{rel}: not found")
    return path.read_text(encoding="utf-8")


def _one_match(pattern: re.Pattern[str], text: str, rel: Path, what: str) -> re.Match[str]:
    found = list(pattern.finditer(text))
    if not found:
        raise Unparseable(f"{rel}: {what} not found")
    if len(found) > 1:
        raise Unparseable(f"{rel}: {what} appears {len(found)} times; expected once")
    return found[0]


def _date(text: str) -> str:
    text = text.strip()
    return UNRELEASED if TODO_MARKER_RE.match(text) else text


def pin_values(root: Path) -> tuple[str, str]:
    text = _read(root, PIN)
    version = _one_match(PIN_VERSION_RE, text, PIN, "'version=X.Y' line").group(1)
    effective = _date(_one_match(PIN_EFFECTIVE_RE, text, PIN, "'effective=' line").group(1))
    return version, effective


def page_values(root: Path) -> tuple[str, str, str, str]:
    text = _read(root, PAGE)
    header = _one_match(PAGE_HEADER_RE, text, PAGE, "'Effective <date> · Version X.Y' header line")
    footer = _one_match(PAGE_FOOTER_RE, text, PAGE, "'Terms of Use vX.Y · Last updated <date>' footer")
    return header["version"], _date(header["date"]), footer["version"], _date(footer["date"])


def check(root: Path) -> int:
    try:
        pin_version, pin_effective = pin_values(root)
    except Unparseable as exc:
        print(f"terms-version-check: ERROR — {exc}", file=sys.stderr)
        return 2
    if not (root / PAGE).is_file():
        print(
            f"terms-version-check: OK — {PAGE} is not in this tree (stweb1 not landed); "
            f"the pin holds version {pin_version}, effective {pin_effective}, and is "
            "enforced the moment the page lands"
        )
        return 0
    try:
        page_version, page_effective, footer_version, footer_updated = page_values(root)
    except Unparseable as exc:
        print(f"terms-version-check: ERROR — {exc}", file=sys.stderr)
        return 2

    found = {
        f"{PAGE} header version": page_version,
        f"{PAGE} footer version": footer_version,
        f"{PIN} version": pin_version,
        f"{PAGE} header effective": page_effective,
        f"{PAGE} footer last updated": footer_updated,
        f"{PIN} effective": pin_effective,
    }
    width = max(len(k) for k in found)
    for key, value in found.items():
        print(f"  {key.ljust(width)}  {value}")

    versions = sorted({page_version, footer_version, pin_version})
    dates = sorted({page_effective, footer_updated, pin_effective})
    if page_version != footer_version or page_effective != footer_updated:
        print(
            f"terms-version-check: FAIL — {PAGE} disagrees with itself: header says v{page_version} "
            f"effective {page_effective}, footer says v{footer_version} last updated {footer_updated}. "
            "Make them the same before anything else is judged."
        )
        return 1
    if len(versions) == 1 and len(dates) == 1:
        print(f"terms-version-check: OK — Terms of Use v{versions[0]} effective {dates[0]} in page and pin")
        return 0
    if (
        len(versions) == 1
        and pin_effective == UNRELEASED
        and page_effective == footer_updated
        and page_effective != UNRELEASED
    ):
        print(
            f"terms-version-check: FAIL — go-live: {PAGE} v{page_version} now carries its first "
            f"date ({page_effective}) and {PIN} still says {UNRELEASED}. If the text is unchanged "
            f"since the pin, set `effective={page_effective}` in {PIN} in this PR (a first "
            "publication is not a change). If the Terms changed, tsnote1 comes first."
        )
        return 1
    print(
        "terms-version-check: FAIL — the Terms moved "
        f"(version {', '.join(versions)}; date {', '.join(dates)}) but the app cannot tell anyone "
        "(pvnote1's notice covers the privacy policy only). Build tsnote1 "
        "(dev/dev-tsnote1-2026-12-16T10:30-in-app-terms-update-notice.md) first; until it ships, "
        f"{PAGE} stays at version {pin_version}, effective {pin_effective} ({PIN})."
    )
    return 1


# --- self-test --------------------------------------------------------------


def _fixture_page(version: str, effective: str) -> str:
    """A page carrying exactly the two lines the check reads, as terms.html writes them."""
    date_text = "TODO(release): the date this page goes live" if effective == UNRELEASED else effective
    return (
        "<!doctype html>\n<html lang=\"en\">\n<head><title>Terms of Use — Palateful</title></head>\n<body>\n"
        "  <h1>Terms of Use</h1>\n"
        f'  <p class="effective-date">Effective {date_text} · Version {version}</p>\n'
        "  <h2>9. Changes to these terms</h2>\n"
        "  <p>If we change these terms, we update the date and version at the top of this page. "
        "When we make a material change, the app tells you the next time you open it, with a "
        "link to this page.</p>\n"
        '  <p class="footer-meta">\n'
        f"    Palateful · Terms of Use v{version} · Last updated {date_text}\n"
        "  </p>\n</body>\n</html>\n"
    )


def _scratch_tree(page_text: str | None) -> Path:
    scratch = Path(tempfile.mkdtemp(prefix="tsnote1-check-"))
    (scratch / PIN).parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(ROOT / PIN, scratch / PIN)
    if page_text is not None:
        (scratch / PAGE).parent.mkdir(parents=True, exist_ok=True)
        (scratch / PAGE).write_text(page_text, encoding="utf-8")
    return scratch


def _edit(root: Path, rel: Path, fn) -> None:
    path = root / rel
    path.write_text(fn(path.read_text(encoding="utf-8")), encoding="utf-8")


def _run(root: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "-I", str(Path(__file__).resolve()), "--root", str(root)],
        capture_output=True, text=True, check=False,
    )


def _sub_group(pattern: re.Pattern[str], group: str, new: str):
    def fn(text: str) -> str:
        def repl(m: re.Match[str]) -> str:
            start, end = m.span(group)
            return m.group(0)[: start - m.start()] + new + m.group(0)[end - m.start():]
        return pattern.sub(repl, text)
    return fn


def self_test() -> int:
    try:
        pin_version, pin_effective = pin_values(ROOT)
    except Unparseable as exc:
        print(f"self-test: the live pin does not parse ({exc}); fix it before trusting the self-test")
        return 1
    live_page = ROOT / PAGE
    if live_page.is_file():
        if check(ROOT) != 0:
            print("self-test: the live tree already disagrees (above); fix it before trusting the self-test")
            return 1
        base_page = live_page.read_text(encoding="utf-8")
        base_note = "live app/web/terms.html"
    else:
        base_page = _fixture_page(pin_version, pin_effective)
        base_note = "fixture page (app/web/terms.html is not in this tree)"
    print(f"self-test: base is the {base_note}; pin version {pin_version}, effective {pin_effective}")

    major, minor = pin_version.split(".")
    bumped = f"{major}.{int(minor) + 1}"
    first_date = "1 January 2027"
    later_date = "2 February 2027"

    def bump_both(text: str) -> str:
        text = _sub_group(PAGE_HEADER_RE, "version", bumped)(text)
        return _sub_group(PAGE_FOOTER_RE, "version", bumped)(text)

    def bump_header_only(text: str) -> str:
        return _sub_group(PAGE_HEADER_RE, "version", bumped)(text)

    def date_both(new: str):
        def fn(text: str) -> str:
            text = _sub_group(PAGE_HEADER_RE, "date", new)(text)
            return _sub_group(PAGE_FOOTER_RE, "date", new)(text)
        return fn

    def strip_header(text: str) -> str:
        return PAGE_HEADER_RE.sub('<p class="effective-date"></p>', text)

    def pin_bumped(text: str) -> str:
        return PIN_VERSION_RE.sub(f"version={bumped}", text)

    def pin_effective_to(new: str):
        return lambda text: PIN_EFFECTIVE_RE.sub(f"effective={new}", text)

    def pin_without_version(text: str) -> str:
        return PIN_VERSION_RE.sub("# version line removed", text)

    NO_PAGE = object()
    cases = [
        # (name, expected exit, page: base|NO_PAGE, edits as (rel, fn) or ("rm", rel), must_say, must_not_say)
        ("control: page matches pin", 0, base_page, [], "OK", None),
        ("page not in the tree (stweb1 not landed), pin parses", 0, NO_PAGE, [], "not in this tree", None),
        ("page version bumped (header and footer), pin not", 1, base_page, [(PAGE, bump_both)], "cannot tell anyone", None),
        ("go-live: page gets its first date, pin still unreleased", 1, base_page,
         [(PIN, pin_effective_to(UNRELEASED)), (PAGE, date_both(first_date))], "go-live", None),
        ("date moved after go-live, pin not", 1, base_page,
         [(PIN, pin_effective_to(first_date)), (PAGE, date_both(later_date))], "cannot tell anyone", "go-live"),
        ("page header version bumped but footer not", 1, base_page, [(PAGE, bump_header_only)], "disagrees with itself", None),
        ("pin bumped but page not", 1, base_page, [(PIN, pin_bumped)], "FAIL", None),
        ("page has no version header line", 2, base_page, [(PAGE, strip_header)], "ERROR", None),
        ("pin missing", 2, base_page, [("rm", PIN)], "ERROR", None),
        ("pin has no version line", 2, base_page, [(PIN, pin_without_version)], "ERROR", None),
        ("page not in the tree AND pin missing", 2, NO_PAGE, [("rm", PIN)], "ERROR", None),
    ]

    failed = 0
    for name, expected, page, edits, must_say, must_not_say in cases:
        scratch = _scratch_tree(None if page is NO_PAGE else page)
        try:
            for edit in edits:
                if edit[0] == "rm":
                    (scratch / edit[1]).unlink()
                else:
                    _edit(scratch, edit[0], edit[1])
            result = _run(scratch)
        finally:
            shutil.rmtree(scratch, ignore_errors=True)
        output = result.stdout + result.stderr
        ok = result.returncode == expected and must_say in output and (must_not_say is None or must_not_say not in output)
        failed += 0 if ok else 1
        print(f"[{'ok' if ok else 'FAIL'}] {name}: exit {result.returncode} (expected {expected}, saying {must_say!r})")
        if name.startswith("page version bumped") or name.startswith("go-live") or not ok:
            # The red cases' output is printed on every run: this is what the
            # CI step will say on the day someone edits the Terms, seen before
            # it is needed.
            for line in output.rstrip().splitlines():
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
