#!/usr/bin/env python3
# card:
#   id: google-doc-engine
#   does: the engine behind gdoc.sh: refresh a grant, fetch a Doc with every tab, render it as text
#   when: render Google Doc tabs as text; Docs API includeTabsContent
#   run: python3 bin/mail/gna_gdoc.py --self-test
#   effect: read, network
#   markers: result: PASS (bin/mail/gdoc.sh --self-test)
# end card
"""gna_gdoc.py — read a Google Doc, every tab, through a signed-in account (plan 398 F2).

The door behind bin/mail/gdoc.sh. No browser: the account's stored grant (bin/mail/connect.sh) is
refreshed, the Docs API returns the document with every tab, and the text is printed or written.
`--format docx` exports the file through the Drive API instead.

    gdoc.sh <url|id> [--account ADDR] [--format txt|docx] [--out PATH]
    gdoc.sh --self-test

Which account: --account, else every account in the register (declared, then pending) is tried in
turn until one can see the document. A grant without drive.readonly is named, with the command that
adds it — never a silent failure.

Exit: 0 read · 1 no account could read it · 2 usage · 3 no account is signed in.
Endpoints (Rule 07): YMIR_DOCS_API_BASE, YMIR_DRIVE_API_BASE.
"""
from __future__ import annotations

import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gna_connect  # noqa: E402 — the grant, the vault and the register
import gna_store  # noqa: E402

DOCX_MIME = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"


def docs_api() -> str:
    return gna_connect.env_str("YMIR_DOCS_API_BASE", "https://docs.googleapis.com/v1").rstrip("/")


def drive_api() -> str:
    return gna_connect.env_str("YMIR_DRIVE_API_BASE", "https://www.googleapis.com/drive/v3").rstrip("/")


def doc_id(ref: str) -> str:
    """The id from a docs.google.com URL (any tab, any query) or a bare id."""
    m = re.search(r"/document/d/([A-Za-z0-9_-]{10,})", ref)
    if m:
        return m.group(1)
    if re.fullmatch(r"[A-Za-z0-9_-]{10,}", ref.strip()):
        return ref.strip()
    return ""


def _text_of(content: list) -> str:
    out: list[str] = []
    for el in content or []:
        para = el.get("paragraph")
        if para:
            out.append("".join((r.get("textRun") or {}).get("content", "") for r in para.get("elements") or []))
        table = el.get("table")
        if table:
            for row in table.get("tableRows") or []:
                cells = [_text_of(c.get("content") or []).strip().replace("\n", " ") for c in row.get("tableCells") or []]
                out.append(" | ".join(cells) + "\n")
        toc = el.get("tableOfContents")
        if toc:
            out.append(_text_of(toc.get("content") or []))
    return "".join(out)


def _tabs(tabs: list, depth: int = 0) -> list[tuple[str, str]]:
    found: list[tuple[str, str]] = []
    for tab in tabs or []:
        title = ((tab.get("tabProperties") or {}).get("title") or "Untitled tab")
        body = ((tab.get("documentTab") or {}).get("body") or {}).get("content") or []
        found.append(("  " * depth + title, _text_of(body)))
        found.extend(_tabs(tab.get("childTabs") or [], depth + 1))
    return found


def render_text(doc: dict) -> str:
    """Every tab, each under its own heading; a document with one tab is printed plain."""
    tabs = _tabs(doc.get("tabs") or [])
    if not tabs:  # an old document answered without tabs
        return _text_of(((doc.get("body") or {}).get("content")) or [])
    if len(tabs) == 1:
        return tabs[0][1]
    return "\n".join(f"===== {title.strip()} =====\n{text}" for title, text in tabs)


def _get(url: str, token: str) -> tuple[int, bytes]:
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.status, resp.read()
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read()


def candidates(address: str) -> list[str]:
    if address:
        return [address.lower()]
    declared = sorted(a for a in gna_store.declared_accounts() if gna_connect.transport_of(a) == "google")
    pending = sorted(a for a in gna_store.pending_accounts() if a not in declared)
    return declared + pending


