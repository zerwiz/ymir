#!/usr/bin/env python3
"""Gná's importer: one account, read-only, every message once.

  gna_import.py --account operator@example.com --dry-run
  gna_import.py --account operator@example.com
  gna_import.py --account operator@example.com --days 30     # a backfill
  gna_import.py --account operator@example.com --backfill-headers   # the RFC headers on old rows
  gna_import.py --account operator@example.com --sync-read   # what was read in Gmail, as house marks

THE WINDOW IS A MARK, NOT A WIDTH (2026-11-16). Each account keeps a high-water mark:
the newest message the desk has read (`state/gna-mail-watermark.json`). A run asks
the server for everything SINCE that mark — Gmail `after:<epoch>`, IMAP `SINCE <day>` —
so a run after a week of downtime reads the whole week. A fixed "last N days" window is
the thing that loses mail: it is measured from NOW, so every hour the desk was down is an
hour it never asks about. `--days` survives as an OVERRIDE for a backfill.

The mark never moves backwards, and it is stamped with the moment the desk LOOKED as well
as the newest message it SAW — "looked and found nothing" is not "never looked", and the
gap report below measures the second. A window too narrow for the mailbox is REPORTED
(`TRUNCATED`), never rendered as a quiet success.

TWO TRANSPORTS, ONE RECORD SHAPE (plan 116 §15.3.2). An account row names how it is
read — `transport: google` (the default; the Gmail grant) or `transport: imap` — so a
mailbox the house runs itself, or a store it adopts later, needs no rewrite and the
Google path keeps working unchanged.

  imap:
    host_key:     GNA_IMAP_HOST       # these are NAMES of keys in the vault
    port_key:     GNA_IMAP_PORT       # optional — 993 (IMAPS, the IANA default) when absent
    tls_key:      GNA_IMAP_TLS        # optional — ssl (default) · starttls · none (loopback only)
    user_key:     GNA_IMAP_USER
    password_key: GNA_IMAP_PASSWORD
    mailbox:      INBOX               # optional, not a secret

A value is never written here: the row names the key and the vault holds the value
(Rule 07). An account whose row declares no `imap:` block is refused — "disabled when
no IMAP account is declared" is a refusal, not a silent fallback to Gmail.

READ-ONLY, BOTH WAYS. The IMAP reader opens the mailbox with EXAMINE (`readonly=True`)
and never issues STORE, COPY, EXPUNGE, APPEND or DELETE. There is no send path in this
file: it never calls the Gmail sending endpoint, creates no draft, and speaks no SMTP.

THE MESSAGE'S OWN NAME (2026-11-16, plan 305 §7.1 phase 7). Every row carries `message_id`,
`in_reply_to` and `references` — the RFC 5322 headers a reply uses to name the message it
answers — beside Gmail's `threadId`, which stays the `thread_key` and the fallback for mail
imported before the fields existed. They come out of the same `format=full` payload the body
read already fetched, so keeping them costs no second request; `--backfill-headers` fills the
rows written before the importer kept them, reading METADATA only.
"""

from __future__ import annotations

import argparse
import base64
import email
import email.policy
import json
import os
import re
import subprocess
import sys
import time
from datetime import timedelta
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from html import unescape
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import gna_judge
import gna_store

TREE = Path(os.environ.get("YMIR_TREE", Path.home() / "ymir"))
BODY_LIMIT = 20000


def vault_env() -> dict[str, str]:
    """The vault BY REFERENCE: bin/vault/hodd.sh emit secrets/platform.env.

    GNA_SECRETS_FILE points at a KEY=value file instead, and exists only so the
    proofs can show key resolution without a vault. Nothing else sets it, and no
    value is ever written into this repository."""
    override = os.environ.get("GNA_SECRETS_FILE", "").strip()
    if override:
        values: dict[str, str] = {}
        try:
            text = Path(override).read_text(encoding="utf-8")
        except OSError as exc:
            raise SystemExit(f"gna: GNA_SECRETS_FILE is set but unreadable: {exc}")
        for line in text.splitlines():
            m = re.match(r"^(?:export\s+)?([A-Za-z0-9_]+)=(.*)$", line.strip())
            if m:
                values[m.group(1)] = m.group(2).strip().strip("'\"")
        return values
    door = TREE / "bin" / "vault" / "hodd.sh"
    try:
        out = subprocess.run(
            [str(door), "emit", "secrets/platform.env"],
            capture_output=True, text=True, timeout=60, check=False,
        ).stdout
    except (OSError, subprocess.SubprocessError) as exc:
        raise SystemExit(f"gna: the vault door did not open: {exc}")
    values: dict[str, str] = {}
    for line in out.splitlines():
        m = re.match(r"^(?:export\s+)?([A-Z0-9_]+)=(.*)$", line.strip())
        if m:
            values[m.group(1)] = m.group(2).strip().strip("'\"")
    return values


def token_for(account_row: dict) -> str:
    env = vault_env()
    client_key = account_row.get("client") or "GOOGLE_MCP_CLIENT_ID"
    secret_key = account_row.get("client_secret") or "GOOGLE_MCP_CLIENT_SECRET"
    grant_key = account_row.get("grant") or "SNOTRA_GOOGLE_REFRESH_TOKEN"
    cid, csec, rt = env.get(client_key), env.get(secret_key), env.get(grant_key)
    if not (cid and csec and rt):
        raise SystemExit(f"gna: credentials missing ({client_key} · {secret_key} · {grant_key})")
    data = urllib.parse.urlencode(
        {"client_id": cid, "client_secret": csec, "refresh_token": rt, "grant_type": "refresh_token"}
    ).encode()
    req = urllib.request.Request("https://oauth2.googleapis.com/token", data=data)
    with urllib.request.urlopen(req, timeout=30) as r:
        token = json.load(r).get("access_token", "")
    if not token:
        raise SystemExit("gna: token refresh failed")
    return token


def api(token: str, path: str, params: dict | None = None) -> dict:
    url = "https://gmail.googleapis.com/gmail/v1" + path
    if params:
        # doseq: a metadata read names several headers, and Gmail wants them repeated.
        url += "?" + urllib.parse.urlencode(params, doseq=True)
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token})
    last = None
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return json.load(r)
        except urllib.error.HTTPError as exc:
            last = exc
            if exc.code not in (403, 429, 500, 502, 503):
                raise
            wait = float(exc.headers.get("retry-after") or 0) or min(30.0, 2.0 ** attempt)
            time.sleep(wait)
    raise SystemExit(f"gna: the Gmail API refused after 5 attempts: {last}")


def header(payload: dict, name: str) -> str:
    for h in payload.get("headers", []):
        if h.get("name", "").lower() == name.lower():
            return h.get("value", "")
    return ""


# ------------------------------------------- the message's own NAME (RFC 5322)

IDENTITY_FIELDS = ("message_id", "in_reply_to", "references")
IDENTITY_HEADERS = ("Message-ID", "In-Reply-To", "References")


