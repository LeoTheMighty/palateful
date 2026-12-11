#!/usr/bin/env python3
"""Served web pages check (stweb1, pvpol1): /privacy, /support, /terms, /delete-account.

WHY THIS EXISTS
---------------
palateful.app is a Flutter SPA on Cloudflare Pages. Pages serves `index.html`
with HTTP 200 for every path it has no file for, so a missing page is a soft
404: measured 2026-12-11, `/support`, `/terms` and a made-up path all returned
200 with bytes identical to `/`. The deploy smoke this replaces asserted only
the status code of `/privacy`, which is a check that cannot fail: it would
have stayed green with `privacy.html` deleted.

And Cloudflare's Email Address Obfuscation rewrote every `mailto:` on the live
`/privacy` into `/cdn-cgi/l/email-protection` plus JavaScript: the raw HTML
contained the contact address zero times. A store crawler or reviewer reading
the page without JavaScript sees no way to reach us. Cloudflare's documented
per-snippet opt-out is `<!--email_off-->...<!--/email_off-->`.

So a page counts as served only if the response carries that page's own
marker, `<meta name="palateful-page" content="<id>">`, and the contact address
in plain text.

MODES
-----
  static [--web-dir DIR] [--android-md FILE]
      PR-time, offline. For each page file: exactly one own marker; no other
      page's marker anywhere in DIR (index.html carrying a marker would make
      the live check vacuous, because the SPA fallback would then satisfy it);
      every email address is the pinned contact address and sits inside an
      email_off span; no unsigned `TODO(` remains (Leo signs the text off
      before it is served); no internal link points at a path with no page
      (it would land on the SPA shell); and no HTML comment quotes `<!--`
      (the quote's `-->` ends the comment and the rest renders as text).

  live BASE_URL [--page PATH=ID ...] [--attempts N] [--sleep S]
      Deploy-time. GETs each page and requires: HTTP 200, the page's marker,
      the contact address in plain text, and no Cloudflare obfuscation
      artefacts. Retries the whole page on any failure (edge propagation).
      `--page` replaces the page table, which is how the negative control
      points the check at a path that must fail.

The contact address is read from ANDROID.md's pinned table row, the single
source the store forms are filled from, so the pages cannot drift from it
without failing here.

Exit codes: 0 every check passed; 1 at least one check failed; 2 the check
could not look (missing ANDROID.md pin, bad arguments): never green.

Proof it can tell the cases apart: tools/web-pages-check-self-test.py.
"""
import argparse
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# The page table. One row per page that must exist on palateful.app as a real
# page. /delete-account (pvpol1) is linked from the app's deletion-unavailable
# message (PR #152) and is Play's account-deletion URL, so a soft 404 there
# is as bad as one at /privacy.
PAGES = [
    # (URL path, file under app/web/, marker id)
    ("/privacy", "privacy.html", "privacy"),
    ("/support", "support.html", "support"),
    ("/terms", "terms.html", "terms"),
    ("/delete-account", "delete-account.html", "delete-account"),
]

MARKER_RE = re.compile(r'<meta\s+name="palateful-page"\s+content="([^"]*)"\s*/?>')
EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}")
EMAIL_OFF_RE = re.compile(r"<!--email_off-->(.*?)<!--/email_off-->", re.S)
CF_ARTEFACTS = ("/cdn-cgi/l/email-protection", "__cf_email__", "[email&#160;protected]", "[email protected]")
PIN_RE = re.compile(r"^\|\s*\*\*Developer contact email\*\*\s*\|\s*`([^`]+)`\s*\|", re.M)


def marker(page_id):
    return f'<meta name="palateful-page" content="{page_id}">'


def pinned_email(android_md):
    try:
        text = Path(android_md).read_text(encoding="utf-8")
    except OSError as exc:
        print(f"web-pages-check: cannot read {android_md}: {exc}", file=sys.stderr)
        return None
    found = PIN_RE.findall(text)
    if len(found) != 1:
        print(
            f"web-pages-check: expected exactly one '| **Developer contact email** | `...` |' row "
            f"in {android_md}, found {len(found)}",
            file=sys.stderr,
        )
        return None
    return found[0]


def line_of(text, index):
    return text.count("\n", 0, index) + 1