def read(ref: str, address: str = "", fmt: str = "txt") -> tuple[int, bytes, str]:
    """(exit, bytes, a line that says what happened) — the line never carries a secret."""
    did = doc_id(ref)
    if not did:
        return 2, b"", f"not a Google Docs link or id: {ref[:80]}"
    accounts = candidates(address)
    if not accounts:
        return 3, b"", "no Google account is signed in — run: bin/mail/connect.sh setup"
    tried: list[str] = []
    for account in accounts:
        state = gna_connect.grant_state(account)
        token = state.get("access_token") or ""
        if state.get("liveness") != "live" or not token:
            tried.append(f"{account}: grant {state.get('liveness')} ({state.get('detail') or 'no detail'})")
            continue
        if gna_connect.SCOPE_DRIVE_READONLY not in (state.get("scopes") or []):
            tried.append(f"{account}: the grant lacks drive.readonly — bin/mail/connect.sh setup --account {account}")
            continue
        if fmt == "docx":
            url = f"{drive_api()}/files/{did}/export?mimeType={urllib.parse.quote(DOCX_MIME)}"
            code, body = _get(url, token)
            if code == 200:
                return 0, body, f"read {did} as .docx through {account}"
        else:
            code, body = _get(f"{docs_api()}/documents/{did}?includeTabsContent=true", token)
            if code == 200:
                doc = json.loads(body.decode("utf-8", "replace") or "{}")
                return 0, render_text(doc).encode("utf-8"), f"read {did} ({doc.get('title', '')}) through {account}"
        tried.append(f"{account}: HTTP {code}" + (" (this account cannot see the document)" if code in (403, 404) else ""))
    return 1, b"", "no account could read it — " + "; ".join(tried)


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if argv else 2
    if argv[0] == "--self-test":
        return self_test()
    ref, address, fmt, out = argv[0], "", "txt", ""
    i = 1
    while i < len(argv):
        flag = argv[i]
        val = argv[i + 1] if i + 1 < len(argv) else ""
        if flag == "--account":
            address = val
        elif flag == "--format" and val in ("txt", "docx"):
            fmt = val
        elif flag == "--out":
            out = val
        else:
            print(f"error: unknown or incomplete option {flag}", file=sys.stderr)
            return 2
        i += 2
    if fmt == "docx" and not out:
        print("error: --format docx needs --out PATH", file=sys.stderr)
        return 2
    rc, body, line = read(ref, address, fmt)
    print(f"gdoc: {line}", file=sys.stderr)
    if rc != 0:
        return rc
    if out:
        Path(out).expanduser().write_bytes(body)
    else:
        sys.stdout.write(body.decode("utf-8", "replace"))
    return 0


def self_test() -> int:
    ok = True

    def check(name: str, cond: bool, detail: str = "") -> None:
        nonlocal ok
        ok = ok and cond
        print(f"{'ok  ' if cond else 'FAIL'} {name}" + (f" — {detail}" if detail and not cond else ""))

    check("an id is read from a URL with a tab and a query",
          doc_id("https://docs.google.com/document/d/1AbCdEfGhIjKlMnOp_-x/edit?pli=1&tab=t.abc") == "1AbCdEfGhIjKlMnOp_-x")
    check("a bare id is its own id", doc_id("1AbCdEfGhIjKlMnOp_-x") == "1AbCdEfGhIjKlMnOp_-x")
    check("a link elsewhere is no id", doc_id("https://example.org/page") == "")
    para = lambda t: {"paragraph": {"elements": [{"textRun": {"content": t}}]}}  # noqa: E731
    doc = {"title": "T", "tabs": [
        {"tabProperties": {"title": "Notes"}, "documentTab": {"body": {"content": [para("first\n")]}},
         "childTabs": [{"tabProperties": {"title": "Detail"}, "documentTab": {"body": {"content": [para("deep\n")]}}}]},
        {"tabProperties": {"title": "Transcript"}, "documentTab": {"body": {"content": [
            para("spoken\n"), {"table": {"tableRows": [{"tableCells": [{"content": [para("a\n")]}, {"content": [para("b\n")]}]}]}}]}}}]}
    text = render_text(doc)
    check("every tab is read, child tabs too, each under its title",
          all(s in text for s in ("===== Notes =====", "first", "===== Detail =====", "deep", "===== Transcript =====", "spoken")), text)
    check("a table becomes one line per row", "a | b" in text, text)
    check("a one-tab document is printed plain",
          render_text({"tabs": [doc["tabs"][1]]}).startswith("spoken"))
    check("an old document without tabs is still read", render_text({"body": {"content": [para("old\n")]}}) == "old\n")
    print("result: " + ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
