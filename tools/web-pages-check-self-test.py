#!/usr/bin/env python3
"""Self-test for tools/web-pages-check.py (stweb1).

A check that is green today proves nothing: the status-code smoke it replaces
was green every day, including against pages that did not exist. So this
drives both modes into every verdict on purpose.

The live mode runs against a local server that behaves like Cloudflare Pages
in the two ways that matter here, both measured on palateful.app 2026-12-11:

  - `/x` serves `x.html` if it exists; any other path serves `index.html`
    with HTTP 200 (the SPA fallback that makes a missing page a soft 404);
  - optionally, Email Address Obfuscation: every address outside an
    `<!--email_off-->` span becomes a `/cdn-cgi/l/email-protection` link and
    a `__cf_email__` span, as on the live /privacy.

It serves a copy of the real `app/web/`, so the positive control also proves
the shipped pages carry their markers and a plain-text contact address. What
it cannot prove is that the real Cloudflare honours `email_off` for a Pages
site; only the deploy-time run against palateful.app can, and it does.

Usage: python3 tools/web-pages-check-self-test.py   (no network, no deps)
Exit:  0 every case behaved, 1 any case did not.
"""
import http.server
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHECK = ROOT / "tools/web-pages-check.py"


def _page_table():
    """The check's own PAGES table, so the positive control's page count
    follows the table instead of pinning today's length (a pinned count
    goes stale the day a page is added, and then fails for the wrong
    reason)."""
    import importlib.util
    spec = importlib.util.spec_from_file_location("web_pages_check", CHECK)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.PAGES


PAGES = _page_table()
WEB = ROOT / "app/web"
ANDROID_MD = ROOT / "ANDROID.md"

EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}")
EMAIL_OFF_RE = re.compile(r"(<!--email_off-->.*?<!--/email_off-->)", re.S)


def cloudflare_obfuscate(html):
    """Rewrite addresses outside email_off spans the way Cloudflare does."""
    parts = EMAIL_OFF_RE.split(html)
    out = []
    for i, part in enumerate(parts):
        if i % 2 == 1:  # an email_off span: left alone
            out.append(part)
            continue
        part = re.sub(r'href="mailto:[^"]*"', 'href="/cdn-cgi/l/email-protection#6408010b0a0d00"', part)
        part = EMAIL_RE.sub(
            '<span class="__cf_email__" data-cfemail="6408010b0a0d00">[email&#160;protected]</span>', part
        )
        out.append(part)
    return "".join(out)


class PagesLike:
    """A local stand-in for Cloudflare Pages serving one directory."""

    def __init__(self, root, obfuscate=False, status_for=None, shell_first=0):
        self.root = Path(root)
        self.obfuscate = obfuscate
        self.status_for = status_for or {}
        self.shell_first = shell_first  # serve the SPA shell for the first N requests (propagation lag)
        self.requests = 0
        outer = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_GET(self):
                outer.requests += 1
                path = self.path.split("?", 1)[0]
                if path in outer.status_for:
                    return self.reply(outer.status_for[path], "<html>error</html>")
                shell = outer.root / "index.html"
                target = shell
                if outer.requests > outer.shell_first and path != "/":
                    candidate = outer.root / (path.strip("/") + ".html")
                    if candidate.is_file():
                        target = candidate
                body = target.read_text(encoding="utf-8")
                if outer.obfuscate:
                    body = cloudflare_obfuscate(body)
                self.reply(200, body)

            def reply(self, status, body):
                data = body.encode("utf-8")
                self.send_response(status)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}"

    def __enter__(self):
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        return self

    def __exit__(self, *exc):
        self.server.shutdown()
        self.server.server_close()


def run_check(*args, android_md=ANDROID_MD):
    proc = subprocess.run(
        [sys.executable, str(CHECK), "--android-md", str(android_md), *args],
        capture_output=True,
        text=True,
    )
    return proc.returncode, proc.stdout + proc.stderr


results = []


def case(name, got_rc, out, want_rc, want_text=None):
    ok = got_rc == want_rc and (want_text is None or want_text in out)
    results.append(ok)
    print(f"{'ok  ' if ok else 'FAIL'} {name}: exit {got_rc} (want {want_rc})"
          + (f", output mentions {want_text!r}" if want_text else ""))
    if not ok:
        print("     --- check output ---")
        for line in out.rstrip().splitlines():
            print(f"     {line}")


def sandbox(tmp, name):
    """A copy of app/web as it will be when it merges: unsigned TODO(
    markers neutralised, so the static positive control does not depend on
    sign-off; the real tree is checked by its own CI step."""
    dst = Path(tmp) / name
    shutil.copytree(WEB, dst)
    for page in dst.glob("*.html"):
        page.write_text(page.read_text(encoding="utf-8").replace("TODO(", "SIGNED("), encoding="utf-8")
    return dst


