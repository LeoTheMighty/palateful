#!/usr/bin/env bash
# E-7 (P1) — the published privacy policy says what the account-deletion code
# does. expectations.md E-7. Reads app/web/privacy.html with tags stripped and
# whitespace collapsed (the file wraps prose at ~70 columns).
# Exit 0 GREEN, 1 RED (named ACCTDEL-RED markers), 3 eval broken.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../../.." && pwd)"
PAGE="$REPO/app/web/privacy.html"
[[ -f "$PAGE" ]] || { echo "EVAL-BROKEN E-7: $PAGE missing"; exit 3; }

python3 - "$PAGE" <<'PY'
import html, re, sys
raw = open(sys.argv[1], encoding="utf-8").read()
body = re.sub(r"<!--.*?-->", " ", raw, flags=re.S)
body = re.sub(r"<(style|script)\b.*?</\1>", " ", body, flags=re.S | re.I)
text = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", body))).strip()
low = text.lower()

required = {
    "in-app-path": "profile → delete account",
    "chats-stored": "stored with your account until you delete",
    "diagnostics-linked": "linked to your account",
}
forbidden = {
    "chats-not-persisted": "do not persist ai chat content",
    "diagnostics-aggregate": "aggregate, not per-person",
}
red = []
for name, phrase in required.items():
    if phrase not in low:
        red.append(f"ACCTDEL-RED[E-7:missing:{name}] policy lacks {phrase!r}")
for name, phrase in forbidden.items():
    if phrase in low:
        red.append(f"ACCTDEL-RED[E-7:contradiction:{name}] policy still says {phrase!r}")
for line in red:
    print(line)
if red:
    sys.exit(1)
print("E-7 GREEN: 3 required phrases present, 2 contradictions absent")
PY