def check_static(web_dir, email):
    failures = []
    page_ids = {pid for _, _, pid in PAGES}
    owner = {pid: fname for _, fname, pid in PAGES}
    served_paths = {path for path, fname, _ in PAGES if (Path(web_dir) / fname).is_file()}

    # No page's marker may appear in any file other than that page's own:
    # above all not index.html, which is what the SPA fallback serves.
    html_files = sorted(p for p in Path(web_dir).rglob("*.html") if p.is_file())
    for path in html_files:
        rel = path.relative_to(web_dir).as_posix()
        text = path.read_text(encoding="utf-8")
        for m in MARKER_RE.finditer(text):
            pid = m.group(1)
            if pid not in page_ids:
                failures.append(f"{rel}:{line_of(text, m.start())}: unknown page marker {pid!r} (add it to PAGES)")
            elif owner[pid] != rel:
                failures.append(
                    f"{rel}:{line_of(text, m.start())}: carries the {pid!r} marker, which belongs to {owner[pid]} "
                    f"only; a marker outside its page makes the live check pass on the wrong response"
                )

    for _, fname, pid in PAGES:
        path = Path(web_dir) / fname
        if not path.is_file():
            failures.append(f"{fname}: missing (Pages would serve the SPA shell with 200 at this path)")
            continue
        text = path.read_text(encoding="utf-8")

        own = [m for m in MARKER_RE.finditer(text) if m.group(1) == pid]
        if len(own) != 1:
            failures.append(f"{fname}: expected exactly one {marker(pid)}, found {len(own)}")

        addresses = [(m.group(0), m.start()) for m in EMAIL_RE.finditer(text)]
        if not any(addr == email for addr, _ in addresses):
            failures.append(f"{fname}: contact address {email} does not appear (ANDROID.md pins it)")
        for addr, pos in addresses:
            if addr != email:
                failures.append(
                    f"{fname}:{line_of(text, pos)}: address {addr} differs from the pinned contact {email} (ANDROID.md)"
                )

        # Balanced, non-nested email_off spans, and no address outside one.
        opens, closes = text.count("<!--email_off-->"), text.count("<!--/email_off-->")
        if opens != closes:
            failures.append(f"{fname}: {opens} <!--email_off--> vs {closes} <!--/email_off-->")
        for span in EMAIL_OFF_RE.finditer(text):
            if "<!--email_off-->" in span.group(1):
                failures.append(f"{fname}:{line_of(text, span.start())}: nested <!--email_off-->")
        outside = EMAIL_OFF_RE.sub(lambda m: "\n" * m.group(0).count("\n"), text)
        for m in EMAIL_RE.finditer(outside):
            failures.append(
                f"{fname}:{line_of(outside, m.start())}: {m.group(0)} is outside <!--email_off-->; "
                f"Cloudflare will replace it with JavaScript"
            )

        for m in re.finditer(r"TODO\(", text):
            failures.append(
                f"{fname}:{line_of(text, m.start())}: unsigned TODO( in a served page; "
                f"Leo resolves it before this page merges"
            )

        # A comment that quotes `<!--x-->` ends at the quote's `-->`, and the
        # rest of it renders as page text.
        for m in re.finditer(r"<!--(.*?)-->", text, re.S):
            if "<!--" in m.group(1):
                failures.append(f"{fname}:{line_of(text, m.start())}: HTML comment contains '<!--'; it ends early")

        # A link to a path with no page is a link to the SPA shell: the soft
        # 404 this check exists for.
        for m in re.finditer(r'href="(?:https://palateful\.app)?(/[^"#?]*)', text):
            target = m.group(1)
            if target == "/" or target in served_paths:
                continue
            rel_target = target.strip("/")
            if target.startswith("//") or (Path(web_dir) / rel_target).is_file() \
                    or (Path(web_dir) / (rel_target + ".html")).is_file():
                continue
            failures.append(
                f"{fname}:{line_of(text, m.start())}: links to {target}, which has no page here "
                f"(Pages would serve the SPA shell); add the page to PAGES or drop the link"
            )

    for f in failures:
        print(f"FAIL {f}")
    if failures:
        print(f"web-pages-check: static FAIL ({len(failures)} problem(s) in {web_dir})")
        return 1
    print(f"web-pages-check: static OK ({len(PAGES)} page(s), contact {email})")
    return 0