def rfc_identity(get_header) -> dict:
    """The three headers that let a message be joined by IDENTITY rather than by subject.

    `Message-ID` is the message's own name, `In-Reply-To` names the one it answers, and
    `References` is the chain it belongs to. They arrive inside the payload the reader has
    already asked for — `format=full` carries every header — so keeping them costs no request
    at all: a body is never fetched for a header's sake (plan 305 §7.1, phase 7)."""
    return {field: (get_header(name) or "").strip()
            for field, name in zip(IDENTITY_FIELDS, IDENTITY_HEADERS)}


def thread_from_identity(identity: dict) -> str:
    """Which conversation a message belongs to, read from its headers.

    The FIRST id of `References` is the thread's own beginning, so every message in a chain
    lands on the same key even though each names a different parent. `In-Reply-To` is the
    honest fallback for a sender that carries no chain, and the message's own name is the
    last resort. This is the join a SUBJECT cannot make: a reply whose subject was rewritten
    still lands where it belongs, and two conversations that share a subject stay apart."""
    for field in ("references", "in_reply_to"):
        value = str(identity.get(field) or "").strip()
        if not value:
            continue
        ids = re.findall(r"<([^<>\s]+)>", value)
        if ids:
            return ids[0].strip()
        return value.split()[0].strip("<>")
    return str(identity.get("message_id") or "").strip().strip("<>")


def addresses(value: str) -> list[dict]:
    out = []
    for part in re.split(r",(?![^<]*>)", value or ""):
        part = part.strip()
        if not part:
            continue
        m = re.match(r"^(.*?)<([^>]+)>$", part)
        if m:
            name = m.group(1).strip().strip('"')
            email = m.group(2).strip().lower()
        else:
            name, email = "", part.lower()
        out.append({"name": name, "email": email})
    return out


def _walk(payload: dict):
    yield payload
    for part in payload.get("parts", []) or []:
        yield from _walk(part)


def body_text(payload: dict) -> str:
    plain, html = "", ""
    for part in _walk(payload):
        mime = part.get("mimeType", "")
        data = (part.get("body") or {}).get("data")
        if not data:
            continue
        try:
            chunk = base64.urlsafe_b64decode(data + "===").decode("utf-8", "replace")
        except (ValueError, TypeError):
            continue
        if mime == "text/plain" and not plain:
            plain = chunk
        elif mime == "text/html" and not html:
            html = chunk
    text = plain or re.sub(r"<[^>]+>", " ", unescape(html))
    text = re.sub(r"\r\n?", "\n", text)
    text = re.sub(r"\n{3,}", "\n\n", text).strip()
    return text[:BODY_LIMIT]


# --------------------------------------------------------------------------- IMAP


IMAP_DEFAULT_PORT = 993  # the IANA IMAPS port — the ONE documented default (Rule 07)
IMAP_DEFAULT_TLS = "ssl"
IMAP_DEFAULT_MAILBOX = "INBOX"
IMAP_TIMEOUT = 30


def imap_target(row: dict) -> dict:
    """Resolve an account's IMAP settings through the VAULT, by key name only.

    The row says `host_key: GNA_IMAP_HOST`; the vault holds the value. A key that is
    named but absent from the vault is a refusal with the key's name in it — never a
    silent fallback to a default host, because a mailbox read from the wrong host is
    worse than a mailbox not read."""
    cfg = row.get("imap") or {}
    account = row.get("id")
    if not isinstance(cfg, dict) or not cfg:
        raise SystemExit(
            f"gna: {account} is declared transport imap but has no imap: block — "
            "no IMAP account is declared, so this reader stays closed rather than guessing a host"
        )
    env = vault_env()

    def need(field: str, what: str) -> str:
        key = str(cfg.get(field) or "").strip()
        if not key:
            raise SystemExit(f"gna: the imap block of {account} names no {what} key ({field})")
        value = str(env.get(key) or "").strip()
        if not value:
            raise SystemExit(
                f"gna: the vault holds no {key} — {what} for {account} is named by reference and absent, "
                "so nothing is read (a name without a value is a refusal, not a default)"
            )
        return value

    host = need("host_key", "host")
    user = need("user_key", "user")
    password = need("password_key", "password")
    port_key = str(cfg.get("port_key") or "").strip()
    port_raw = str(env.get(port_key) or "").strip() if port_key else ""
    try:
        port = int(port_raw) if port_raw else int(cfg.get("port") or IMAP_DEFAULT_PORT)
    except ValueError:
        raise SystemExit(f"gna: the IMAP port for {account} is not a number: {port_raw!r}")
    tls_key = str(cfg.get("tls_key") or "").strip()
    tls = (str(env.get(tls_key) or "").strip() if tls_key else "") or str(cfg.get("tls") or IMAP_DEFAULT_TLS)
    tls = tls.strip().lower()
    if tls not in ("ssl", "starttls", "none"):
        raise SystemExit(f"gna: {account} asks for tls {tls!r}; ssl, starttls or none are the only reads this file has")
    if tls == "none" and not _is_loopback(host):
        raise SystemExit(
            f"gna: {account} asks for an unencrypted IMAP session to {host} — refused. "
            "Plaintext credentials leave the machine; raise the store's TLS instead"
        )
    return {
        "host": host,
        "port": port,
        "tls": tls,
        "user": user,
        "password": password,
        "mailbox": str(cfg.get("mailbox") or IMAP_DEFAULT_MAILBOX),
    }


def _is_loopback(host: str) -> bool:
    host = host.strip().strip("[]").lower()
    return host in ("localhost", "::1") or host.startswith("127.")


def imap_connect(target: dict):
    """Open the mailbox READ-ONLY. `select(readonly=True)` is EXAMINE: the server is
    told this client will not change flags, and nothing here ever asks it to."""
    import imaplib
    import ssl

    if target["tls"] == "ssl":
        conn = imaplib.IMAP4_SSL(target["host"], target["port"], timeout=IMAP_TIMEOUT)
    else:
        conn = imaplib.IMAP4(target["host"], target["port"], timeout=IMAP_TIMEOUT)
        if target["tls"] == "starttls":
            conn.starttls(ssl.create_default_context())
    conn.login(target["user"], target["password"])
    return conn


def _hdr(message, name: str) -> str:
    from email.header import decode_header, make_header

    raw = message.get(name, "") or ""
    try:
        return str(make_header(decode_header(raw)))
    except (UnicodeDecodeError, LookupError):
        return str(raw)


def _message_text(message) -> str:
    plain = html = ""
    for part in message.walk():
        if part.get_content_maintype() == "multipart":
            continue
        disposition = str(part.get("Content-Disposition") or "").lower()
        if "attachment" in disposition:
            continue
        try:
            chunk = part.get_content()
        except (LookupError, ValueError, UnicodeDecodeError):
            payload = part.get_payload(decode=True) or b""
            chunk = payload.decode(part.get_content_charset() or "utf-8", "replace")
        if not isinstance(chunk, str):
            continue
        if part.get_content_type() == "text/plain" and not plain:
            plain = chunk
        elif part.get_content_type() == "text/html" and not html:
            html = chunk
    text = plain or re.sub(r"<[^>]+>", " ", unescape(html))
    text = re.sub(r"\r\n?", "\n", text)
    text = re.sub(r"\n{3,}", "\n\n", text).strip()
    return text[:BODY_LIMIT]