def edit(path, old, new, count=1):
    text = path.read_text(encoding="utf-8")
    assert old in text, f"self-test fixture drift: {old!r} not in {path}"
    path.write_text(text.replace(old, new, count), encoding="utf-8")


def closed_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def main():
    tmp = tempfile.mkdtemp(prefix="web-pages-self-test-")
    try:
        email = re.search(r"\*\*Developer contact email\*\*\s*\|\s*`([^`]+)`", ANDROID_MD.read_text()).group(1)

        print("== live mode")
        with PagesLike(WEB) as srv:
            rc, out = run_check("live", srv.url, "--sleep", "0")
            case("positive control: the real app/web pages", rc, out, 0, f"live OK ({len(PAGES)} page(s)")
            rc, out = run_check("live", srv.url, "--page", "/=privacy", "--attempts", "1")
            case("negative control: `/` (the SPA shell) claimed as privacy", rc, out, 1, "not found exactly once")
            rc, out = run_check("live", srv.url, "--page", "/no-such-page=terms", "--attempts", "1")
            case("a path with no file: SPA fallback, 200", rc, out, 1, "markers present: none")
            rc, out = run_check("live", srv.url, "--page", "/support=terms", "--attempts", "1")
            case("the wrong real page at a path", rc, out, 1, "markers present: 'support'")

        gone = sandbox(tmp, "no-support")
        (gone / "support.html").unlink()
        with PagesLike(gone) as srv:
            rc, out = run_check("live", srv.url, "--attempts", "2", "--sleep", "0")
            case("support.html not deployed: /support is a soft 404", rc, out, 1, "FAIL " + srv.url + "/support")

        # pvpol1: the app's deletion-unavailable message sends people to
        # /delete-account, so its row must bite on its own.
        no_del = sandbox(tmp, "no-delete-account")
        (no_del / "delete-account.html").unlink()
        with PagesLike(no_del) as srv:
            rc, out = run_check("live", srv.url, "--attempts", "1")
            case("delete-account.html not deployed: /delete-account is a soft 404", rc, out, 1,
                 "FAIL " + srv.url + "/delete-account")

        with PagesLike(WEB, obfuscate=True) as srv:
            rc, out = run_check("live", srv.url, "--attempts", "1")
            case("Cloudflare obfuscation, addresses inside email_off", rc, out, 0, "live OK")

        bare = sandbox(tmp, "no-email-off")
        for page in bare.glob("*.html"):
            page.write_text(
                page.read_text(encoding="utf-8").replace("<!--email_off-->", "").replace("<!--/email_off-->", ""),
                encoding="utf-8",
            )
        with PagesLike(bare, obfuscate=True) as srv:
            rc, out = run_check("live", srv.url, "--page", "/privacy=privacy", "--attempts", "1")
            case("Cloudflare obfuscation, no email_off (today's live /privacy)", rc, out, 1, "obfuscation present")

        with PagesLike(WEB, status_for={"/terms": 404}) as srv:
            rc, out = run_check("live", srv.url, "--attempts", "1")
            case("HTTP 404", rc, out, 1, "HTTP 404")
        with PagesLike(WEB, status_for={"/privacy": 500}) as srv:
            rc, out = run_check("live", srv.url, "--attempts", "1")
            case("HTTP 500", rc, out, 1, "HTTP 500")

        rc, out = run_check("live", f"http://127.0.0.1:{closed_port()}", "--attempts", "1", "--timeout", "3")
        case("nothing listening", rc, out, 1, "request failed")

        with PagesLike(WEB, shell_first=1) as srv:
            rc, out = run_check("live", srv.url, "--attempts", "2", "--sleep", "0")
            case("propagation lag: shell first, real page on retry", rc, out, 0, "on attempt 2")
        with PagesLike(WEB, shell_first=10) as srv:
            rc, out = run_check("live", srv.url, "--page", "/privacy=privacy", "--attempts", "2", "--sleep", "0")
            case("propagation never completes within the attempts", rc, out, 1, "after 2 attempt(s)")

        print("== static mode")
        good = sandbox(tmp, "good")
        rc, out = run_check("static", "--web-dir", str(good))
        case("positive control: the real pages (TODOs neutralised)", rc, out, 0, f"contact {email}")

        d = sandbox(tmp, "missing")
        (d / "terms.html").unlink()
        rc, out = run_check("static", "--web-dir", str(d))
        case("a page file is missing", rc, out, 1, "terms.html: missing")

        d = sandbox(tmp, "missing-delete-account")
        (d / "delete-account.html").unlink()
        rc, out = run_check("static", "--web-dir", str(d))
        case("delete-account.html missing: the page, and the links to it, fail", rc, out, 1,
             "links to /delete-account, which has no page here")

        d = sandbox(tmp, "shell-marker")
        edit(d / "index.html", "<head>", '<head>\n  <meta name="palateful-page" content="privacy">')
        rc, out = run_check("static", "--web-dir", str(d))
        case("index.html carries a page marker (would make live vacuous)", rc, out, 1, "index.html:")

        d = sandbox(tmp, "dup-marker")
        edit(d / "terms.html", '<meta name="palateful-page" content="terms">',
             '<meta name="palateful-page" content="terms">\n<meta name="palateful-page" content="terms">')
        rc, out = run_check("static", "--web-dir", str(d))
        case("a duplicated own marker", rc, out, 1, "found 2")

        d = sandbox(tmp, "bare-email")
        edit(d / "support.html", "</body>", f"<p>{email}</p>\n</body>")
        rc, out = run_check("static", "--web-dir", str(d))
        case("an address outside email_off", rc, out, 1, "outside <!--email_off-->")

        d = sandbox(tmp, "other-email")
        edit(d / "privacy.html", f"mailto:{email}", "mailto:someone@example.com")
        rc, out = run_check("static", "--web-dir", str(d))
        case("a mailto that differs from the ANDROID.md pin", rc, out, 1, "differs from the pinned contact")

        d = sandbox(tmp, "unbalanced")
        edit(d / "terms.html", "<!--/email_off-->", "")
        rc, out = run_check("static", "--web-dir", str(d))
        case("an unterminated email_off span", rc, out, 1, "<!--email_off--> vs")

        d = sandbox(tmp, "todo")
        edit(d / "terms.html", "</body>", "<p>TODO(Leo): governing law</p>\n</body>")
        rc, out = run_check("static", "--web-dir", str(d))
        case("an unsigned TODO( in a served page", rc, out, 1, "unsigned TODO(")

        d = sandbox(tmp, "nested-comment")
        edit(d / "support.html", "</body>", "<!-- wrap it in <!--email_off--> please -->\n</body>")
        rc, out = run_check("static", "--web-dir", str(d))
        case("an HTML comment quoting '<!--' (renders as text)", rc, out, 1, "it ends early")

        d = sandbox(tmp, "dead-link")
        edit(d / "terms.html", "</body>", '<a href="/no-such-page">x</a>\n</body>')
        rc, out = run_check("static", "--web-dir", str(d))
        case("an internal link to a path with no page", rc, out, 1, "links to /no-such-page")

        d = sandbox(tmp, "dead-link-abs")
        edit(d / "support.html", "</body>", '<a href="https://palateful.app/gone#x">x</a>\n</body>')
        rc, out = run_check("static", "--web-dir", str(d))
        case("an absolute palateful.app link to a path with no page", rc, out, 1, "links to /gone")

        moved = Path(tmp) / "ANDROID-alias.md"
        moved.write_text(ANDROID_MD.read_text().replace(f"`{email}`", "`support@example.org`"))
        rc, out = run_check("static", "--web-dir", str(good), android_md=moved)
        case("ANDROID.md pin changed, pages not updated", rc, out, 1, "support@example.org does not appear")

        unpinned = Path(tmp) / "ANDROID-unpinned.md"
        unpinned.write_text(ANDROID_MD.read_text().replace("**Developer contact email**", "**Contact**"))
        rc, out = run_check("static", "--web-dir", str(good), android_md=unpinned)
        case("no pin in ANDROID.md: cannot look, never green", rc, out, 2, "found 0")
        rc, out = run_check("live", "http://127.0.0.1:1", android_md=unpinned)
        case("no pin in ANDROID.md (live)", rc, out, 2, "found 0")
        rc, out = run_check("live", "http://127.0.0.1:1", "--page", "privacy")
        case("malformed --page", rc, out, 2)

        d = sandbox(tmp, "undecodable")
        (d / "terms.html").write_bytes(b"\xff\xfe not utf-8")
        rc, out = run_check("static", "--web-dir", str(d))
        case("a file it cannot read: no verdict, never red-for-a-reason", rc, out, 2, "internal error, no verdict")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    failed = results.count(False)
    print(f"web-pages-check self-test: {len(results) - failed}/{len(results)} cases behaved")
    return 1 if failed or not results else 0


if __name__ == "__main__":
    sys.exit(main())