def fetch(url, timeout):
    """GET with curl, the client the status-only smoke proved Cloudflare lets
    through from GitHub's runners; a less familiar client risks a Browser
    Integrity Check challenge and a red deploy for the wrong reason. No -f:
    a 404 or 500 body and status are reported, not hidden behind an exit."""
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "body"
        proc = subprocess.run(
            ["curl", "-sS", "-L", "--max-time", str(timeout), "-o", str(out), "-w", "%{http_code}", url],
            capture_output=True,
            text=True,
        )
        if proc.returncode != 0:
            return None, "", f"curl exit {proc.returncode}: {proc.stderr.strip()}"
        body = out.read_text(encoding="utf-8", errors="replace") if out.exists() else ""
        return int(proc.stdout.strip() or 0), body, None


def live_problems(status, body, err, page_id, email):
    if err is not None:
        return [f"request failed: {err}"]
    problems = []
    if status != 200:
        problems.append(f"HTTP {status}, want 200")
    found = MARKER_RE.findall(body)
    if found.count(page_id) != 1:
        shown = ", ".join(repr(x) for x in found) or "none"
        problems.append(f"page marker {page_id!r} not found exactly once (markers present: {shown}); "
                        f"this is not the {page_id} page, e.g. the SPA shell")
    if email not in body:
        problems.append(f"contact address {email} absent from the raw HTML")
    hits = [a for a in CF_ARTEFACTS if a in body]
    if hits:
        problems.append(f"Cloudflare email obfuscation present ({', '.join(hits)})")
    return problems


def check_live(base, pages, email, attempts, sleep_s, timeout):
    base = base.rstrip("/")
    failed = 0
    for path, page_id in pages:
        url = base + path
        for attempt in range(1, attempts + 1):
            status, body, err = fetch(url, timeout)
            problems = live_problems(status, body, err, page_id, email)
            if not problems:
                print(f"PASS {url} [{page_id}] on attempt {attempt}: HTTP 200, marker, contact in plain text")
                break
            print(f"     {url} [{page_id}] attempt {attempt}/{attempts}: " + "; ".join(problems))
            if attempt < attempts:
                time.sleep(sleep_s)
        else:
            failed += 1
            print(f"FAIL {url} [{page_id}] after {attempts} attempt(s)")
    if failed:
        print(f"web-pages-check: live FAIL ({failed} of {len(pages)} page(s) at {base})")
        return 1
    print(f"web-pages-check: live OK ({len(pages)} page(s) at {base})")
    return 0


def parse_page(spec):
    path, sep, page_id = spec.partition("=")
    if not sep or not path.startswith("/") or not page_id:
        raise argparse.ArgumentTypeError(f"--page wants PATH=ID with PATH starting '/', got {spec!r}")
    return path, page_id


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--android-md", default=str(ROOT / "ANDROID.md"))
    sub = ap.add_subparsers(dest="mode", required=True)
    st = sub.add_parser("static")
    st.add_argument("--web-dir", default=str(ROOT / "app/web"))
    lv = sub.add_parser("live")
    lv.add_argument("base_url")
    lv.add_argument("--page", action="append", type=parse_page, default=None)
    lv.add_argument("--attempts", type=int, default=3)
    lv.add_argument("--sleep", type=float, default=10.0)
    lv.add_argument("--timeout", type=float, default=20.0)
    try:
        args = ap.parse_args(argv)
    except SystemExit as exc:
        return 2 if exc.code else 0

    email = pinned_email(args.android_md)
    if email is None:
        return 2
    if args.mode == "static":
        if not Path(args.web_dir).is_dir():
            print(f"web-pages-check: {args.web_dir} is not a directory", file=sys.stderr)
            return 2
        return check_static(args.web_dir, email)
    if args.attempts < 1:
        print("web-pages-check: --attempts must be >= 1", file=sys.stderr)
        return 2
    if shutil.which("curl") is None:
        print("web-pages-check: curl not found", file=sys.stderr)
        return 2
    pages = args.page or [(path, pid) for path, _, pid in PAGES]
    return check_live(args.base_url, pages, email, args.attempts, args.sleep, args.timeout)


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as exc:  # could not look: never report it as a verdict
        print(f"web-pages-check: internal error, no verdict: {exc!r}", file=sys.stderr)
        sys.exit(2)