def _imap_records(account: str, raws: list[tuple[bytes, str]]) -> list[dict]:
    """Turn fetched RFC822 bytes into the SAME record the Gmail path builds."""
    from email.utils import parsedate_to_datetime

    by_email, _by_id = people_book()
    out: list[dict] = []
    for data, fallback_id in raws:
        message = email.message_from_bytes(data, policy=email.policy.default)
        sender = addresses(_hdr(message, "From"))
        when = _hdr(message, "Date")
        try:
            received = parsedate_to_datetime(when).astimezone(timezone.utc).isoformat(timespec="seconds")
        except (TypeError, ValueError):
            received = datetime.now(timezone.utc).isoformat(timespec="seconds")
        identity = rfc_identity(lambda name: _hdr(message, name))
        message_id = identity["message_id"].strip("<>")
        record = {
            "id": message_id or fallback_id,
            "account": account,
            "direction": "out" if (sender and sender[0]["email"] == account) else "in",
            # A mailbox with no threadId of its own is joined by the header: the same key the
            # Gmail road gets from the server, derived from the message's own chain.
            "thread_key": thread_from_identity(identity) or message_id or fallback_id,
            **identity,
            "from": sender[0] if sender else {"name": "", "email": ""},
            "to": addresses(_hdr(message, "To")),
            "to_header": _hdr(message, "To"),
            "cc": addresses(_hdr(message, "Cc")),
            "subject": _hdr(message, "Subject"),
            "body_text": _message_text(message),
            "received_at": received,
            "labels": [str(label) for label in (message.get_all("X-Gmail-Labels") or [])][:20],
            "list_unsubscribe": _hdr(message, "List-Unsubscribe")[:200],
            "precedence": _hdr(message, "Precedence")[:40],
            "auto_submitted": _hdr(message, "Auto-Submitted")[:40],
            "attachments": [
                {"name": part.get_filename(), "mime": part.get_content_type(), "size": len(part.get_payload(decode=True) or b"")}
                for part in message.walk()
                if part.get_filename()
            ],
        }
        out.append(_finish(record, by_email, out))
    return out


# --------------------------------------------------------- the high-water mark

WATERMARK_NAME = "gna-mail-watermark.json"
LAST_RUN_NAME = "gna-mail-last-run.json"
DEFAULT_RUN_INTERVAL_HOURS = 24.0
FIRST_READ_DAYS = 7
GMAIL_PAGE = 100
# THE MARK ALONE IS NOT PROOF OF WHAT IS HELD (2026-12-14): rows that never reached the store, or were lost from it,
# sit behind the mark and were never asked for again. So a mark read also lists this many days back and fetches only
# the ids the store does not hold — one listing request, no body re-read.
OVERLAP_DAYS = 14


def watermark_path() -> Path:
    """Where the mark lives: the machine's state shelf, beside the last-run record."""
    return gna_store.STATE_DIR / WATERMARK_NAME


def _parse_iso(value) -> datetime | None:
    try:
        when = datetime.fromisoformat(str(value or "").replace("Z", "+00:00"))
    except (TypeError, ValueError):
        return None
    return when if when.tzinfo else when.replace(tzinfo=timezone.utc)


def watermarks() -> dict[str, dict]:
    """Every account's mark, as read. An unreadable file is {} — a missing mark means a
    first look, which the window below spells out instead of guessing silence."""
    try:
        document = json.loads(watermark_path().read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    accounts = document.get("accounts") if isinstance(document, dict) else None
    return accounts if isinstance(accounts, dict) else {}


def watermark_for(account: str) -> dict:
    return dict(watermarks().get(account) or {})


def note_seen(account: str, records: list[dict], now: datetime | None = None,
              held: list[dict] | None = None) -> dict:
    """Advance one account's mark: the newest message READ, and the moment the desk looked.

    NEVER BACKWARDS. `newest` only moves forward, so re-reading an overlap (a backfill, or
    IMAP's day-granularity SINCE) can never roll the mark back onto mail already behind it.
    `checked_at` moves every run, including a run that read nothing — "looked and found
    nothing" is a different fact from "never looked", and the gap report measures the second."""
    now = now or datetime.now(timezone.utc)
    marks = watermarks()
    mark = dict(marks.get(account) or {})
    newest = str(mark.get("newest") or "")
    newest_id = str(mark.get("newest_id") or "")
    for record in [*records, *(held or [])]:     # held: listed, already stored, so the mark may pass it
        stamp = str(record.get("received_at") or "")
        if stamp and stamp > newest:
            newest, newest_id = stamp, str(record.get("id") or "")
    mark.update({
        "account": account,
        "newest": newest or None,
        "newest_id": newest_id or None,
        "checked_at": now.isoformat(timespec="seconds"),
        "read": len(records),
    })
    marks[account] = mark
    path = watermark_path()
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(path.suffix + ".tmp")
        tmp.write_text(json.dumps({"accounts": marks}, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
        os.replace(tmp, path)
    except OSError as exc:
        # The mail was READ; only the memory of it was not written. The next run re-reads a
        # wider window and de-duplicates, so nothing is lost — but the operator is told.
        print(f"gna: WARN the high-water mark could not be written ({path}): {exc}", file=sys.stderr)
    return mark


def window_start(days: int | None, mark: dict, now: datetime | None = None) -> dict:
    """Where this run asks the server to start.

    THE MARK IS THE ANSWER: everything from one second before the newest message already
    read, so a message that landed in the same second is not lost and the store's own
    de-duplication absorbs the single-second overlap. `--days` overrides it for a backfill.
    With neither, the first read takes a bounded week and says so."""
    now = now or datetime.now(timezone.utc)
    if days is not None and int(days) > 0:
        start = now - timedelta(days=int(days))
        return {"at": start.isoformat(timespec="seconds"), "epoch": int(start.timestamp()),
                "source": "days", "days": int(days)}
    for field, source in (("newest", "mark"), ("checked_at", "mark")):
        when = _parse_iso(mark.get(field))
        if when is not None:
            start = when - timedelta(seconds=1)
            return {"at": start.isoformat(timespec="seconds"), "epoch": int(start.timestamp()), "source": source}
    start = now - timedelta(days=FIRST_READ_DAYS)
    return {"at": start.isoformat(timespec="seconds"), "epoch": int(start.timestamp()), "source": "first-read"}


def last_run_path() -> Path:
    return gna_store.STATE_DIR / LAST_RUN_NAME


def _write_last_run(record: dict) -> None:
    path = last_run_path()
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(path.suffix + ".tmp")
        tmp.write_text(json.dumps(record, ensure_ascii=False) + "\n", encoding="utf-8")
        os.replace(tmp, path)
    except OSError as exc:
        print(f"gna: WARN the last-run record could not be written ({path}): {exc}", file=sys.stderr)


def _days(value: float) -> str:
    """A gap in days, said the way a person says it: 7 not 7.0, 0.5 not 0.50."""
    rounded = round(float(value), 1)
    return str(int(rounded)) if rounded == int(rounded) else f"{rounded}"


def gap_report(interval_hours: float | None = None, now: datetime | None = None,
               last_run: dict | None = None, marks: dict | None = None) -> dict:
    """How long the desk was BLIND, said in days with both ends named.

    Blind means: no successful look. The measurement is the last run that ended well
    (`rc: 0` in the last-run record) — a run that FAILED to read the mailbox is not a look,
    and the marks it did not stamp are the fallback. A gap wider than the run interval is a
    downtime, not a night, and the run says so instead of reporting a quiet empty inbox.

    This is measured BEFORE the import, so the number names the span that is about to be
    read, not the span after it has been closed."""
    now = now or datetime.now(timezone.utc)
    interval = float(os.environ.get("GNA_RUN_INTERVAL_HOURS") or DEFAULT_RUN_INTERVAL_HOURS) \
        if interval_hours is None else float(interval_hours)
    last_run = gna_store.last_run() if last_run is None else last_run
    marks = watermarks() if marks is None else marks
    looked: list[tuple[str, datetime]] = []
    if isinstance(last_run, dict) and str(last_run.get("rc") or "0") == "0":
        when = _parse_iso(last_run.get("at"))
        if when is not None:
            looked.append(("last-run", when))
    if not looked:
        for account, mark in sorted(marks.items()):
            for field in ("checked_at", "newest"):
                when = _parse_iso((mark or {}).get(field))
                if when is not None:
                    looked.append((f"{account}:{field}", when))
                    break
    if not looked:
        return {"exceeded": False, "days": 0.0, "from": None, "to": now.isoformat(timespec="seconds"),
                "interval_hours": interval, "source": "first-run", "line": ""}
    source, earliest = min(looked, key=lambda item: item[1])
    days = max(0.0, (now - earliest).total_seconds() / 86400.0)
    exceeded = days > interval / 24.0
    frm = earliest.isoformat(timespec="seconds")
    to = now.isoformat(timespec="seconds")
    line = (f"the desk was blind for {_days(days)} days — from {frm} to {to} "
            f"(the clock runs every {_days(interval)}h) — this run reads the whole gap") \
        if exceeded else ""
    return {"exceeded": exceeded, "days": round(days, 2), "from": frm, "to": to,
            "interval_hours": interval, "source": source, "line": line}


def mark_gap_spoken(now: datetime | None = None) -> bool:
    """Record that the gap has been SAID aloud, so the next notice does not repeat it.

    The record is the run's own (`gna-mail-last-run.json`); this only stamps the gap it
    carries. Returns whether there was an unspoken gap to stamp."""
    record = gna_store.last_run()
    gap = record.get("gap") if isinstance(record, dict) else None
    if not isinstance(gap, dict) or not gap.get("exceeded") or gap.get("spoken_at"):
        return False
    gap["spoken_at"] = (now or datetime.now(timezone.utc)).isoformat(timespec="seconds")
    record["gap"] = gap
    _write_last_run(record)
    return True


def unspoken_gap() -> dict:
    """The gap the desk has not told the operator about yet — {} when there is none."""
    record = gna_store.last_run()
    gap = record.get("gap") if isinstance(record, dict) else None
    if not isinstance(gap, dict) or not gap.get("exceeded") or gap.get("spoken_at"):
        return {}
    return gap


def record_run(gap: dict, rc: int, accounts: int, days: int | None = None,
               now: datetime | None = None) -> dict:
    """Write the run's own record: when it ran, what window it used, and the gap it measured.

    ONE OWNER OF THE SHAPE. The clock (bin/time/nornir-job-gna-mail.sh) passes the numbers
    and the gap it measured before reading; the file is written here, so a reader — the desk's
    /health, the notice, the next gap report — parses one shape and not a bash printf."""
    # A GAP NOBODY HAS BEEN TOLD OF OUTLIVES THE RUNS AFTER IT: the next quiet run must not write it away.
    owed = unspoken_gap()
    if owed and not (gap or {}).get("exceeded"):
        gap = owed
    record = {
        "at": (now or datetime.now(timezone.utc)).isoformat(timespec="seconds"),
        "window": "days" if days else "mark",
        "days": int(days) if days else None,
        "rc": int(rc),
        "accounts": int(accounts),
        "gap": gap if isinstance(gap, dict) and gap else {"exceeded": False},
    }
    _write_last_run(record)
    return record


def collect_imap(account: str, row: dict, window: dict, max_messages: int, to_address: str = "") -> list[dict]:
    target = imap_target(row)
    # IMAP SINCE is day-granular, and date-shaped on purpose: the day the mark falls on is
    # re-read whole, and the store drops whatever it already holds. Narrower than the mark is
    # not possible on this protocol; wider is how mail is lost.
    marked = window.get("source") == "mark"
    asked = overlap_epoch(window) if marked else int(window["epoch"])
    since = datetime.fromtimestamp(asked, timezone.utc).strftime("%d-%b-%Y")
    criteria: list[str] = ["SINCE", since]
    if to_address:
        criteria += ["TO", to_address]
    conn = imap_connect(target)
    try:
        conn.select(target["mailbox"], readonly=True)
        status, data = conn.uid("search", None, *criteria)
        if status != "OK":
            raise SystemExit(f"gna: the IMAP store refused the search on {account}: {status}")
        uids = (data[0] or b"").split() if data else []
        if marked:
            held, unheld, passed = held_ids(account), [], []
            for uid in uids:     # one header per message says whether the store has it; no held body is read again
                name = _imap_id(conn, account, uid)
                if name in held:
                    passed.append({"id": name, "received_at": held[name]})
                else:
                    unheld.append(uid)
            window["held"] = passed
            window["truncated"] = len(unheld) > max(1, max_messages)
            if window["truncated"]:
                print(f"gna: WARN TRUNCATED {account} — more than {max_messages} unread by the store; "
                      "the mark stays where it was and the next run reads on", file=sys.stderr)
            wanted = unheld[:max(1, max_messages)]           # uids ascend: the oldest first
        else:
            wanted = uids[-max(1, max_messages):]
        raws: list[tuple[bytes, str]] = []
        for uid in reversed(wanted):  # newest first, as the Gmail path returns them
            status, payload = conn.uid("fetch", uid, "(RFC822)")
            if status != "OK":
                continue
            label = uid.decode() if isinstance(uid, (bytes, bytearray)) else str(uid)
            data = _fetched_bytes(payload or [])
            if data:
                raws.append((data, f"imap:{account}:{label}"))
    finally:
        try:
            conn.logout()
        except Exception:  # a socket already gone is not a read failure
            pass
    return _imap_records(account, raws)


def _imap_id(conn, account: str, uid) -> str:
    """The id `_imap_records` would give this message, from its header alone."""
    label = uid.decode() if isinstance(uid, (bytes, bytearray)) else str(uid)
    status, payload = conn.uid("fetch", uid, "(BODY.PEEK[HEADER.FIELDS (MESSAGE-ID)])")
    raw = _fetched_bytes(payload or []) if status == "OK" else b""
    message = email.message_from_bytes(raw, policy=email.policy.default)
    name = rfc_identity(lambda header_name: _hdr(message, header_name))["message_id"].strip("<>")
    return name or f"imap:{account}:{label}"


def _fetched_bytes(payload: list) -> bytes:
    """The RFC822 bytes out of an imaplib FETCH answer, whichever shape it took.

    imaplib returns a literal as a (prefix, bytes) tuple; some servers answer without
    the literal framing, so the joined bytes are used when they hold a message."""
    for part in payload:
        if isinstance(part, tuple) and len(part) >= 2 and isinstance(part[1], (bytes, bytearray)):
            return bytes(part[1])
    joined = b"".join(part for part in payload if isinstance(part, (bytes, bytearray)))
    return joined if b"\r\n\r\n" in joined else b""


def search_address(account: str, address: str, days: int = 2) -> list[dict]:
    """Every message ADDRESSED to `address` in the last `days`, from whichever transport
    the account's row names. This is the search the arrival proof asks and the desk never does."""
    return collect(account, days=days, max_messages=50, to_address=address)


def people_book() -> tuple[dict[str, dict], dict[str, dict]]:
    path = gna_store.HOME / "hodd" / "identity" / "collaborators.yaml"
    try:
        import yaml
        with path.open(encoding="utf-8") as fh:
            rows = (yaml.safe_load(fh) or {}).get("people") or []
    except (OSError, ImportError):
        rows = []
    by_email: dict[str, dict] = {}
    by_id: dict[str, dict] = {}
    for person in rows:
        by_id[person.get("id", "")] = person
        for address in person.get("emails") or []:
            if address:
                by_email[address.strip().lower()] = person
    return by_email, by_id


def transport_of(row: dict) -> str:
    """How this account is read. `google` is the default the 2026-10 page wrote."""
    transport = str(row.get("transport") or "google").strip().lower()
    if transport in ("google", "gmail"):
        return "google"
    if transport == "imap":
        return "imap"
    raise SystemExit(
        f"gna: account {row.get('id')} declares transport {transport!r}; only google and imap are reads this file has"
    )


def overlap_epoch(window: dict) -> int:
    return min(int(window["epoch"]), int(time.time()) - OVERLAP_DAYS * 86400)


def held_ids(account: str) -> dict[str, str]:
    """Every message id the store already holds for this account, with when it arrived."""
    return {str(row.get("id")): str(row.get("received_at") or "") for row in gna_store.latest(account)}


def collect(account: str, days: int | None = None, max_messages: int = 200, to_address: str = "",
            window: dict | None = None) -> list[dict]:
    """Read one account. The transport is a property of the ACCOUNT's row, never a guess.

    The WINDOW is the account's high-water mark unless `days` overrides it; a caller that
    already resolved one (main, so it can print it) passes it in."""
    row = gna_store.declared_accounts()[account]
    transport = transport_of(row)
    window = window or window_start(days, watermark_for(account))
    if transport == "imap":
        return collect_imap(account, row, window, max_messages, to_address=to_address)
    return collect_google(account, row, window, max_messages, to_address=to_address)


def _list_ids(token: str, query: str, max_messages: int) -> tuple[list[str], bool]:
    """Every message id the query answers with, page by page, up to the cap.

    ONE PAGE IS NOT THE WINDOW. Gmail answers newest-first and 100 at a time; reading only
    the first page after a week of downtime would keep the newest hundred and drop the
    oldest of the gap — mail nobody would ever be told about. `truncated` says the cap was
    reached with more left, which the run reports instead of pretending it read it all."""
    ids: list[str] = []
    page = ""
    truncated = False
    while True:
        params = {"q": query, "maxResults": str(min(GMAIL_PAGE, max(1, max_messages - len(ids))))}
        if page:
            params["pageToken"] = page
        listing = api(token, "/users/me/messages", params)
        ids += [m["id"] for m in listing.get("messages", []) if m.get("id")]
        page = str(listing.get("nextPageToken") or "")
        if not page:
            break
        if len(ids) >= max_messages:
            truncated = True
            break
    return ids[:max_messages], truncated


def collect_google(account: str, row: dict, window: dict, max_messages: int,
                   to_address: str = "") -> list[dict]:
    token = token_for(row)
    profile = api(token, "/users/me/profile")
    owner = (profile.get("emailAddress") or "").lower()
    if owner and owner != account:
        raise SystemExit(f"gna: the grant belongs to {owner}, not {account} — refused")
    if window.get("source") == "days":
        query = f"newer_than:{int(window.get('days') or FIRST_READ_DAYS)}d -in:chats"
    else:
        # `after:` takes a unix second, so the ask begins exactly where the mark ends.
        query = f"after:{int(window['epoch'])} -in:chats"
    if to_address:
        query += f" to:{to_address}"
    if window.get("source") == "mark":
        query = f"after:{overlap_epoch(window)} -in:chats" + (f" to:{to_address}" if to_address else "")
        # THE WHOLE LISTING, never capped: ids are cheap, Gmail answers newest first, and a cut would drop the oldest
        # for good. `--max` bounds only what is fetched.
        ids, _ = _list_ids(token, query, sys.maxsize)
        held = held_ids(account)
        window["held"] = [{"id": mid, "received_at": held[mid]} for mid in ids if mid in held]
        ids = [mid for mid in ids if mid not in held]
        truncated = len(ids) > max_messages
        # The oldest unheld first (the listing is newest first): what is left is taken by the next run.
        ids = ids[-max_messages:]
    else:
        ids, truncated = _list_ids(token, query, max_messages)
    window["truncated"] = truncated
    if truncated:
        print(f"gna: WARN TRUNCATED {account} — the window holds more than {max_messages} messages; "
              f"the mark stays where it was and the next run reads on", file=sys.stderr)
    by_email, by_id = people_book()
    out: list[dict] = []
    for mid in ids:
        full = api(token, f"/users/me/messages/{mid}", {"format": "full"})
        time.sleep(0.25)
        payload = full.get("payload", {})
        sender = addresses(header(payload, "From"))
        record = {
            "id": full.get("id"),
            "account": account,
            "direction": "out" if (sender and sender[0]["email"] == account) else "in",
            "thread_key": full.get("threadId"),
            # the message's own name and the chain it belongs to, out of the same payload
            **rfc_identity(lambda name: header(payload, name)),
            "from": sender[0] if sender else {"name": "", "email": ""},
            "to": addresses(header(payload, "To")),
            "to_header": header(payload, "To"),
            "cc": addresses(header(payload, "Cc")),
            "subject": header(payload, "Subject"),
            "body_text": body_text(payload),
            "received_at": datetime.fromtimestamp(
                int(full.get("internalDate", "0")) / 1000, timezone.utc
            ).isoformat(timespec="seconds"),
            "labels": full.get("labelIds", []),
            "list_unsubscribe": header(payload, "List-Unsubscribe")[:200],
            "precedence": header(payload, "Precedence")[:40],
            "auto_submitted": header(payload, "Auto-Submitted")[:40],
            "attachments": [
                {"name": p.get("filename"), "mime": p.get("mimeType"), "size": (p.get("body") or {}).get("size")}
                for p in _walk(payload)
                if p.get("filename")
            ],
        }
        out.append(_finish(record, by_email, out))
    return out


def _finish(record: dict, by_email: dict[str, dict], seen: list[dict]) -> dict:
    """Judge one record and stamp it. The tail both transports share, so a message read
    over IMAP and one read over the Gmail API arrive as the SAME shape."""
    sender_email = (record.get("from") or {}).get("email", "")
    person = by_email.get(sender_email)
    thread = next((r for r in reversed(seen) if r.get("thread_key") == record.get("thread_key")), None)
    verdict = gna_judge.judge(record, by_email, thread, house=gna_store.house_addresses())
    record.update(verdict)
    record.setdefault("person_id", (person or {}).get("id"))
    record.setdefault("project_id", (person or {}).get("project") or None)
    # EVERY row carries the message's name and says WHEN its headers were read, so "this row has
    # no In-Reply-To" can be told apart from "nobody kept it yet" — the backfill's own question.
    for field in IDENTITY_FIELDS:
        record.setdefault(field, "")
    record.setdefault("headers_at", datetime.now(timezone.utc).isoformat(timespec="seconds"))
    record["read_at"] = None
    record["handled_at"] = None
    record["actor"] = "gna-import"
    return record


_VERDICT = ("classification", "confidence", "proposed_action", "matched_by", "evidence")


def rejudge(account: str, dry_run: bool = False) -> dict:
    """Judge every stored inbound message again with today's rules, and append a new row for
    each verdict that changed. The store is append-only, so the old verdict stays in the
    history and the newest row wins. Read state (read_at, handled_at) is carried over."""
    by_email, _ = people_book()
    house = gna_store.house_addresses()
    rows = sorted(gna_store.latest(account), key=lambda r: r.get("received_at") or "")
    seen: list[dict] = []
    changed: list[dict] = []
    moves: dict[str, int] = {}
    for row in rows:
        if row.get("direction") == "out":
            seen.append(row)
            continue
        thread = next((r for r in reversed(seen) if r.get("thread_key") == row.get("thread_key")
                       and r.get("direction") != "out"), None)
        verdict = gna_judge.judge(row, by_email, thread, house=house)
        new = dict(row)
        new.update(verdict)
        seen.append(new)
        if all(new.get(k) == row.get(k) for k in _VERDICT):
            continue
        move = f"{row.get('proposed_action')}->{new.get('proposed_action')}"
        moves[move] = moves.get(move, 0) + 1
        new.pop("ingested_at", None)
        new["actor"] = "gna-rejudge"
        new["rejudged_at"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
        changed.append(new)
    written = {"written": 0} if dry_run else gna_store.append(changed)
    return {"account": account, "judged": sum(1 for r in rows if r.get("direction") != "out"),
            "changed": len(changed), "moves": moves, "dry_run": dry_run, **written}


def backfill_headers(account: str, dry_run: bool = False) -> dict:
    """Fill the message's RFC identity on rows written before the importer kept it.

    ONE METADATA READ PER MESSAGE, NEVER A BODY: `format=metadata` with the three header names
    asks Gmail for exactly the question — where a message sits in its thread — and pays for
    nothing else. A message deleted from the mailbox since it was imported is counted as `gone`
    and named, not raised: the row keeps what it had.

    The store is APPEND-ONLY, so a filled row is a NEW version and the row that lacked the
    headers stays in the history. A row is COMPLETE when it carries the message's own name and
    the instant its headers were read (`headers_at`): an absent In-Reply-To is a fact about the
    first message of a thread, not a hole, so a second run finds nothing and writes nothing."""
    row = gna_store.declared_accounts()[account]
    transport = transport_of(row)
    if transport != "google":
        raise SystemExit(
            f"gna: --backfill-headers asks Gmail for stored headers; {account} is read over "
            f"{transport}, whose headers arrive with the message its own fetch already carries — "
            "re-import that account instead of meeting it here with a second protocol"
        )
    token = token_for(row)
    rows = gna_store.latest(account)
    incomplete = [r for r in rows
                  if not (str(r.get("message_id") or "").strip() and r.get("headers_at"))]
    if not incomplete:
        return {"account": account, "rows": len(rows), "missing": 0, "filled": 0, "gone": [],
                "written": 0, "skipped": 0, "dry_run": dry_run}
    filled: list[dict] = []
    gone: list[str] = []
    for old in incomplete:
        mid = str(old.get("id") or "").strip()
        if not mid:
            continue
        try:
            meta = api(token, f"/users/me/messages/{urllib.parse.quote(mid)}",
                       {"format": "metadata", "metadataHeaders": list(IDENTITY_HEADERS)})
        except urllib.error.HTTPError as exc:
            if exc.code == 404:
                gone.append(mid)
                continue
            raise
        identity = rfc_identity(lambda name: header(meta.get("payload") or {}, name))
        if not identity["message_id"]:
            gone.append(mid)  # the mailbox answered, but with no name for the message
            continue
        new = dict(old)
        new.update(identity)
        new["headers_at"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
        new["actor"] = "gna-backfill-headers"
        for key in ("ingested_at", "body_sha"):
            new.pop(key, None)
        filled.append(new)
        time.sleep(0.25)  # the same courtesy the import pays the API
    written = {"written": 0, "skipped": 0} if dry_run else gna_store.append(filled)
    return {"account": account, "rows": len(rows), "missing": len(incomplete),
            "filled": len(filled), "gone": gone, "dry_run": dry_run, **written}


def self_test() -> int:
    """The refusals and the parse, proven without a network.

    The end-to-end proof against a real socket lives in bin/mail/tests/test_gna.py
    (a fixture IMAP server on loopback); this is the door's own fast check."""
    checks: list[tuple[str, bool, str]] = []
    tmp = Path(os.environ.get("TMPDIR", "/tmp")) / f"gna-import-selftest-{os.getpid()}"
    tmp.mkdir(parents=True, exist_ok=True)
    secrets = tmp / "secrets.env"
    secrets.write_text(
        "GNA_IMAP_HOST=127.0.0.1\nGNA_IMAP_PORT=1143\nGNA_IMAP_TLS=none\n"
        "GNA_IMAP_USER=reader@example.org\nGNA_IMAP_PASSWORD=fixture\n",
        encoding="utf-8",
    )
    os.environ["GNA_SECRETS_FILE"] = str(secrets)
    row = {"id": "reader@example.org", "transport": "imap", "imap": {
        "host_key": "GNA_IMAP_HOST", "port_key": "GNA_IMAP_PORT", "tls_key": "GNA_IMAP_TLS",
        "user_key": "GNA_IMAP_USER", "password_key": "GNA_IMAP_PASSWORD", "mailbox": "INBOX"}}
    try:
        target = imap_target(row)
        checks.append(("the vault names resolve a host and port",
                       target["host"] == "127.0.0.1" and target["port"] == 1143, str(target)))
        checks.append(("read-only is the only mode offered", target["tls"] == "none", str(target["tls"])))
        checks.append(("transport is read from the row", transport_of(row) == "imap", "imap"))
        try:
            imap_target({"id": "x@example.org", "transport": "imap"})
            checks.append(("an imap account with no imap block is refused", False, "no refusal"))
        except SystemExit as exc:
            checks.append(("an imap account with no imap block is refused", "no imap" in str(exc), str(exc)))
        broken = {"id": "y@example.org", "transport": "imap",
                  "imap": {"host_key": "GNA_IMAP_HOST", "user_key": "GNA_ABSENT_KEY",
                           "password_key": "GNA_IMAP_PASSWORD"}}
        try:
            imap_target(broken)
            checks.append(("a named-but-absent key is a refusal, not a default", False, "no refusal"))
        except SystemExit as exc:
            checks.append(("a named-but-absent key is a refusal, not a default",
                           "GNA_ABSENT_KEY" in str(exc), str(exc)))
        secrets.write_text(secrets.read_text(encoding="utf-8").replace(
            "GNA_IMAP_HOST=127.0.0.1", "GNA_IMAP_HOST=mail.example.com"), encoding="utf-8")
        offbox = {"id": "z@example.org", "transport": "imap",
                  "imap": {"host_key": "GNA_IMAP_HOST", "user_key": "GNA_IMAP_USER",
                           "password_key": "GNA_IMAP_PASSWORD", "tls_key": "GNA_IMAP_TLS"}}
        try:
            imap_target(offbox)
            checks.append(("plaintext off loopback is refused", False, "no refusal"))
        except SystemExit as exc:
            checks.append(("plaintext off loopback is refused", "unencrypted" in str(exc), str(exc)))
        raw = (
            b"From: Ada Example <ada@example.com>\r\n"
            b"To: desk@example.org\r\n"
            b"Subject: Re: Faktura 2026-10\r\n"
            b"Message-ID: <fixture-1@example.com>\r\n"
            b"In-Reply-To: <fixture-0@example.com>\r\n"
            b"References: <fixture-0@example.com>\r\n"
            b"Date: Fri, 23 Oct 2026 10:00:00 +0000\r\n"
            b"Content-Type: text/plain; charset=utf-8\r\n\r\n"
            b"Bifogad faktura for oktober.\r\n"
        )
        records = _imap_records("reader@example.org", [(raw, "imap:fixture:1")])
        first = records[0] if records else {}
        checks.append(("a fetched message keeps its To: header intact",
                       first.get("to_header") == "desk@example.org", str(first.get("to_header"))))
        checks.append(("a fetched message carries the id its Message-ID names",
                       first.get("id") == "fixture-1@example.com", str(first.get("id"))))
        checks.append(("a fetched message keeps the name of the one it answers",
                       first.get("in_reply_to") == "<fixture-0@example.com>", str(first.get("in_reply_to"))))
        checks.append(("a fetched message keeps the chain it belongs to",
                       first.get("references") == "<fixture-0@example.com>", str(first.get("references"))))
        checks.append(("a reply is joined to its thread BY the header",
                       first.get("thread_key") == "fixture-0@example.com", str(first.get("thread_key"))))
        checks.append(("a fetched message says when its headers were read",
                       bool(first.get("headers_at")), str(first.get("headers_at"))))
        checks.append(("a fetched message is judged like any other",
                       first.get("classification") in gna_judge.CLASSES and bool(first.get("evidence")),
                       str(first.get("classification"))))
    finally:
        os.environ.pop("GNA_SECRETS_FILE", None)
        for path in sorted(tmp.rglob("*"), reverse=True):
            path.unlink() if path.is_file() else path.rmdir()
    failures = [name for name, ok, _ in checks if not ok]
    for name, ok, detail in checks:
        print(f"{'PASS' if ok else 'FAIL'}  {name}")
        if not ok:
            print(f"      {detail}")
    print(f"self-test: {len(checks) - len(failures)}/{len(checks)} passed")
    return 1 if failures else 0


def main() -> int:
    ap = argparse.ArgumentParser(description="Gná's read-only importer")
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--account", required=False)
    ap.add_argument("--days", type=int, default=None,
                    help="override the high-water mark with a fixed window — a backfill, not the clock")
    ap.add_argument("--max", type=int, default=200)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--gap-report", action="store_true",
                    help="print how long the desk was blind, as JSON, and exit (the clock's own question)")
    ap.add_argument("--interval-hours", type=float, default=None,
                    help=f"the run interval a gap is measured against (default {DEFAULT_RUN_INTERVAL_HOURS:g}h)")
    ap.add_argument("--record-run", action="store_true",
                    help="write the run's record (with the measured gap) and exit")
    ap.add_argument("--gap", default="", help="with --record-run: the gap report as JSON")
    ap.add_argument("--rc", type=int, default=0, help="with --record-run: the import's exit code")
    ap.add_argument("--accounts", type=int, default=0, help="with --record-run: how many accounts were read")
    ap.add_argument("--rejudge", action="store_true",
                    help="judge the stored mail again with today's rules; appends only the changed verdicts")
    ap.add_argument("--backfill-headers", action="store_true",
                    help="fill Message-ID · In-Reply-To · References on stored rows that predate them "
                         "(one metadata read per row, never a body; idempotent)")
    ap.add_argument("--sync-read", action="store_true",
                    help="carry what was read in Gmail into the house as read/unread marks (via handle.sh, --by gmail)")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    if args.self_test:
        return self_test()
    if args.gap_report:
        print(json.dumps(gap_report(args.interval_hours), ensure_ascii=False))
        return 0
    if args.record_run:
        try:
            gap = json.loads(args.gap) if args.gap.strip() else {}
        except ValueError:
            gap = {"exceeded": True, "line": "the gap could not be read (the report was not JSON)"}
        record = record_run(gap, args.rc, args.accounts, args.days)
        print(json.dumps(record, ensure_ascii=False))
        return 0
    if not args.account:
        ap.error("--account is required")

    account = gna_store.require_account(args.account)
    if args.backfill_headers:
        result = backfill_headers(account, args.dry_run)
        if args.json:
            print(json.dumps(result, indent=1, ensure_ascii=False))
            return 0
        print(f"gna · {account} · headers")
        print(f"  rows     {result['rows']} stored · {result['missing']} without the message's name")
        print(f"  filled   {result['filled']}" + (
            " (dry run — nothing written)" if result["dry_run"]
            else f" · {result['written']} written · {result['skipped']} unchanged"))
        if result["gone"]:
            print("  gone     " + " · ".join(result["gone"])
                  + " (no longer in the mailbox — the row keeps what it had)")
        return 0
    if args.sync_read:
        result = sync_read(account, args.dry_run)
        if args.json:
            print(json.dumps(result, ensure_ascii=False))
        elif result.get("skipped"):
            print(f"gna · {account} · read sync skipped — {result['skipped']}")
        else:
            print(f"gna · {account} · read sync · Gmail unread {result['gmail_unread']}"
                  f"{' (TRUNCATED)' if result['truncated'] else ''} · {result['threads']} threads · "
                  f"{result['read']} marked read · {result['unread']} marked unread"
                  + (" (dry run — nothing written)" if result["dry_run"] else "")
                  + (f" · {len(result['failed'])} FAILED: " + "; ".join(result["failed"][:3]) if result["failed"] else ""))
        return 1 if result.get("failed") else 0
    if args.rejudge:
        print(json.dumps(rejudge(account, args.dry_run), ensure_ascii=False, indent=None if args.json else 1))
        return 0

    mark_before = watermark_for(account)
    window = window_start(args.days, mark_before)
    records = collect(account, args.days, args.max, window=window)
    mark_after = mark_before

    classes: dict[str, int] = {}
    columns = {"needs_you": 0, "unsure": 0, "waiting": 0, "done": 0}
    last_out = {}
    for r in records:
        if (r.get("direction") or "") == "out" and r.get("thread_key"):
            last_out[str(r["thread_key"])] = max(str(r.get("received_at") or ""), last_out.get(str(r["thread_key"]), ""))
    for r in records:
        if str(r.get("thread_key") or "") in last_out and (r.get("direction") or "in") == "in" \
                and last_out[str(r.get("thread_key"))] >= str(r.get("received_at") or ""):
            r["answered"] = True
    for r in records:
        classes[r["classification"]] = classes.get(r["classification"], 0) + 1
        columns[column_of(r)] += 1

    written = {"written": 0, "skipped": 0}
    if not args.dry_run:
        written = gna_store.append(records)
        # AFTER the write, never before: a run that dies between the two asks for the same mail again.
        # A truncated read leaves the newest where it was, so what was not read is still asked for.
        whole = not window.get("truncated")
        mark_after = note_seen(account, records if whole else [], held=window.get("held") if whole else None)

    summary = {
        "account": account,
        "transport": transport_of(gna_store.declared_accounts()[account]),
        "window": {"at": window["at"], "source": window["source"],
                   "mark_before": mark_before.get("newest"),
                   "last_looked": mark_before.get("checked_at")},
        "mark_after": mark_after.get("newest"),
        "read": len(records),
        "classes": classes,
        "columns": columns,
        "store": written,
        "dry_run": args.dry_run,
        "unknown_sender": sum(1 for r in records if not r.get("person_id") and r.get("direction") == "in"),
        "send_capability": "none",
    }
    if args.json:
        print(json.dumps(summary, indent=1, ensure_ascii=False))
        return 0

    print(f"gna · {account} · since {window['at']} ({window['source']}) · read {len(records)}")
    print("  classes  " + (" · ".join(f"{k}={v}" for k, v in sorted(classes.items())) or "none"))
    print("  desk     " + " · ".join(f"{k}={v}" for k, v in columns.items()))
    print("  unknown  " + str(summary["unknown_sender"]) + " sender(s) with no person record")
    if args.dry_run:
        print("  store    dry run — nothing written")
    else:
        print(f"  store    {written['written']} written · {written['skipped']} unchanged · {written.get('spine', '')}")
        print("  mark     " + (str(mark_after.get("newest") or "no message seen yet")
                              + " (high-water mark)"))
    return 0


SYNC_BY = "gmail"
SYNC_UNREAD_CAP = 5000


def _standing_reads(marks_path: Path) -> dict[str, dict]:
    """The newest read/unread line per thread, with who wrote it — handle.sh's own file, read only."""
    standing: dict[str, dict] = {}
    try:
        lines = marks_path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return standing
    for line in lines:
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if isinstance(row, dict) and row.get("thread") and row.get("mark") in ("read", "unread"):
            standing[str(row["thread"])] = {"mark": row["mark"], "at": str(row.get("at") or ""),
                                            "by": str(row.get("by") or "")}
    return standing


def sync_read(account: str, dry_run: bool = False, unread_ids: set[str] | None = None,
              marks_path: Path | None = None, handle: Path | None = None, truncated: bool = False) -> dict:
    """Carry what the operator READ in Gmail into the house, as marks (2026-12-05).

    THE GAP. A row keeps the labels Gmail gave it the moment it was imported, so a letter he
    read an hour later stayed UNREAD in the house for good — 169 rows said unread while Gmail
    said every one was read. The store is append-only and the read state is not the store's to
    hold, so this does not rewrite a row: it asks Gmail for every message that is STILL unread
    (one `is:unread` list, ids only) and, per thread the store holds,

      read    every stored message of the thread is out of Gmail's unread set, and the house
              does not already hold a read mark newer than the thread's last inbound letter.
              Never when Gmail's unread list was cut off at the cap (absence proves nothing
              then), and never over an unread mark he made by hand since the last letter
      unread  Gmail has an unread message in the thread that the house calls read, and that
              read mark was written by this sync (`by: gmail`) — a mark the operator made by
              hand in the house is never taken back from here

    Every mark is written through handle.sh (the one writer of marks.jsonl), `--by gmail`, so
    the hall can tell a mark Gmail gave from one he gave. Gmail is not touched: the grant is
    read-only. Google accounts only; an IMAP account says so and changes nothing."""
    row = gna_store.declared_accounts()[account]
    if transport_of(row) != "google":
        return {"account": account, "skipped": "imap — read state is not synced for IMAP accounts yet",
                "read": 0, "unread": 0}
    if unread_ids is None:
        ids, truncated = _list_ids(token_for(row), "is:unread", SYNC_UNREAD_CAP)
        unread_ids = set(ids)
    marks_path = marks_path or (gna_store.MAIL_DIR / "marks.jsonl")
    handle = handle or (Path(__file__).resolve().parent / "handle.sh")

    threads: dict[str, list[dict]] = {}
    for r in gna_store.latest(account):
        if r.get("thread_key"):
            threads.setdefault(str(r["thread_key"]), []).append(r)
    standing = _standing_reads(marks_path)

    def at(stamp: str):
        try:
            return datetime.fromisoformat(stamp.replace("Z", "+00:00"))
        except ValueError:
            return None

    to_read, to_unread = [], []
    for key, rows in threads.items():
        mark = standing.get(key, {})
        mark_at = at(mark.get("at", "")) if mark.get("mark") == "read" else None
        unread_here = [r for r in rows if r.get("id") in unread_ids]
        if unread_here:
            oldest = min((t for t in (at(str(r.get("received_at") or "")) for r in unread_here) if t), default=None)
            if mark_at and mark.get("by") == SYNC_BY and oldest and oldest <= mark_at:
                to_unread.append(key)
            continue
        if truncated:
            continue          # a cut-off unread list cannot prove a thread read: no read mark from it
        was_unread = any("UNREAD" in (r.get("labels") or []) for r in rows)
        inbound = [at(str(r.get("received_at") or "")) for r in rows if r.get("direction") != "out"]
        newest_in = max((t for t in inbound if t), default=None)
        if mark.get("mark") == "unread" and mark.get("by") != SYNC_BY:
            hand_at = at(mark.get("at", ""))
            if hand_at and not (newest_in and newest_in > hand_at):
                continue      # he marked it unread in the house, and no letter came since: never taken back
        if was_unread and not (mark_at and newest_in and mark_at >= newest_in):
            to_read.append(key)

    failed = []
    if not dry_run:
        for kind, keys in (("read", to_read), ("unread", to_unread)):
            for key in keys:
                done = subprocess.run(["bash", str(handle), kind, key, "--by", SYNC_BY, "--marks", str(marks_path)],
                                      capture_output=True, text=True, timeout=30, check=False)
                if done.returncode != 0:
                    failed.append(f"{kind} {key}: {(done.stderr or done.stdout).strip()[:120]}")
    return {"account": account, "gmail_unread": len(unread_ids), "truncated": truncated,
            "threads": len(threads), "read": len(to_read), "unread": len(to_unread),
            "failed": failed, "dry_run": dry_run}


def column_of(record: dict) -> str:
    if record.get("handled_at") or record.get("answered"):
        return "done"
    if record.get("direction") == "out":
        return "waiting"
    if float(record.get("confidence") or 0) < 0.6:
        return "unsure"
    if record.get("proposed_action") == "archive":
        return "done"
    return "needs_you"


if __name__ == "__main__":
    raise SystemExit(main())
