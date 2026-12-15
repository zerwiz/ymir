#!/usr/bin/env python3
"""Gná's connect door — one button to a signed-in mailbox, and the honest line per account.

Plan 221 §5 (`svartalfaheim/<realm>/projects/ymir/plans/221-the-connect-door.md`).
Four verbs, and every one of them ends in a MEASUREMENT, never an assumption:

  connect.sh google            one sign-in: consent URL → loopback redirect → code exchanged →
                               the refresh token written to the vault BY KEY, proved with one
                               GET /users/me/profile, then reported as
                               `account <address> · grant live · expires <t>`
  connect.sh google --check    the boot check: is each grant live, and when does the access token
                               expire. A dead grant says `grant dead` — never an empty inbox.
  connect.sh imap              the guest road: address + app password, proved by a REAL LOGIN and a
                               REAL EXAMINE, stored by key, never echoed back
  connect.sh status            per account: readable · sendable · deliverable
  connect.sh revoke <account>  revocation as a VERB: the vault key goes dark and the door says what
                               stopped working
  connect.sh --self-test       every proof above, offline, against fixtures on loopback

Rules this file obeys, and why each one bites:

  * Rule 07 — no host, port or credential is a constant. The client id and secret are NAMES of
    vault keys; the endpoints are env-overridable with ONE documented default each
    (`YMIR_OAUTH_AUTH_URL`, `YMIR_OAUTH_TOKEN_URL`, `YMIR_GMAIL_API_BASE`,
    `YMIR_OAUTH_TOKENINFO_URL`, `GNA_CONNECT_PORT`).
  * A secret is never printed and never rides argv: hodd-set.sh reads it on stdin
    (`--set-stdin`), so `ps` cannot see a refresh token.
  * THIS FILE CANNOT SEND. Sending stays on the gate
    (`systems/snotra/services/letters/mail-send.sh`), which binds the operator's word to the exact
    RFC822 bytes; a route that cannot show the bytes is refused (plan 221 §4). A self-test proof
    asserts that no send path exists in this file.
  * The register is the home's (`hodd/memory/mail/accounts.yaml`); a new account is INSERTED as a
    new row and no existing row is rewritten, because those rows carry measured history
    (Rule 06 — append, never rewrite).
"""

from __future__ import annotations

import base64
import getpass
import html
import json
import os
import re
import secrets
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import gna_addresses  # noqa: E402  — the register: deliverability is ITS measurement, not ours
import gna_import  # noqa: E402  — the importer: the IMAP target and the one read-only connect
import gna_store  # noqa: E402  — the store: the account is the boundary

VERSION = "1.0.0"

TREE = Path(os.environ.get("YMIR_TREE", "")).expanduser() if os.environ.get("YMIR_TREE") else \
    Path(__file__).resolve().parents[2]

LOOPBACK = "127.0.0.1"
CONNECT_PATH = "/callback"
DEFAULT_TIMEOUT = 300.0  # the operator has five minutes to sign in; then the door closes

# The scopes a user needs for "all the tools" the plan names. Sending is INCLUDED in the consent
# (our gate sends with this grant) and is never exercised here.
SCOPE_GMAIL_READONLY = "https://www.googleapis.com/auth/gmail.readonly"
SCOPE_GMAIL_COMPOSE = "https://www.googleapis.com/auth/gmail.compose"
SCOPE_GMAIL_SEND = "https://www.googleapis.com/auth/gmail.send"
SCOPE_CALENDAR_EVENTS = "https://www.googleapis.com/auth/calendar.events"
# Plan 398 F2: reading a Google Doc (every tab) needs Drive read. It is asked in the same consent,
# so one sign-in carries mail, calendar and documents. bin/mail/gdoc.sh is the door that uses it.
SCOPE_DRIVE_READONLY = "https://www.googleapis.com/auth/drive.readonly"
# What a desk cannot work without: a grant missing one of these fails `setup --check`.
REQUIRED_SCOPES = (SCOPE_GMAIL_READONLY, SCOPE_GMAIL_COMPOSE, SCOPE_GMAIL_SEND, SCOPE_CALENDAR_EVENTS)
DEFAULT_SCOPES = REQUIRED_SCOPES + (SCOPE_DRIVE_READONLY,)

# Key NAMES, never values. The fleet client is C0's (plan 221 §6); the gate's grant is the one
# mail-send.sh refreshes, and a single default is documented here and overridable by env.
DEFAULT_CLIENT_KEY = "GOOGLE_MCP_CLIENT_ID"
DEFAULT_CLIENT_SECRET_KEY = "GOOGLE_MCP_CLIENT_SECRET"
DEFAULT_GATE_GRANT_KEY = "SNOTRA_GOOGLE_REFRESH_TOKEN"

IMAP_DEFAULT_TLS = "ssl"
IMAP_DEFAULT_MAILBOX = "INBOX"


# --------------------------------------------------------------------------- configuration (Rule 07)


def env_str(name: str, default: str = "") -> str:
    return (os.environ.get(name) or "").strip() or default


def auth_endpoint() -> str:
    return env_str("YMIR_OAUTH_AUTH_URL", "https://accounts.google.com/o/oauth2/v2/auth")


def token_endpoint() -> str:
    return env_str("YMIR_OAUTH_TOKEN_URL", "https://oauth2.googleapis.com/token")


def gmail_api() -> str:
    return env_str("YMIR_GMAIL_API_BASE", "https://gmail.googleapis.com/gmail/v1").rstrip("/")


def tokeninfo_endpoint() -> str:
    return env_str("YMIR_OAUTH_TOKENINFO_URL", "https://oauth2.googleapis.com/tokeninfo")


def calendar_api() -> str:
    # The same name the letters gate's proofs and calendar-grant.sh read (Rule 07: one setting).
    return env_str("YMIR_CALENDAR_API_BASE", "https://www.googleapis.com/calendar/v3").rstrip("/")


def status_cache_path() -> Path:
    """The last measurement of every account, for the one status line (plan 375 B5).

    Runtime state, not the record: it lives under the home's state shelf, never hodd/memory/."""
    base = env_str("YMIR_STATE_DIR", "") or str(Path(env_str("YMIR_HOME", str(Path.home()))) / "state")
    return Path(base) / "mail" / "connect-status.json"


# The console pages the guided setup opens, in order (plan 375 B2). Links, never a value.
CONSOLE = {
    "project": "https://console.cloud.google.com/projectcreate",
    "gmail_api": "https://console.cloud.google.com/apis/library/gmail.googleapis.com",
    "calendar_api": "https://console.cloud.google.com/apis/library/calendar-json.googleapis.com",
    "consent": "https://console.cloud.google.com/auth/branding",
    "audience": "https://console.cloud.google.com/auth/audience",
    "client": "https://console.cloud.google.com/auth/clients/create",
    "clients": "https://console.cloud.google.com/auth/clients",
}


# The sign-in's loopback port (plan 276). The fleet's OAuth client is a WEB client, so Google accepts
# only the exact redirect URIs registered on it — an ephemeral port is refused with
# redirect_uri_mismatch. :8765 is Kokoro's, the house's voice, and is never a sign-in's default.
DEFAULT_OAUTH_PORT = 8767


def connect_port() -> int:
    """YMIR_OAUTH_LOOPBACK_PORT, the one setting every Google sign-in door reads; GNA_CONNECT_PORT is
    still honoured under it for old notes. 0 asks for an ephemeral port (a Desktop-app client)."""
    name = "YMIR_OAUTH_LOOPBACK_PORT" if env_str("YMIR_OAUTH_LOOPBACK_PORT", "") else "GNA_CONNECT_PORT"
    raw = env_str(name, str(DEFAULT_OAUTH_PORT))
    try:
        return int(raw)
    except ValueError:
        raise SystemExit(f"connect: {name} is not a number: {raw!r}")


def port_holder(port: int) -> str:
    """Who listens on a loopback port, as `ss -ltnp` names it — or 'another process'."""
    try:
        out = subprocess.run(["ss", "-ltnpH", f"sport = :{port}"], capture_output=True, text=True,
                             timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return "another process"
    m = re.search(r'users:\(\("([^"]+)",pid=(\d+)', out)
    return f"{m.group(1)} (pid {m.group(2)})" if m else "another process"


def gate_grant_key() -> str:
    return env_str("YMIR_GATE_GRANT_KEY", DEFAULT_GATE_GRANT_KEY)


def scopes() -> list[str]:
    raw = env_str("GNA_GOOGLE_SCOPES", "")
    return raw.split() if raw else list(DEFAULT_SCOPES)


# --------------------------------------------------------------------------- the vault, by reference


def vault_env() -> dict[str, str]:
    """The vault BY REFERENCE, through the importer's own door (one reader, one truth)."""
    return gna_import.vault_env()


def vault_door() -> Path:
    return TREE / "bin" / "vault" / "hodd.sh"


def vault_set_door() -> Path:
    return TREE / "bin" / "vault" / "hodd-set.sh"


def vault_put(key: str, value: str) -> None:
    """Write ONE key. The value goes on STDIN so no secret is ever visible in `ps`."""
    door = vault_set_door()
    try:
        proc = subprocess.run(
            [str(door), "--stdin", key],
            input=(value + "\n"), capture_output=True, text=True, timeout=180, check=False,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        raise SystemExit(f"connect: the vault door did not open: {exc}")
    if proc.returncode != 0:
        raise SystemExit(f"connect: the vault refused to store {key}: "
                         f"{(proc.stderr or proc.stdout).strip().splitlines()[-1:] or 'no reason given'}")


# ── every machine holds the key (2026-11-30) ───────────────────────────────────────────────────────
# The Allfather: "i need to be able to use the emails from every machine. if one machine are down."
# A sign-in used to write the grant into THIS machine's copy of the vault and stop there. Another machine
# then had no grant of its own and borrowed one over the fleet road, which fails exactly when the lender
# is down. So a successful sign-in now pulls the home first and ships the vault and the mail register
# through the home's one road (bin/vault/home-sync.sh), and every machine that pulls the home holds the
# grant itself. The vault file is age-encrypted; only machines holding the home's key can open it.
SHARED_PATHS = ("hodd/secrets/platform.env.age", "hodd/memory/mail/accounts.yaml")


def _home_sync(args: list[str]) -> tuple[int, str]:
    door = env_str("YMIR_HOME_SYNC_DOOR", "") or str(TREE / "bin" / "vault" / "home-sync.sh")
    home = Path(env_str("YMIR_HOME", str(Path.home() / "Documents" / "ymirhome")))
    if not env_str("YMIR_HOME_SYNC_DOOR", "") and not (home / ".git").exists():
        return 2, "the home is not a git repository, so there is no fleet to share with"
    if env_str("YMIR_MAIL_SHARE_VAULT", "on").lower() == "off":
        return 2, "YMIR_MAIL_SHARE_VAULT=off"
    try:
        proc = subprocess.run(["bash", door, *args], capture_output=True, text=True, timeout=300, check=False)
    except (OSError, subprocess.SubprocessError) as exc:
        return 1, str(exc)
    out = (proc.stdout + proc.stderr).strip().splitlines()
    return proc.returncode, (out[-1] if out else "")


def home_begin() -> None:
    """Pull the home before the vault is written, so the write never lands on a stale copy."""
    rc, detail = _home_sync(["begin"])
    if rc == 1:
        print(f"share: the home could not be pulled first ({detail}); the sign-in goes on, the ship below says if it lands")


def share_with_fleet(account: str) -> bool:
    """Ship the vault and the register. Loud when it fails: a grant on one machine only is a fleet that
    stops sending when that machine is off."""
    rc, detail = _home_sync(["ship", f"mail: {account} signed in, grant shared with the fleet", *SHARED_PATHS])
    if rc == 0:
        print(f"share: the grant is in the home for every machine ({detail or 'shipped'})")
        return True
    if rc == 2:
        print(f"share: not shared — {detail}")
        return False
    print(f"share: NOT shared — {detail or 'home-sync refused'}\n"
          f"help: bin/vault/home-sync.sh ship \"mail: {account} grant\" {' '.join(SHARED_PATHS)}\n"
          "help: until it is shipped, only this machine can send as that account")
    return False


def vault_delete(key: str) -> bool:
    """Darken ONE key. `--del` removes it outright (a key set to an empty value is a stale shadow
    waiting to be read as a value), and it refuses to empty the vault file. Returns False when the
    key was already absent — which is `already dark`, not a failure."""
    door = vault_set_door()
    try:
        proc = subprocess.run([str(door), "--del", key], capture_output=True, text=True,
                              timeout=180, check=False)
    except (OSError, subprocess.SubprocessError) as exc:
        raise SystemExit(f"connect: the vault door did not open: {exc}")
    if proc.returncode == 3:
        return False
    if proc.returncode != 0:
        raise SystemExit(f"connect: the vault refused to remove {key}: "
                         f"{(proc.stderr or proc.stdout).strip().splitlines()[-1:] or 'no reason given'}")
    return True


def vault_get(key: str) -> str:
    return str(vault_env().get(key) or "")


def redact(text: str, *secrets_: str) -> str:
    out = str(text)
    for value in secrets_:
        if value and len(value) >= 4:
            out = out.replace(value, "<redacted>")
    return out


# --------------------------------------------------------------------------- the account register


def slug(address: str) -> str:
    return re.sub(r"[^A-Z0-9]+", "_", address.strip().upper()).strip("_")


def account_row(address: str) -> dict:
    """The row that names an account's keys: the declared one, else a pending one, else nothing."""
    key = address.strip().lower()
    return gna_store.declared_accounts().get(key) or gna_store.pending_accounts().get(key) or {}


def keys_for(address: str) -> dict[str, str]:
    """The KEY NAMES this account's material lives under.

    A declared or pending row names them (its measured history is not rewritten); an address the
    register has never seen gets derived names, so two accounts on one machine cannot collide."""
    row = account_row(address)
    derived = {
        "grant": f"GNA_GRANT_{slug(address)}",
        "host": f"GNA_IMAP_HOST_{slug(address)}",
        "port": f"GNA_IMAP_PORT_{slug(address)}",
        "tls": f"GNA_IMAP_TLS_{slug(address)}",
        "user": f"GNA_IMAP_USER_{slug(address)}",
        "password": f"GNA_IMAP_PASSWORD_{slug(address)}",
    }
    block = row.get("imap") if isinstance(row.get("imap"), dict) else {}
    return {
        "grant": str(row.get("grant") or derived["grant"]),
        "client": str(row.get("client") or DEFAULT_CLIENT_KEY),
        "client_secret": str(row.get("client_secret") or DEFAULT_CLIENT_SECRET_KEY),
        "host": str(block.get("host_key") or derived["host"]),
        "port": str(block.get("port_key") or derived["port"]),
        "tls": str(block.get("tls_key") or derived["tls"]),
        "user": str(block.get("user_key") or derived["user"]),
        "password": str(block.get("password_key") or derived["password"]),
    }


def transport_of(address: str) -> str:
    row = account_row(address)
    return str(row.get("transport") or ("imap" if isinstance(row.get("imap"), dict) else "google")).lower()


def register_row(address: str, transport: str, keys: dict[str, str]) -> str:
    """INSERT a new row above the existing ones; never rewrite one that is there.

    The register carries measured history in its comments and its `measured:` lines, so a rewrite
    is not available to us (Rule 06). A new account is a new row, inserted under `accounts:` and
    validated by parsing the whole file before it replaces the old one."""
    if not gna_store.ACCOUNT_RE.match(address):
        raise SystemExit(f"connect: {address!r} is not an address — refusing to declare it")
    path = Path(gna_store.ACCOUNTS)
    try:
        text = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        text = "accounts:\n"
    # only a row under `accounts:` is declared: a `pending:` row of the same address is not
    if address.strip().lower() in gna_store.declared_accounts():
        return "declared"

    stamp = now_iso()
    lines = [f'  - id: "{address}"',
             f'    transport: {transport}']
    if transport == "imap":
        lines += [
            "    imap:",
            f"      host_key: {keys['host']}",
            f"      port_key: {keys['port']}",
            f"      tls_key: {keys['tls']}",
            f"      user_key: {keys['user']}",
            f"      password_key: {keys['password']}",
            f"      mailbox: {IMAP_DEFAULT_MAILBOX}",
        ]
    else:
        lines += [
            f"    grant: {keys['grant']}",
            f"    client: {keys['client']}",
            f"    client_secret: {keys['client_secret']}",
        ]
    lines += [
        "    status: connected",
        f'    connected: "{stamp}"',
        f'    note: "Connected by bin/mail/connect.sh {transport} on {stamp}; every value is in the vault by key, never here."',
    ]
    block = "\n".join(lines) + "\n"

    match = re.search(r"^accounts:\s*$", text, re.M)
    if match:
        new_text = text[:match.end()] + "\n" + block + text[match.end():].lstrip("\n")
    else:
        new_text = text.rstrip("\n") + "\n\naccounts:\n" + block

    try:
        import yaml  # the store already requires it; imported here so a bad write is caught by parse
        parsed = yaml.safe_load(new_text) or {}
    except Exception as exc:  # noqa: BLE001 — a parse failure is the proof the write is unsafe
        raise SystemExit(f"connect: refusing to write the register — the new text does not parse: {exc}")
    rows = parsed.get("accounts") or []
    if not any(isinstance(r, dict) and str(r.get("id", "")).lower() == address.lower() for r in rows):
        raise SystemExit("connect: refusing to write the register — the new row did not survive the parse")
    if len(rows) < len((gna_store.document().get("accounts") or [])):
        raise SystemExit("connect: refusing to write the register — it would LOSE an account")

    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(new_text, encoding="utf-8")
    os.replace(tmp, path)
    return "added"


# --------------------------------------------------------------------------- the connect log (append-only)


def connect_log_path() -> Path:
    return Path(gna_store.MAIL_DIR) / "connect-log.jsonl"


def log_event(verb: str, account: str, transport: str, result: str, **extra) -> None:
    """One line per connect or revoke. Append-only: a revocation is an EVENT, so the register's
    declared history is never rewritten to say the grant died."""
    path = connect_log_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    row = {"at": now_iso(), "verb": verb, "account": account, "transport": transport, "result": result}
    row.update({k: v for k, v in extra.items() if v is not None})
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(row, ensure_ascii=False) + "\n")


def revocations() -> dict[str, str]:
    """The latest revoke per account that has no LATER connect — measured, never declared."""
    last_connect: dict[str, str] = {}
    last_revoke: dict[str, str] = {}
    try:
        lines = connect_log_path().read_text(encoding="utf-8").splitlines()
    except OSError:
        return {}
    for line in lines:
        line = line.strip()
        if not line:
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            continue
        account = str(row.get("account") or "").lower()
        at = str(row.get("at") or "")
        if not account:
            continue
        if row.get("verb") == "revoke":
            last_revoke[account] = at
        elif row.get("verb") in ("google", "imap") and row.get("result") == "ok":
            last_connect[account] = at
    return {a: at for a, at in last_revoke.items() if at >= last_connect.get(a, "")}


# --------------------------------------------------------------------------- HTTP (one door, testable)


def _post_form(url: str, form: dict[str, str], timeout: float = 30.0) -> dict:
    data = urllib.parse.urlencode(form).encode()
    req = urllib.request.Request(url, data=data, headers={
        "Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8", "replace") or "{}")
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8", "replace")
        try:
            body = json.loads(raw)
        except json.JSONDecodeError:
            body = {"error": f"http_{exc.code}", "error_description": raw[:200]}
        body.setdefault("error", f"http_{exc.code}")
        return body


def _get_json(url: str, bearer: str = "", timeout: float = 30.0) -> dict:
    headers = {"Accept": "application/json"}
    if bearer:
        headers["Authorization"] = "Bearer " + bearer
    req = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8", "replace") or "{}")
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8", "replace")
        try:
            body = json.loads(raw)
        except json.JSONDecodeError:
            body = {"error": {"message": raw[:200]}}
        body.setdefault("error", {"message": f"http_{exc.code}"})
        return body


# --------------------------------------------------------------------------- the google grant


def refresh_grant(client_id: str, client_secret: str, refresh_token: str) -> dict:
    """Exchange the STORED refresh token for an access token. This is the one act that tells a live
    grant from a dead one, so both `--check` and `status` go through it."""
    return _post_form(token_endpoint(), {
        "client_id": client_id, "client_secret": client_secret,
        "refresh_token": refresh_token, "grant_type": "refresh_token"})


def users_me(access_token: str) -> dict:
    """GET /users/me — the proof that the grant belongs to a real, named account."""
    return _get_json(f"{gmail_api()}/users/me/profile", bearer=access_token)


def scopes_of(access_token: str) -> list[str]:
    info = _get_json(f"{tokeninfo_endpoint()}?access_token={urllib.parse.quote(access_token)}")
    return str(info.get("scope") or "").split()


def grant_state(address: str, keys: dict[str, str] | None = None) -> dict:
    """Measure ONE account: live or dead, whose, and what it may do. Never a guess."""
    keys = keys or keys_for(address)
    env = vault_env()
    client_id = str(env.get(keys["client"]) or "")
    client_secret = str(env.get(keys["client_secret"]) or "")
    refresh_token = str(env.get(keys["grant"]) or "")
    state = {"account": address, "transport": "google", "grant_key": keys["grant"],
             "client_key": keys["client"], "liveness": "absent", "address": "", "scopes": [],
             "expires_at": "", "detail": "", "access_token": ""}
    if not refresh_token:
        state["detail"] = f"the vault holds no {keys['grant']}"
        state["liveness"] = "dead" if address.lower() in revocations() else "absent"
        return state
    if not client_id or not client_secret:
        state["detail"] = f"the vault holds no {keys['client']} or {keys['client_secret']}"
        state["liveness"] = "dead"
        return state
    token = refresh_grant(client_id, client_secret, refresh_token)
    if not token.get("access_token"):
        state["liveness"] = "dead"
        state["detail"] = str(token.get("error") or "no access token") + (
            " — " + str(token.get("error_description")) if token.get("error_description") else "")
        return state
    state["access_token"] = str(token["access_token"])
    state["liveness"] = "live"
    try:
        state["expires_at"] = iso_in(int(token.get("expires_in") or 0))
    except (TypeError, ValueError):
        state["expires_at"] = ""
    state["scopes"] = scopes_of(state["access_token"])
    me = users_me(state["access_token"])
    addr = str((me or {}).get("emailAddress") or "")
    if addr:
        state["address"] = addr
    else:
        state["detail"] = "the grant refreshed but /users/me/profile named no address" + (
            f" ({me.get('error')})" if me.get("error") else "")
    return state


# --------------------------------------------------------------------------- the setup's measurements


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_args, **_kwargs):  # noqa: D401 — keep the 302, do not follow it
        return None


def redirect_state(client_id: str, redirect_uri: str) -> tuple[str, str]:
    """Is `redirect_uri` registered on the OAuth client? Asked of Google without signing anyone in.

    Google answers the consent URL with a 302. A registered address goes on to the sign-in page; an
    unregistered one goes to /signin/oauth/error with the reason in `authError` (base64). Measured
    2026-11-25 against the fleet client: :8767 → redirect_uri_mismatch, :8765 → /v3/signin/identifier.
    Returns (registered | mismatch | bad_client | unmeasured, detail)."""
    url = auth_endpoint() + "?" + urllib.parse.urlencode({
        "client_id": client_id, "redirect_uri": redirect_uri, "response_type": "code",
        "scope": SCOPE_GMAIL_READONLY, "access_type": "offline"})
    opener = urllib.request.build_opener(_NoRedirect)
    try:
        with opener.open(url, timeout=20) as resp:
            location, body = resp.headers.get("Location", ""), resp.read(4096).decode("utf-8", "replace")
    except urllib.error.HTTPError as exc:
        location, body = exc.headers.get("Location", ""), exc.read(4096).decode("utf-8", "replace")
    except (urllib.error.URLError, OSError) as exc:
        return "unmeasured", f"Google did not answer: {getattr(exc, 'reason', exc)}"
    parsed = urllib.parse.urlparse(location)
    reason = body
    raw = (urllib.parse.parse_qs(parsed.query).get("authError") or [""])[0]
    if raw:
        try:
            reason += base64.urlsafe_b64decode(raw + "=" * (-len(raw) % 4)).decode("utf-8", "replace")
        except (ValueError, TypeError):
            pass
    if "redirect_uri_mismatch" in reason:
        return "mismatch", f"{redirect_uri} is not an Authorized redirect URI on this client"
    if "invalid_client" in reason or "deleted_client" in reason:
        return "bad_client", "Google does not know this client id (invalid_client)"
    if location and "/error" not in parsed.path:
        return "registered", f"{redirect_uri} is registered"
    return "unmeasured", f"Google answered without a reason the setup knows ({parsed.path or 'no redirect'})"


def calendar_state(access_token: str) -> tuple[str, str]:
    """Is the Calendar API on, and does the grant reach it? One read of the calendar list.
    Returns (on | off | scope | unmeasured, detail)."""
    body = _get_json(f"{calendar_api()}/users/me/calendarList?maxResults=1", bearer=access_token)
    err = body.get("error")
    if not err:
        return "on", "the calendar answered"
    text = json.dumps(err)
    if "accessNotConfigured" in text or "SERVICE_DISABLED" in text:
        return "off", "the Google Calendar API is not turned on in this Cloud project"
    if "insufficient" in text.lower() or "ACCESS_TOKEN_SCOPE_INSUFFICIENT" in text:
        return "scope", "the grant carries no calendar scope"
    return "unmeasured", (err.get("message") if isinstance(err, dict) else str(err))[:160]


def write_status_cache(rows: list[dict]) -> None:
    """Keep the last measurement for the one status line. Liveness and detail only — no token."""
    path = status_cache_path()
    doc = {"ts": int(time.time()), "at": now_iso(),
           "accounts": [{"account": r.get("account", ""), "transport": r.get("transport", ""),
                         "grant": r.get("grant", ""), "detail": str(r.get("detail") or "")[:200]}
                        for r in rows]}
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(doc, indent=1) + "\n", encoding="utf-8")
        os.replace(tmp, path)
    except OSError:
        pass  # the line then says `unmeasured`; a cache is never worth failing a check over


# --------------------------------------------------------------------------- the loopback catcher


class Loopback:
    """A one-shot local server on 127.0.0.1, an EPHEMERAL port by default.

    Google accepts a loopback redirect whose port varies for a Desktop-app client; a Web-app client
    must have the exact URI registered, so `--port` (or GNA_CONNECT_PORT) pins it when the client is
    a Web client. Nothing else is on the wire: one GET, one page, then the socket closes."""

    def __init__(self, port: int = 0) -> None:
        self.result: dict[str, str] = {}
        self._state = ""
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_args) -> None:  # noqa: D401 — silence the default stderr log
                return

            def do_GET(self) -> None:  # noqa: N802 — the http.server contract
                parsed = urllib.parse.urlparse(self.path)
                query = urllib.parse.parse_qs(parsed.query)
                code = (query.get("code") or [""])[0]
                error = (query.get("error") or [""])[0]
                got_state = (query.get("state") or [""])[0]
                if parsed.path not in (CONNECT_PATH, "/"):
                    outer.result["error"] = "wrong_path"
                elif error:
                    outer.result["error"] = error
                    outer.result["detail"] = (query.get("error_description") or [""])[0]
                elif not code:
                    outer.result["error"] = "no_code"
                elif got_state != outer._state:
                    outer.result["error"] = "state_mismatch"
                else:
                    outer.result["code"] = code
                    outer.result["state"] = got_state
                page = (b"<!doctype html><meta charset=utf-8><title>Ymir</title>"
                        b"<body style='font:16px system-ui;padding:2rem'>"
                        + (b"<h1>Signed in</h1><p>The grant is written to the vault. You may close this tab.</p>"
                           if "code" in outer.result else
                           b"<h1>Not signed in</h1><p>Nothing was written. Return to the terminal.</p>")
                        + b"</body>")
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(page)))
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(page)
                threading.Thread(target=outer.server.shutdown, daemon=True).start()

        try:
            self.server = HTTPServer((LOOPBACK, port), Handler)
        except OSError as exc:
            if exc.errno != 98:                       # EADDRINUSE; anything else is a real fault
                raise
            # A busy port is said, never worked around: the door stops no service by itself (plan 276).
            raise SystemExit(f"connect: port {port} is held by {port_holder(port)} — nothing was signed in.\n"
                             f"help: free it, or set YMIR_OAUTH_LOOPBACK_PORT to a port registered on the "
                             f"OAuth client (:8765 is Kokoro, the house's voice — leave it running)")
        self.server.timeout = 1.0
        self.port = int(self.server.server_address[1])

    def redirect_uri(self) -> str:
        return f"http://{LOOPBACK}:{self.port}{CONNECT_PATH}"

    def wait(self, state: str, timeout: float) -> dict:
        self._state = state
        deadline = time.monotonic() + timeout
        thread = threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.2},
                                  daemon=True)
        thread.start()
        try:
            while time.monotonic() < deadline and not self.result:
                time.sleep(0.1)
        finally:
            try:
                self.server.shutdown()
            except Exception:  # noqa: BLE001 — a closed socket is the expected end
                pass
            self.server.server_close()
        return self.result or {"error": "timeout"}

    def close(self) -> None:
        try:
            self.server.server_close()
        except Exception:  # noqa: BLE001
            pass


def consent_url(client_id: str, redirect_uri: str, scope_list: list[str], state: str,
                login_hint: str = "") -> str:
    params = {
        "client_id": client_id, "redirect_uri": redirect_uri, "response_type": "code",
        "scope": " ".join(scope_list), "state": state,
        "access_type": "offline", "prompt": "consent", "include_granted_scopes": "true",
    }
    if login_hint:
        params["login_hint"] = login_hint
    return auth_endpoint() + "?" + urllib.parse.urlencode(params)


# --------------------------------------------------------------------------- verbs


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def iso_in(seconds: int) -> str:
    return (datetime.now(timezone.utc) + timedelta(seconds=int(seconds))).strftime("%Y-%m-%dT%H:%M:%SZ")


def q(value) -> str:
    return '"' + str(value).replace('"', "'").replace("\n", " ") + '"'


def cmd_google(address: str = "", port: int | None = None, timeout: float = DEFAULT_TIMEOUT,
               open_browser: bool = True, consent_url_out: str = "", print_url_only: bool = False) -> int:
    """The one button. Every step is measured; nothing is assumed about whose grant came back."""
    keys = keys_for(address) if address else {"grant": "", "client": DEFAULT_CLIENT_KEY,
                                              "client_secret": DEFAULT_CLIENT_SECRET_KEY}
    env = vault_env()
    client_id = str(env.get(keys["client"]) or "")
    client_secret = str(env.get(keys["client_secret"]) or "")
    if not client_id or not client_secret:
        print(f"connect: the fleet client is not in the vault — {keys['client']} and "
              f"{keys['client_secret']} are named and absent.\n"
              f"help: bin/vault/hodd-set.sh --set-stdin {keys['client']}  (paste the value on stdin)\n"
              f"help: this is phase C0 of plan 221 — ONE Cloud project, consent screen Internal, "
              f"one OAuth client marked 'Use this client for an AI-powered agent'", file=sys.stderr)
        return 3

    if print_url_only:
        # The consent URL alone, nothing listening (what `calendar-auth.sh --url` always printed).
        chosen = port if port is not None else connect_port()
        print(consent_url(client_id, f"http://{LOOPBACK}:{chosen}{CONNECT_PATH}", scopes(),
                          secrets.token_urlsafe(24), address))
        return 0

    listener = Loopback(port if port is not None else connect_port())
    state = secrets.token_urlsafe(24)
    url = consent_url(client_id, listener.redirect_uri(), scopes(), state, address)
    if consent_url_out:
        Path(consent_url_out).write_text(url + "\n", encoding="utf-8")
    print(f"consent: open this URL and sign in (the door waits {int(timeout)}s)\n{url}", flush=True)
    print(f"help: if Google answers redirect_uri_mismatch, add {listener.redirect_uri()} to the OAuth "
          f"client's Authorized redirect URIs (Google Cloud console → APIs & Services → Credentials), "
          f"or set YMIR_OAUTH_LOOPBACK_PORT to a port already registered there", flush=True)
    if open_browser:
        try:
            import webbrowser
            webbrowser.open(url, new=1, autoraise=True)
        except Exception:  # noqa: BLE001 — a headless seat prints the URL; that is the whole fallback
            pass
    caught = listener.wait(state, timeout)
    if "code" not in caught:
        reason = caught.get("error", "no code")
        detail = caught.get("detail") or ""
        print(f"connect: no grant — {reason}{(' · ' + detail) if detail else ''}")
        print("help: nothing was written; run the verb again when you can finish the sign-in")
        return 1

    token = _post_form(token_endpoint(), {
        "code": caught["code"], "client_id": client_id, "client_secret": client_secret,
        "redirect_uri": listener.redirect_uri(), "grant_type": "authorization_code"})
    if not token.get("refresh_token"):
        print("connect: the code was exchanged but no refresh token came back — "
              "Google sends one only on a fresh consent (prompt=consent asks for it); nothing written")
        print(f"error: {token.get('error') or 'no refresh_token'}")
        return 1

    access = str(token.get("access_token") or "")
    me = users_me(access) if access else {}
    account = str((me or {}).get("emailAddress") or address or "").strip().lower()
    if not account:
        print("connect: the code was exchanged but /users/me/profile named no address — nothing written")
        return 1

    if address and account != address.strip().lower():
        print(f"connect: asked to sign in {address.strip().lower()}, but Google answered for {account} — "
              "nothing written\nhelp: run it again and pick the asked account on Google's page")
        return 1
    keys = keys_for(account)
    if str(env.get(keys["client"]) or "") != client_id:
        print(f"connect: {account} names its own OAuth client ({keys['client']}) and this sign-in used another "
              f"— nothing written\nhelp: bin/mail/connect.sh google --account {account}")
        return 1
    home_begin()
    vault_put(keys["grant"], str(token["refresh_token"]))
    log_event("google", account, "google", "ok", keys=[keys["grant"], keys["client"], keys["client_secret"]])
    added = register_row(account, "google", keys)

    # PROVE it from the vault — re-read through the door, never from the value we still hold.
    state_row = grant_state(account, keys)
    if state_row["liveness"] != "live" or not state_row["address"]:
        print(f"account {account} · grant dead: written but unreadable through the vault "
              f"({state_row['detail'] or 'refresh failed'})")
        return 1
    print(f"account {state_row['address'] or account} · grant live · expires {state_row['expires_at']}")
    print(f"keys[3]{{kind,name,stored_in}}:")
    print(f"  {q('grant')},{q(keys['grant'])},{q('the vault, by key')}")
    print(f"  {q('client')},{q(keys['client'])},{q('the vault, by key')}")
    print(f"  {q('client_secret')},{q(keys['client_secret'])},{q('the vault, by key')}")
    print(f"register: {added} in {gna_store.ACCOUNTS}")
    if keys["grant"] == gate_grant_key():
        print("gate: this is the grant our gate sends with (systems/snotra/services/letters/mail-send.sh)")
    else:
        print(f"gate: letters leave as this account with mail-send.sh draft --from {account} — "
              "this connect door cannot send")
    print(f"scopes: {' '.join(state_row['scopes']) or 'unmeasured'}")
    share_with_fleet(account)
    return 0


def cmd_check(address: str = "") -> int:
    """The boot check. A dead grant is reported as DEAD — never as a quiet inbox."""
    declared = gna_store.declared_accounts()
    targets = [address.lower()] if address else sorted(declared)
    if not targets:
        print("accounts[0]{account,state,detail}:")
        print(f'  {q("—")},{q("absent")},{q("no account is declared — hodd/memory/mail/accounts.yaml")}')
        print("result: ABSENT — nobody can read or send, and this is not an empty inbox")
        return 3
    rows = []
    worst = 0
    for account in targets:
        transport = transport_of(account)
        if transport == "imap":
            state = imap_state(account)
            rows.append((account, transport, state))
            worst = max(worst, 0 if state["liveness"] == "live" else 1)
            continue
        state = grant_state(account)
        rows.append((account, transport, state))
        worst = max(worst, 0 if state["liveness"] == "live" else 1)
    write_status_cache([{"account": a, "transport": t, "grant": s["liveness"], "detail": s.get("detail", "")}
                        for a, t, s in rows])
    for account, transport, state in rows:
        if state["liveness"] == "live":
            print(f"account {state.get('address') or account} · grant live · expires "
                  f"{state.get('expires_at') or 'unmeasured'}")
        else:
            print(f"account {account} · grant dead: {state['detail'] or 'no reason given'}")
    if worst:
        print("help: re-run `bin/mail/connect.sh google` (or `imap`) for that account; "
              "an empty inbox is not the same as a dead grant")
    return worst


def imap_state(address: str) -> dict:
    """Measure an IMAP account with the importer's own reader: LOGIN, then EXAMINE."""
    keys = keys_for(address)
    env = vault_env()
    state = {"account": address, "transport": "imap", "liveness": "absent", "detail": "",
             "count": "", "mailbox": ""}
    values = {field: str(env.get(keys[field]) or "") for field in ("host", "port", "tls", "user", "password")}
    missing = [keys[f] for f in ("host", "user", "password") if not values[f]]
    if missing:
        state["detail"] = "the vault holds no " + ", ".join(missing)
        state["liveness"] = "dead" if address.lower() in revocations() else "absent"
        return state
    try:
        port = int(values["port"]) if values["port"] else gna_import.IMAP_DEFAULT_PORT
    except ValueError:
        state["detail"] = f"the vault's port for {address} is not a number"
        state["liveness"] = "dead"
        return state
    target = {"host": values["host"], "port": port,
              "tls": values["tls"] or IMAP_DEFAULT_TLS, "user": values["user"],
              "password": values["password"], "mailbox": IMAP_DEFAULT_MAILBOX}
    try:
        conn = gna_import.imap_connect(target)
    except Exception as exc:  # noqa: BLE001 — every failure here is a dead door, named loudly
        state["detail"] = redact(f"LOGIN refused: {exc}", values["password"])[:200]
        return state
    try:
        typ, data = conn.select(target["mailbox"], readonly=True)
        state["mailbox"] = target["mailbox"]
        if typ != "OK":
            state["detail"] = f"EXAMINE {target['mailbox']} was refused"
            return state
        state["count"] = (data or [b""])[0].decode("utf-8", "replace") if data else ""
        state["liveness"] = "live"
    finally:
        try:
            conn.logout()
        except Exception:  # noqa: BLE001
            pass
    return state


def cmd_imap(address: str, host: str = "", port: str = "", tls: str = "",
             mailbox: str = "", password_stdin: bool = False) -> int:
    """The guest road: three fields, proved by a real LOGIN and a real EXAMINE."""
    address = (address or "").strip().lower()
    if not gna_store.ACCOUNT_RE.match(address):
        print(f"connect: --address must be an address, not {address!r}", file=sys.stderr)
        return 2
    keys = keys_for(address)
    env = vault_env()
    domain = address.rsplit("@", 1)[1]
    host = (host or env.get(keys["host"]) or "").strip()
    derived = ""
    if not host:
        derived = f"imap.{domain}"
        host = derived
    port_raw = (port or env.get(keys["port"]) or "").strip()
    try:
        port_no = int(port_raw) if port_raw else gna_import.IMAP_DEFAULT_PORT
    except ValueError:
        print(f"connect: --port must be a number, not {port_raw!r}", file=sys.stderr)
        return 2
    tls_mode = (tls or env.get(keys["tls"]) or "").strip().lower() or IMAP_DEFAULT_TLS
    if tls_mode not in ("ssl", "starttls", "none"):
        print(f"connect: tls must be ssl, starttls or none — not {tls_mode!r}", file=sys.stderr)
        return 2
    if tls_mode == "none" and not gna_import._is_loopback(host):  # noqa: SLF001 — the importer's own test
        print(f"connect: refusing an unencrypted session to {host} — raise TLS instead", file=sys.stderr)
        return 2
    mailbox = (mailbox or IMAP_DEFAULT_MAILBOX).strip() or IMAP_DEFAULT_MAILBOX

    password = ""
    if password_stdin or not sys.stdin.isatty():
        password = (sys.stdin.readline() or "").rstrip("\n")
    else:
        password = getpass.getpass(f"app password for {address}: ")
    if not password:
        print("connect: no app password was given — nothing was tried and nothing was written",
              file=sys.stderr)
        return 2

    if derived:
        print(f"host: {host} (derived from the address; pass --host to override)")
    target = {"host": host, "port": port_no, "tls": tls_mode, "user": address,
              "password": password, "mailbox": mailbox}
    try:
        conn = gna_import.imap_connect(target)
    except Exception as exc:  # noqa: BLE001 — one loud line, never the password
        print(redact(f"imap: LOGIN refused for {address} at {host}:{port_no} · {exc}", password))
        print("help: an app password needs 2-Step Verification on the Google account; "
              "a normal password is refused by IMAP")
        return 1
    try:
        typ, data = conn.select(mailbox, readonly=True)
        if typ != "OK":
            print(redact(f"imap: LOGIN succeeded for {address} but EXAMINE {mailbox} was refused", password))
            return 1
        count = (data or [b""])[0].decode("utf-8", "replace") if data else ""
    finally:
        try:
            conn.logout()
        except Exception:  # noqa: BLE001
            pass

    home_begin()
    vault_put(keys["host"], host)
    vault_put(keys["port"], str(port_no))
    vault_put(keys["tls"], tls_mode)
    vault_put(keys["user"], address)
    vault_put(keys["password"], password)
    added = register_row(address, "imap", keys)
    log_event("imap", address, "imap", "ok", keys=[keys["host"], keys["port"], keys["user"], keys["password"]],
              mailbox=mailbox)

    print(f"mailbox {address} · {mailbox} · {count} messages")
    print(f"keys[4]{{kind,name}}:")
    for kind in ("host", "user", "password"):
        print(f"  {q(kind)},{q(keys[kind])}")
    print(f"  {q('port')},{q(keys['port'])}")
    print(f"register: {added} in {gna_store.ACCOUNTS}")
    print("send: refused here by design — a guest's mail is READ; sending stays on our gate")
    share_with_fleet(address)
    return 0


def deliverability(address: str) -> tuple[str, str]:
    """Deliverable, measured by `bin/mail/addresses.sh`'s own register (gna_addresses.register)."""
    rows = gna_addresses.register()
    for row in rows:
        if row["address"] == address:
            return ({"yes": "yes", "unproven": "declared", "no": "no"}.get(row["deliverable"], "no"),
                    row.get("reason") or "")
    # Not a house address: measure the DOMAIN it lives on, the same way the register does.
    domain = address.rsplit("@", 1)[1] if "@" in address else ""
    if not domain:
        return "no", "not an address"
    mx = gna_addresses.mx_state(domain)
    state = mx.get("state")
    if state == "present":
        return "yes", ", ".join(mx.get("mx") or [])
    return "no", str(mx.get("note") or state or "no MX")


GOOGLE_MX_SUFFIXES = (".google.com", ".googlemail.com", "google.com", "googlemail.com")
GOOGLE_CONSUMER_DOMAINS = ("gmail.com", "googlemail.com")


def mail_road(address: str) -> tuple[str, str]:
    """Which road an address signs in by, measured: ("google" | "imap" | "unknown", why). Plan 397 step 2.

    Google's own consumer domains need no lookup. Any other domain is asked for its MX: a domain whose mail
    servers are Google's signs in with Google; one with other mail servers is an IMAP mailbox; a domain whose
    MX cannot be read is said as unknown, never guessed."""
    domain = address.rsplit("@", 1)[1].lower() if "@" in address else ""
    if not domain:
        return "unknown", "not an address"
    google_domains = tuple(env_str("GNA_GOOGLE_DOMAINS", " ".join(GOOGLE_CONSUMER_DOMAINS)).split())
    if domain in google_domains:
        return "google", f"{domain} is Google's own mail"
    mx = gna_addresses.mx_state(domain)
    hosts = [str(h).rstrip(".").lower() for h in (mx.get("mx") or [])]
    if mx.get("state") != "present" or not hosts:
        return "unknown", str(mx.get("note") or mx.get("state") or "no MX")
    if any(h.endswith(GOOGLE_MX_SUFFIXES) for h in hosts):
        return "google", "its mail servers are Google's (" + ", ".join(hosts[:2]) + ")"
    return "imap", "its mail servers are not Google's (" + ", ".join(hosts[:2]) + ")"


def cmd_add(address: str, check_only: bool = False, open_browser: bool = True,
            timeout: float = DEFAULT_TIMEOUT) -> int:
    """Add an email address in one step (plan 397): measure its road, then take it — nothing else to choose."""
    address = (address or "").strip().lower()
    if "@" not in address:
        print("connect: add needs an address — bin/mail/connect.sh add you@example.org", file=sys.stderr)
        return 2
    if address in gna_store.declared_accounts():
        _say("✔", f"{address} is already connected — bin/mail/connect.sh status --account {address}")
        return 0
    road, why = mail_road(address)
    if road == "google":
        _say("…", f"{address}: Google sign-in — {why}")
        if check_only:
            print(f"next: bin/mail/connect.sh setup --account {address}")
            return 0
        return cmd_setup(address=address, timeout=timeout, open_browser=open_browser)
    if road == "imap":
        _say("…", f"{address}: an IMAP mailbox — {why}")
        if check_only:
            print(f"next: bin/mail/connect.sh imap --address {address}   (it asks for the app password)")
            return 0
        return cmd_imap(address)
    _say("✗", f"{address}: the road could not be measured — {why}")
    print(f"choose it yourself: bin/mail/connect.sh setup --account {address}   (Google) · "
          f"bin/mail/connect.sh imap --address {address}   (any other mailbox)")
    return 3


def cmd_status(address: str = "", offline: bool = False) -> int:
    """The honesty line: readable · sendable · deliverable, per account, measured."""
    declared = gna_store.declared_accounts()
    targets = [address.lower()] if address else sorted(declared)
    if not targets:
        print("accounts[0]{account,transport,readable,sendable,deliverable,grant,checked,detail}:")
        print(f'  {q("—")},{q("—")},{q("no")},{q("no")},{q("—")},{q("absent")},{q(now_iso())},'
              f'{q("no account is declared — hodd/memory/mail/accounts.yaml")}')
        print("result: ABSENT — a desk with no account cannot read, send or receive")
        return 3

    rows = []
    worst = 0
    revoked = revocations()
    for account in targets:
        transport = transport_of(account)
        keys = keys_for(account)
        grant_key = keys["password"] if transport == "imap" else keys["grant"]
        if offline:
            rows.append({"account": account, "transport": transport, "readable": "unmeasured",
                         "sendable": "unmeasured", "deliverable": "unmeasured",
                         "grant": "unmeasured", "checked": now_iso(),
                         "detail": "--offline: nothing was measured"})
            worst = max(worst, 3)
            continue
        if transport == "imap":
            state = imap_state(account)
            scopes_: list[str] = []
        else:
            state = grant_state(account, keys)
            scopes_ = state.get("scopes") or []
        live = state["liveness"] == "live"
        readable = "yes" if live else "no"
        if transport == "imap":
            sendable = "no — the gate sends by Gmail API"
        elif grant_key == gate_grant_key() and SCOPE_GMAIL_SEND in scopes_:
            sendable = "yes (our gate)"
        elif grant_key == gate_grant_key():
            sendable = "no — the grant carries no gmail.send"
        elif live and SCOPE_GMAIL_SEND in scopes_:
            sendable = "yes — through the gate with --from"
        else:
            sendable = f"no — sends stay on {gate_grant_key()}"
        deliverable, why = deliverability(account)
        detail = state.get("detail") or why
        if account in revoked and not live:
            detail = detail or "revoked by bin/mail/connect.sh revoke"
        rows.append({"account": account, "transport": transport, "readable": readable,
                     "sendable": sendable, "deliverable": deliverable,
                     "grant": state["liveness"], "checked": now_iso(), "detail": detail})
        if not live:
            worst = max(worst, 1)

    if not offline:
        write_status_cache(rows)
    # (after the cache: the one mail line judges declared mailboxes, and a pending one is not dead)
    # Plan 398 F5: a pending account is listed, never hidden — an agent that reads status sees it
    # before asking the operator for a console step. It is not measured, and it is not a failure.
    if not address:
        for account in sorted(gna_store.pending_accounts()):
            if account in declared:
                continue
            rows.append({"account": account, "transport": transport_of(account), "readable": "no",
                         "sendable": "no", "deliverable": "unmeasured", "grant": "pending",
                         "checked": now_iso(),
                         "detail": f"pending — never signed in: bin/mail/connect.sh setup --account {account}"})
    print(f"accounts[{len(rows)}]{{account,transport,readable,sendable,deliverable,grant,checked,detail}}:")
    for row in rows:
        print("  " + ",".join(q(row[k]) for k in ("account", "transport", "readable", "sendable",
                                                  "deliverable", "grant", "checked", "detail")))
    counts = {k: sum(1 for r in rows if r["readable"] == k) for k in ("yes", "no", "unmeasured")}
    print(f"counts{{readable,sendable,deliverable,unmeasured}}:")
    print("  " + ",".join(q(str(v)) for v in (
        counts["yes"],
        sum(1 for r in rows if str(r["sendable"]).startswith("yes")),
        sum(1 for r in rows if r["deliverable"] == "yes"),
        counts["unmeasured"])))
    print(f"register: {gna_store.ACCOUNTS}")
    print("law: sending happens only at systems/snotra/services/letters/mail-send.sh — "
          "the operator's word is bound to the RFC822 bytes")
    return 0 if worst == 0 else worst


def cmd_revoke(address: str) -> int:
    """Revocation as a verb: the vault key goes dark, and the door says what stopped."""
    address = (address or "").strip().lower()
    declared = gna_store.declared_accounts()
    if not address:
        print(f"revoke: name an account — declared: {', '.join(sorted(declared)) or 'none'}",
              file=sys.stderr)
        return 2
    if address not in declared:
        print(f"revoke: {address} is not a declared account — declared: "
              f"{', '.join(sorted(declared)) or 'none'}", file=sys.stderr)
        return 2
    transport = transport_of(address)
    keys = keys_for(address)
    key = keys["password"] if transport == "imap" else keys["grant"]
    if not vault_get(key):
        print(f"revoked {address} · already dark: the vault holds no {key}")
        log_event("revoke", address, transport, "already-dark", key=key)
        return 0
    vault_delete(key)
    still = grant_state(address, keys) if transport != "imap" else imap_state(address)
    log_event("revoke", address, transport, "ok", key=key)
    print(f"revoked {address} · {key} is dark in the vault")
    if still["liveness"] == "live":
        print("connect: WARNING — the door still answered after the key was cleared; "
              "the vault may be serving a stale plaintext (see hodd.sh resolve_secret)")
    if transport == "imap":
        print("stopped[3]{what,why}:")
        print(f'  {q("reading mail")},{q("bin/mail/gna_import.py resolves " + key + " and now refuses")}')
        print(f'  {q("the desk")},{q("its account scope is unchanged; every read of it fails loudly")}')
        print(f'  {q("sending")},{q("nothing — an imap account never sends; the gate is untouched")}')
    else:
        print("stopped[3]{what,why}:")
        print(f'  {q("reading and drafting")},{q("the refresh now returns invalid_grant")}')
        print(f'  {q("calendar")},{q("same grant, same token endpoint — also dead")}')
        print(f'  {q("sending")},{q("mail-send.sh refreshes " + key + " and cannot; no letter leaves")}')
    print("note: the register row is left as written (Rule 06) — the revocation is an event in "
          "hodd/memory/mail/connect-log.jsonl")
    return 0


# --------------------------------------------------------------------------- the one status line (plan 375 B5)


DEFAULT_LINE_MAX_AGE = 3600  # older than an hour, the line measures again (unless --cached)


def _measure_all() -> list[dict]:
    rows = []
    for account in sorted(gna_store.declared_accounts()):
        transport = transport_of(account)
        state = imap_state(account) if transport == "imap" else grant_state(account)
        rows.append({"account": account, "transport": transport, "grant": state["liveness"],
                     "detail": state.get("detail", "")})
    write_status_cache(rows)
    return rows


def mail_line(cached_only: bool = False, max_age: int = DEFAULT_LINE_MAX_AGE) -> dict:
    """One line: is every declared mailbox still readable? Read from the last measurement; measured
    again when that is older than `max_age` (never, with `cached_only` — the digest must not wait)."""
    if not gna_store.declared_accounts():
        return {"state": "absent", "line": "mail: no account connected — run bin/mail/connect.sh setup",
                "dead": [], "age_s": None}
    doc: dict = {}
    try:
        doc = json.loads(status_cache_path().read_text(encoding="utf-8"))
    except (OSError, ValueError):
        doc = {}
    age = int(time.time()) - int(doc.get("ts") or 0) if doc else None
    # `--max-age 0` always measures: a reading from the same second is still a reading of the past
    if (age is None or max_age <= 0 or age > max_age) and not cached_only:
        rows = _measure_all()
        age = 0
    elif doc:
        rows = doc.get("accounts") or []
    else:
        return {"state": "unmeasured", "line": "mail: unmeasured — run bin/mail/connect.sh google --check",
                "dead": [], "age_s": None}
    dead = [r for r in rows if r.get("grant") != "live"]
    when = "just now" if not age or age < 60 else (f"{age // 60} min ago" if age < 7200 else f"{age // 3600} h ago")
    if dead:
        first = dead[0]
        why = str(first.get("detail") or first.get("grant") or "dead")[:80]
        more = f" (+{len(dead) - 1} more)" if len(dead) > 1 else ""
        return {"state": "RED", "dead": [r.get("account") for r in dead], "age_s": age,
                "line": f"mail: RED — {first.get('account')} cannot be read: {why}{more} · "
                        f"measured {when} · fix: bin/mail/connect.sh setup"}
    return {"state": "ok", "dead": [], "age_s": age,
            "line": f"mail: ok — {len(rows)} account(s) readable, sending only through the letters gate · "
                    f"measured {when}"}


def cmd_line(cached_only: bool = False, max_age: int = DEFAULT_LINE_MAX_AGE, as_json: bool = False) -> int:
    result = mail_line(cached_only, max_age)
    print(json.dumps(result) if as_json else result["line"])
    return {"ok": 0, "RED": 1}.get(result["state"], 3)


# --------------------------------------------------------------------------- the guided setup (plan 375 B2)


CLIENT_ID_RE = re.compile(r"^[0-9]+-[A-Za-z0-9_]+\.apps\.googleusercontent\.com$")


def _say(mark: str, text: str) -> None:
    print(f"  {mark} {text}", flush=True)


def _open(url: str, enabled: bool) -> None:
    if not enabled:
        return
    try:
        import webbrowser
        webbrowser.open(url, new=2, autoraise=True)
    except Exception:  # noqa: BLE001 — the link is printed; opening it is only a kindness
        pass


def _client_guide(redirect_uri: str, own_for: str = "") -> None:
    if own_for:
        print(f"  {own_for} has an OAuth client of its own. Make it while signed in to Google as {own_for}.")
        print("  Audience: 'Internal' if the address is in a Google Workspace; otherwise 'External', then "
              "'Publish app'")
        print("  (an app left in Testing loses its sign-in after seven days). Five pages:")
    else:
        print("  The house needs one Google OAuth client. It is made once, by the operator, in five pages:")
    where = "for that account (see above)" if own_for else "inside your Workspace organisation"
    audience = "as above" if own_for else "Internal"
    print(f"    1. Create a project {where}:  {CONSOLE['project']}")
    print(f"    2. Turn on the Gmail API:                               {CONSOLE['gmail_api']}")
    print(f"       and the Google Calendar API:                         {CONSOLE['calendar_api']}")
    print(f"    3. Consent screen (Branding), then Audience → {audience}:  {CONSOLE['consent']}")
    print(f"    4. Create the client: type 'Web application':          {CONSOLE['client']}")
    print(f"    5. On that client, under 'Authorized redirect URIs', add exactly:  {redirect_uri}")
    print("  Google then shows a Client ID and a Client secret. Paste them here; they go straight into the vault.")


def _read_client(client_stdin: bool) -> tuple[str, str] | None:
    if client_stdin:
        lines = [ln.strip() for ln in sys.stdin.read().splitlines() if ln.strip()]
        return (lines[0], lines[1]) if len(lines) >= 2 else ("", "")
    if not sys.stdin.isatty():
        return None
    cid = input("  Client ID: ").strip()
    secret = getpass.getpass("  Client secret (not shown): ").strip()
    return cid, secret


def _last_connected_account() -> str:
    try:
        lines = connect_log_path().read_text(encoding="utf-8").splitlines()
    except OSError:
        return ""
    for raw in reversed(lines):
        try:
            ev = json.loads(raw)
        except ValueError:
            continue
        if ev.get("verb") == "google" and ev.get("result") == "ok":
            return str(ev.get("account") or "")
    return ""


def cmd_setup(address: str = "", port: int | None = None, timeout: float = DEFAULT_TIMEOUT,
              open_browser: bool = True, client_stdin: bool = False, again: bool = False,
              check_only: bool = False, new_client: bool = False, consent_url_out: str = "") -> int:
    """`connect.sh setup` — the first run, guided. Four steps, each one MEASURED before the next:
    the client in the vault · its redirect address registered · one sign-in · the APIs answering.
    It automates only what the operator did by hand; it cannot send, and it prints no secret."""
    chosen = port if port is not None else connect_port()
    redirect_uri = f"http://{LOOPBACK}:{chosen}{CONNECT_PATH}"
    failed = False
    print("mail setup — four steps; each is checked before the next")

    # ── 1. the client ────────────────────────────────────────────────────────────────────────────
    print("step 1 of 4 · the OAuth client in the vault")
    env = vault_env()
    # an account whose row names its own client is set up with THAT pair; every other uses the house's
    named = keys_for(address) if address else {}
    client_key = named.get("client") or DEFAULT_CLIENT_KEY
    secret_key = named.get("client_secret") or DEFAULT_CLIENT_SECRET_KEY
    own_for = address.strip().lower() if client_key != DEFAULT_CLIENT_KEY else ""
    again_cmd = "bin/mail/connect.sh setup" + (f" --account {own_for}" if own_for else "")
    client_id = str(env.get(client_key) or "")
    have = bool(client_id and env.get(secret_key))
    if have and not new_client:
        _say("✔", f"{client_key} and {secret_key} are in the vault")
    elif check_only:
        _say("✗", f"the vault holds no {client_key} / {secret_key}")
        _client_guide(redirect_uri, own_for)
        print(f"result: NOT READY — run `{again_cmd}` in a terminal to add the client")
        return 3
    else:
        _client_guide(redirect_uri, own_for)
        for page in ("project", "gmail_api", "calendar_api", "consent", "client"):
            hint = "?" + urllib.parse.urlencode({"authuser": own_for}) if own_for else ""
            _open(CONSOLE[page] + hint, open_browser)
        got = _read_client(client_stdin)
        if got is None:
            print(f"result: WAITING — no terminal to ask in. Run `{again_cmd}` in a terminal, "
                  "or pipe the two values: printf '%s\\n%s\\n' ID SECRET | connect.sh setup --client-stdin")
            return 3
        new_id, new_secret = got
        if not CLIENT_ID_RE.match(new_id):
            print("  ✗ that is not a Google OAuth client id (it ends in .apps.googleusercontent.com) — nothing stored")
            return 2
        if not new_secret or re.search(r"\s", new_secret):
            print("  ✗ the client secret is empty or has spaces in it — nothing stored")
            return 2
        vault_put(client_key, new_id)
        vault_put(secret_key, new_secret)
        env = vault_env()
        if env.get(client_key) != new_id or env.get(secret_key) != new_secret:
            print("  ✗ the vault did not give the client back after storing it — stop and check bin/vault/hodd.sh")
            return 1
        client_id = new_id
        log_event("setup-client", own_for, "google", "ok", keys=[client_key, secret_key])
        _say("✔", f"sealed in the vault as {client_key} and {secret_key} (read back, not printed)")

    # ── 2. the redirect address ──────────────────────────────────────────────────────────────────
    print("step 2 of 4 · the sign-in's return address is registered on the client")
    if chosen == 0:
        _say("–", "ephemeral port: a Desktop-app client accepts any loopback address, nothing to register")
    else:
        verdict, detail = redirect_state(client_id, redirect_uri)
        if verdict == "registered":
            _say("✔", detail)
        elif verdict == "mismatch":
            _say("✗", f"Google answers redirect_uri_mismatch: {detail}")
            print(f"  fix: open {CONSOLE['clients']}, choose the client, add {redirect_uri} under "
                  "'Authorized redirect URIs', press Save, wait a minute, then run setup again")
            print("  (or set YMIR_OAUTH_LOOPBACK_PORT to a port that IS registered — never :8765, that is "
                  "Kokoro, the house's voice)")
            _open(CONSOLE["clients"], open_browser)
            print("result: NOT READY — nothing was signed in")
            return 1
        elif verdict == "bad_client":
            _say("✗", detail)
            print(f"  fix: create a client ({CONSOLE['client']}) and run `bin/mail/connect.sh setup --new-client`")
            print("result: NOT READY — nothing was signed in")
            return 1
        else:
            _say("?", f"{detail} — going on; the sign-in itself will say so if the address is not registered")

    # ── 3. one sign-in ───────────────────────────────────────────────────────────────────────────
    print("step 3 of 4 · one sign-in (mail, drafts, the gate's send scope, calendar)")
    declared = gna_store.declared_accounts()
    candidates = [address.lower()] if address else sorted(a for a in declared if transport_of(a) == "google")
    account, state = "", {}
    for cand in candidates:
        if cand not in declared:
            continue
        st = grant_state(cand)
        if st["liveness"] == "live":
            account, state = cand, st
            break
    missing = [s for s in DEFAULT_SCOPES if state and s not in (state.get("scopes") or [])]
    # a grant from before plan 398 lacks only Drive: the desk still works, so --check passes and says so
    missing_required = [s for s in missing if s in REQUIRED_SCOPES]
    if account and missing and not missing_required and check_only and not again:
        _say("✔", f"{state.get('address') or account} is signed in · grant live · "
                  f"expires {state.get('expires_at') or 'unmeasured'}")
        _say("…", f"{account} lacks drive.readonly — Google Docs stay unreadable until "
                  f"`connect.sh setup --account {account}` signs in once more")
    elif account and not missing and not again:
        _say("✔", f"{state.get('address') or account} is signed in · grant live · "
                  f"expires {state.get('expires_at') or 'unmeasured'} (--again signs in afresh)")
    elif check_only:
        why = (f"{account} lacks {', '.join(m.rsplit('/', 1)[-1] for m in missing)}" if account
               else "no live Google grant is declared")
        _say("✗", why)
        failed = True
    else:
        if missing and account:
            _say("…", f"{account} lacks {', '.join(m.rsplit('/', 1)[-1] for m in missing)} — signing in once more "
                      "(Google keeps what was granted before)")
        rc = cmd_google(address=address or account, port=port, timeout=timeout, open_browser=open_browser,
                        consent_url_out=consent_url_out)
        if rc != 0:
            print("result: NOT READY — the sign-in did not finish; nothing else was changed")
            return rc
        account = (address or account or _last_connected_account()).lower()
        state = grant_state(account) if account else {}
        _say("✔" if state.get("liveness") == "live" else "✗", f"{account or 'the account'} signed in")
        failed = failed or state.get("liveness") != "live"

    # ── 4. the APIs ──────────────────────────────────────────────────────────────────────────────
    print("step 4 of 4 · Gmail and Calendar answer this grant")
    if state.get("liveness") == "live" and state.get("access_token"):
        if state.get("address"):
            _say("✔", "the Gmail API answers (/users/me/profile names the account)")
        else:
            _say("✗", f"the Gmail API did not name the account — turn it on: {CONSOLE['gmail_api']}")
            failed = True
        verdict, detail = calendar_state(state["access_token"])
        if verdict == "on":
            _say("✔", "the Calendar API answers")
        elif verdict == "off":
            _say("✗", f"{detail} — turn it on: {CONSOLE['calendar_api']}")
            _open(CONSOLE["calendar_api"], open_browser and not check_only)
            failed = True
        elif verdict == "scope":
            _say("✗", f"{detail} — run `bin/mail/connect.sh setup --again`")
            failed = True
        else:
            _say("?", f"the calendar could not be measured: {detail}")
    else:
        _say("–", "no live grant to ask with (step 3)")

    _measure_all()
    print(mail_line(cached_only=True)["line"])
    print("law: sending happens only at systems/snotra/services/letters/mail-send.sh — setup cannot send")
    print("result: " + ("NOT READY — fix the ✗ above and run setup again" if failed else "READY"))
    return 1 if failed else 0


# --------------------------------------------------------------------------- help


def usage() -> None:
    print("""connect.sh — one button to a signed-in mailbox, and the honest line per account

  connect.sh add <address> [--check] [--no-browser]
      add an email address in one step: its mail servers are measured, then the Google sign-in or the
      IMAP road is taken. --check names the road and the next command, and changes nothing.

  connect.sh setup [--account ADDR] [--check] [--again] [--new-client] [--no-browser] [--client-stdin]
      (an account whose row names its own client keys is set up with that client)
      the first run, guided: the OAuth client into the vault (it opens the five console pages and
      asks for the two values), its return address registered, one sign-in, Gmail and Calendar
      answering. Each step is measured before the next. --check measures and changes nothing.

  connect.sh line [--cached] [--max-age S] [--json]
      one line: is every mailbox still readable. The Sága digest and the trouble panel read it.

  connect.sh google [--account ADDR] [--port N] [--no-browser] [--timeout S] [--print-url]
      the one sign-in: consent URL, loopback redirect, code exchange, the refresh token
      written to the vault BY KEY, proved with one GET /users/me/profile.
      Prints: account <address> · grant live · expires <t>

  connect.sh google --check [--account ADDR]
      the boot check per account. A dead grant prints `grant dead: <reason>` — never an
      empty inbox. Exit 1 when any account is dead, 3 when none is declared.

  connect.sh imap --address ADDR [--host H] [--port N] [--tls ssl|starttls|none]
                  [--mailbox INBOX] [--password-stdin]
      the guest road: address + app password, proved by a real LOGIN and a real EXAMINE.
      The password is read on stdin (or a prompt) and never echoed, never in argv.

  connect.sh status [--account ADDR] [--offline]
      per account: readable · sendable · deliverable (deliverable is the register's own
      measurement — bin/mail/addresses.sh). Exit 1 when an account is unreadable.

  connect.sh revoke <account>
      revocation as a verb: the vault key goes dark and the door names what stopped.

  connect.sh --self-test        every proof above, offline, against fixtures on loopback

Sending is NOT here: it happens only at systems/snotra/services/letters/mail-send.sh, where the
operator's word is bound to the exact RFC822 bytes (plan 221 §4).""")


# --------------------------------------------------------------------------- the proofs


def _await_file(path: Path, timeout: float) -> str:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            text = path.read_text(encoding="utf-8").strip()
            if text:
                return text
        except OSError:
            pass
        time.sleep(0.1)
    return ""


class _FixtureHttp(threading.Thread):
    """The token door, the tokeninfo door and GET /users/me — on loopback, for the proofs only."""

    daemon = True
    ACCESS = "fixture-access-token"
    REFRESH = "fixture-refresh-token"
    SCOPE = " ".join(DEFAULT_SCOPES)
    ADDRESS = "guest@example.org"

    def __init__(self) -> None:
        super().__init__()
        self.mode = "live"           # live | dead
        self.calendar = "on"         # on | off  (the Calendar API turned on in the Cloud project, or not)
        self.registered: set[int] = set()   # the loopback ports registered as redirect URIs
        self.requests: list[dict] = []
        from http.server import BaseHTTPRequestHandler

        outer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_a) -> None:
                return

            def _send(self, code: int, body: dict) -> None:
                raw = json.dumps(body).encode()
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

            def do_POST(self) -> None:  # noqa: N802
                length = int(self.headers.get("Content-Length") or 0)
                form = urllib.parse.parse_qs(self.rfile.read(length).decode("utf-8", "replace"))
                outer.requests.append({"path": self.path, "form": {k: v[0] for k, v in form.items()}})
                if self.path != "/token":
                    self._send(404, {"error": "not_found"})
                    return
                if outer.mode == "dead":
                    self._send(400, {"error": "invalid_grant",
                                     "error_description": "Token has been expired or revoked."})
                    return
                if form.get("grant_type", [""])[0] == "authorization_code":
                    self._send(200, {"access_token": outer.ACCESS, "expires_in": 3599,
                                     "refresh_token": outer.REFRESH, "scope": outer.SCOPE,
                                     "token_type": "Bearer"})
                else:
                    self._send(200, {"access_token": outer.ACCESS, "expires_in": 3599,
                                     "scope": outer.SCOPE, "token_type": "Bearer"})

            def do_GET(self) -> None:  # noqa: N802
                parsed = urllib.parse.urlparse(self.path)
                if parsed.path == "/tokeninfo":
                    self._send(200, {"scope": outer.SCOPE, "expires_in": 3599})
                elif parsed.path == "/gmail/v1/users/me/profile":
                    if self.headers.get("Authorization", "") != "Bearer " + outer.ACCESS:
                        self._send(401, {"error": {"message": "no bearer"}})
                    else:
                        self._send(200, {"emailAddress": outer.ADDRESS})
                elif parsed.path == "/auth":
                    # Google's consent door, as measured 2026-11-25: always a 302; an unknown client or
                    # an unregistered redirect goes to /signin/oauth/error with the reason in authError.
                    qs = urllib.parse.parse_qs(parsed.query)
                    red = urllib.parse.urlparse((qs.get("redirect_uri") or [""])[0])
                    if (qs.get("client_id") or [""])[0].startswith("unknown-"):
                        reason = "Error 401: invalid_client"
                    elif red.port in outer.registered:
                        reason = ""
                    else:
                        reason = "Error 400: redirect_uri_mismatch"
                    where = ("/v3/signin/identifier?flowName=GeneralOAuthFlow" if not reason else
                             "/signin/oauth/error?authError="
                             + base64.urlsafe_b64encode(reason.encode()).decode().rstrip("="))
                    self.send_response(302)
                    self.send_header("Location", f"http://127.0.0.1:{outer.port}{where}")
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                elif parsed.path == "/calendar/v3/users/me/calendarList":
                    if outer.calendar == "off":
                        self._send(403, {"error": {"code": 403, "status": "PERMISSION_DENIED",
                                                   "message": "Google Calendar API has not been used in project 1",
                                                   "errors": [{"reason": "accessNotConfigured"}]}})
                    else:
                        self._send(200, {"items": []})
                else:
                    self._send(404, {"error": "not_found"})

        self.server = HTTPServer(("127.0.0.1", 0), Handler)
        self.port = int(self.server.server_address[1])

    def run(self) -> None:
        self.server.serve_forever(poll_interval=0.2)

    def stop(self) -> None:
        self.server.shutdown()
        self.server.server_close()


class _FixtureImap(threading.Thread):
    """Enough IMAP to prove a LOGIN and an EXAMINE: greeting, CAPABILITY, LOGIN, EXAMINE, LOGOUT."""

    daemon = True

    def __init__(self, user: str, password: str, exists: int = 7) -> None:
        super().__init__()
        import socket as _socket
        self.user, self.password, self.exists = user, password, exists
        self.stop_flag = False
        self.sock = _socket.socket(_socket.AF_INET, _socket.SOCK_STREAM)
        self.sock.setsockopt(_socket.SOL_SOCKET, _socket.SO_REUSEADDR, 1)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(5)
        self.sock.settimeout(0.5)
        self.port = int(self.sock.getsockname()[1])

    def run(self) -> None:
        while not self.stop_flag:
            try:
                conn, _peer = self.sock.accept()
            except Exception:  # noqa: BLE001 — a timeout is how this loop checks its flag
                continue
            threading.Thread(target=self.serve, args=(conn,), daemon=True).start()

    def serve(self, conn) -> None:
        stream = conn.makefile("rwb")
        stream.write(b"* OK fixture ready\r\n")
        stream.flush()
        try:
            while True:
                line = stream.readline()
                if not line:
                    break
                text = line.decode("utf-8", "replace").rstrip("\r\n")
                tag, _, rest = text.partition(" ")
                cmd = (rest.split(" ", 1)[0] if rest else "").upper()
                if cmd == "CAPABILITY":
                    stream.write(b"* CAPABILITY IMAP4rev1 AUTH=PLAIN\r\n"
                                 + tag.encode() + b" OK CAPABILITY completed\r\n")
                elif cmd == "LOGIN":
                    tokens = [quoted or bare for quoted, bare in
                              re.findall(r'"((?:[^"\\]|\\.)*)"|(\S+)', rest)]
                    who = tokens[1:] if tokens and tokens[0].upper() == "LOGIN" else tokens
                    if (len(who) >= 2 and who[0].strip('"') == self.user
                            and who[1].strip('"') == self.password):
                        stream.write(tag.encode() + b" OK LOGIN completed\r\n")
                    else:
                        stream.write(tag.encode()
                                     + b" NO [AUTHENTICATIONFAILED] Invalid credentials (Failure)\r\n")
                elif cmd in ("EXAMINE", "SELECT"):
                    stream.write(b"* FLAGS (\\Seen)\r\n")
                    stream.write(f"* {self.exists} EXISTS\r\n".encode())
                    stream.write(b"* OK [UIDVALIDITY 1] UIDs valid\r\n")
                    stream.write(tag.encode() + b" OK [READ-ONLY] " + cmd.encode() + b" completed\r\n")
                elif cmd == "LOGOUT":
                    stream.write(b"* BYE fixture closing\r\n" + tag.encode() + b" OK LOGOUT completed\r\n")
                    stream.flush()
                    break
                else:
                    stream.write(tag.encode() + b" OK " + cmd.encode() + b" completed\r\n")
                stream.flush()
        except Exception:  # noqa: BLE001 — a fixture that dies takes its proof with it
            pass
        finally:
            try:
                conn.close()
            except OSError:
                pass

    def stop(self) -> None:
        self.stop_flag = True
        try:
            self.sock.close()
        except OSError:
            pass


def self_test(only: str = "") -> int:
    """Every claim above, offline. Nothing here touches a real Google door.

    `only` names ONE door (google · imap · status · revoke) so each verb can carry its own
    `--self-test`: the proofs that belong to that door are reported, and the shared setup they
    need is still exercised (a door's proof that skipped its precondition proves nothing)."""
    import shutil
    import tempfile

    checks: list[tuple[str, bool, str, str]] = []
    section = ["common"]

    def check(name: str, ok: bool, detail: str = "") -> None:
        checks.append((name, bool(ok), detail, section[0]))

    http_fixture = _FixtureHttp()
    http_fixture.start()
    imap_fixture = _FixtureImap("guest2@example.org", "app-password-fixture", exists=7)
    imap_fixture.start()

    work = Path(tempfile.mkdtemp(prefix="gna-connect-"))
    home = work / "home"
    (home / "hodd" / "secrets").mkdir(parents=True)
    (home / "hodd" / "memory" / "mail").mkdir(parents=True)
    age_key = home / "hodd" / "secrets" / "age.key"
    subprocess.run(["age-keygen", "-o", str(age_key)], capture_output=True, check=True)
    recipient = subprocess.run(["age-keygen", "-y", str(age_key)], capture_output=True,
                               text=True, check=True).stdout.strip()
    seed = (f"{DEFAULT_CLIENT_KEY}=fixture-client-id\n"
            f"{DEFAULT_CLIENT_SECRET_KEY}=fixture-client-secret\n")
    subprocess.run(["age", "-e", "-r", recipient, "-o",
                    str(home / "hodd" / "secrets" / "platform.env.age")],
                   input=seed.encode(), check=True)

    base = f"http://127.0.0.1:{http_fixture.port}"
    env = dict(os.environ)
    env.update({
        "YMIR_HOME": str(home),
        "YMIR_TREE": str(TREE),
        "YMIR_OAUTH_AUTH_URL": base + "/auth",
        "YMIR_OAUTH_TOKEN_URL": base + "/token",
        "YMIR_OAUTH_TOKENINFO_URL": base + "/tokeninfo",
        "YMIR_GMAIL_API_BASE": base + "/gmail/v1",
        "YMIR_CALENDAR_API_BASE": base + "/calendar/v3",
        "YMIR_STATE_DIR": str(work / "state"),
        "PYTHONDONTWRITEBYTECODE": "1",
    })
    env.pop("GNA_SECRETS_FILE", None)
    env.pop("GNA_CONNECT_PORT", None)
    # the home road is a stand-in that records what it was asked: no self-test pushes a real home
    sync_log = work / "home-sync.log"
    fake_sync = work / "home-sync-fake.sh"
    fake_sync.write_text(f'#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "{sync_log}"\necho shipped\n')
    env["YMIR_HOME_SYNC_DOOR"] = str(fake_sync)
    env.pop("YMIR_MAIL_SHARE_VAULT", None)
    env["YMIR_OAUTH_LOOPBACK_PORT"] = "0"        # the fixture's fake Google takes any loopback port

    # One loopback port the fixture's Google treats as REGISTERED on the client, and one it does not.
    _probe = Loopback(0)
    registered_port = _probe.port
    _probe.close()
    _probe = Loopback(0)
    unregistered_port = _probe.port
    _probe.close()
    http_fixture.registered.add(registered_port)

    def run(args: list[str], stdin_data: str = "", timeout: float = 90.0, extra: dict | None = None):
        return subprocess.run([sys.executable, str(Path(__file__)), *args], input=stdin_data,
                              capture_output=True, text=True, timeout=timeout,
                              env={**env, **(extra or {})}, cwd=str(TREE))

    def vault_get(key: str, extra_env: dict | None = None) -> str:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "value"
            subprocess.run([str(TREE / "bin" / "vault" / "hodd-set.sh"), "--get", key, "--out", str(out)],
                           capture_output=True, text=True, env={**env, **(extra_env or {})}, timeout=120)
            return out.read_text().strip() if out.exists() else ""

    try:
        # ── 1. the fixture vault is a REAL age vault, read through the real door ─────────────
        emitted = work / "emitted.env"
        emit = subprocess.run([str(TREE / "bin" / "vault" / "hodd.sh"), "emit", "secrets/platform.env", "--out", str(emitted)], capture_output=True, text=True, env=env, timeout=120)
        text = emitted.read_text() if emitted.exists() else ""
        check("the vault door writes the fleet client's KEY names to a file and prints nothing",
              DEFAULT_CLIENT_KEY in text and "fixture-client-secret" in text
              and "fixture-client-secret" not in emit.stdout + emit.stderr,
              "emit wrote " + ("the keys" if text else "nothing"))
        emitted.unlink(missing_ok=True)

        # ── 2. the consent URL carries everything and NO secret ──────────────────────────────
        section[0] = "google"
        listener = Loopback(0)
        url = consent_url("fixture-client-id", listener.redirect_uri(), scopes(), "state-fixture")
        listener.close()
        parsed = urllib.parse.parse_qs(urllib.parse.urlparse(url).query)
        check("the consent URL is offline + forced consent",
              parsed.get("access_type") == ["offline"] and parsed.get("prompt") == ["consent"],
              str({k: parsed.get(k) for k in ("access_type", "prompt")}))
        check("the consent URL redirects to 127.0.0.1 on an ephemeral port",
              parsed.get("redirect_uri", [""])[0].startswith("http://127.0.0.1:")
              and not parsed.get("redirect_uri", [""])[0].endswith(":0/callback"),
              str(parsed.get("redirect_uri")))
        check("the consent URL never carries the client secret",
              "fixture-client-secret" not in url, "no secret in the URL")
        held = Loopback(0)
        try:
            refused = run(["google", "--no-browser", "--port", str(held.port), "--timeout", "2"])
        finally:
            held.close()
        check("a busy port is refused with its holder named, and nothing is stopped",
              refused.returncode != 0 and f"port {held.port} is held by" in (refused.stderr + refused.stdout),
              (refused.stderr + refused.stdout).strip()[-120:])

        # ── 3. one full sign-in: URL → loopback → code → vault → GET /users/me ───────────────
        url_file = work / "consent-url.txt"
        proc = subprocess.Popen([sys.executable, str(Path(__file__)), "google", "--no-browser",
                                 "--consent-url-out", str(url_file)],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                                env=env, cwd=str(TREE))
        signed = _await_file(url_file, 20.0)
        check("the door prints a consent URL and starts a loopback listener", bool(signed), signed[:60])
        caught_ok = False
        if signed:
            qs = urllib.parse.parse_qs(urllib.parse.urlparse(signed).query)
            redirect = urllib.parse.urlparse(qs["redirect_uri"][0])
            callback = (f"http://127.0.0.1:{redirect.port}{redirect.path}"
                        f"?code=fixture-code&state={qs['state'][0]}")
            try:
                with urllib.request.urlopen(callback, timeout=20) as page:
                    caught_ok = page.status == 200 and b"Signed in" in page.read()
            except Exception as exc:  # noqa: BLE001
                caught_ok = False
                check("the loopback redirect was answered", False, str(exc)[:120])
        out, err = proc.communicate(timeout=90)
        check("the loopback redirect was answered with the success page", caught_ok, "HTTP 200")
        check("a signed-in grant is reported as: account · grant live · expires",
              proc.returncode == 0 and "account guest@example.org · grant live · expires " in out,
              (out or err).strip().splitlines()[0] if (out or err) else "no output")
        synced = sync_log.read_text() if sync_log.exists() else ""
        check("a sign-in pulls the home first and ships the vault and the register for every machine",
              synced.startswith("begin") and "ship mail: guest@example.org signed in" in synced
              and all(p in synced for p in SHARED_PATHS) and "share: the grant is in the home" in out,
              synced.replace("\n", " | ")[:160])
        check("the refresh token was written to the vault BY KEY",
              vault_get("GNA_GRANT_GUEST_EXAMPLE_ORG") == _FixtureHttp.REFRESH,
              "GNA_GRANT_GUEST_EXAMPLE_ORG resolves through hodd-set.sh --get")
        check("no secret is printed: neither the token nor the client secret appears",
              _FixtureHttp.REFRESH not in out + err and "fixture-client-secret" not in out + err,
              "stdout+stderr scanned")
        check("the token exchange sent code/redirect_uri/grant_type and no bearer",
              any(r["path"] == "/token" and r["form"].get("grant_type") == "authorization_code"
                  and r["form"].get("code") == "fixture-code"
                  and "redirect_uri" in r["form"] for r in http_fixture.requests),
              f"{len(http_fixture.requests)} request(s) to the token door")

        reg = (home / "hodd" / "memory" / "mail" / "accounts.yaml").read_text(encoding="utf-8")
        check("the account was ADDED to the register as a new row",
              'id: "guest@example.org"' in reg and "GNA_GRANT_GUEST_EXAMPLE_ORG" in reg,
              "accounts.yaml carries the row")

        # ── 4. a state that does not match is refused and writes nothing ────────────────────
        url_file2 = work / "consent-url-2.txt"
        proc2 = subprocess.Popen([sys.executable, str(Path(__file__)), "google", "--no-browser",
                                  "--consent-url-out", str(url_file2)],
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                                 env=env, cwd=str(TREE))
        signed2 = _await_file(url_file2, 20.0)
        if signed2:
            qs2 = urllib.parse.parse_qs(urllib.parse.urlparse(signed2).query)
            redirect2 = urllib.parse.urlparse(qs2["redirect_uri"][0])
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{redirect2.port}{redirect2.path}"
                                       "?code=fixture-code&state=wrong-state", timeout=20).read()
            except Exception:  # noqa: BLE001
                pass
        out2, err2 = proc2.communicate(timeout=90)
        check("a mismatched state is refused, not exchanged",
              proc2.returncode == 1 and "state_mismatch" in (out2 + err2),
              (out2 + err2).strip().splitlines()[-1] if (out2 + err2) else "no output")

        # ── 5. --check says LIVE when it is live, and DEAD when it is dead ───────────────────
        live = run(["google", "--check"])
        check("--check reports a live grant with its expiry",
              live.returncode == 0 and "grant live · expires " in live.stdout,
              live.stdout.strip().splitlines()[0] if live.stdout else live.stderr[:120])
        http_fixture.mode = "dead"
        dead = run(["google", "--check"])
        check("--check reports a dead grant as `grant dead`, never as an empty inbox",
              dead.returncode == 1 and "grant dead" in dead.stdout
              and "messages" not in dead.stdout and "no mail" not in dead.stdout.lower(),
              dead.stdout.strip().replace("\n", " | ")[:160])
        http_fixture.mode = "live"

        # ── 5b. the guided setup (plan 375 B2) ─────────────────────────────────────────────
        section[0] = "setup"
        fresh = work / "fresh"
        (fresh / "hodd" / "secrets").mkdir(parents=True)
        (fresh / "hodd" / "memory" / "mail").mkdir(parents=True)
        fkey = fresh / "hodd" / "secrets" / "age.key"
        subprocess.run(["age-keygen", "-o", str(fkey)], capture_output=True, check=True)
        frec = subprocess.run(["age-keygen", "-y", str(fkey)], capture_output=True, text=True,
                              check=True).stdout.strip()
        subprocess.run(["age", "-e", "-r", frec, "-o", str(fresh / "hodd" / "secrets" / "platform.env.age")],
                       input=b"YMIR_FIXTURE_PLACEHOLDER=1\n", check=True)
        fresh_env = {"YMIR_HOME": str(fresh), "YMIR_STATE_DIR": str(work / "fresh-state"),
                     "YMIR_OAUTH_LOOPBACK_PORT": str(registered_port)}

        def fresh_get(key: str) -> str:
            return vault_get(key, fresh_env)

        guide = run(["setup", "--no-browser"], extra=fresh_env)
        gtext = guide.stdout + guide.stderr
        check("setup with no client and no terminal shows the five console pages and the exact redirect, then waits",
              guide.returncode == 3 and CONSOLE["client"] in gtext and CONSOLE["calendar_api"] in gtext
              and f"http://127.0.0.1:{registered_port}/callback" in gtext and "WAITING" in gtext,
              gtext.strip().splitlines()[-1][:140] if gtext.strip() else "no output")
        bad = run(["setup", "--no-browser", "--client-stdin", "--check"], stdin_data="", extra=fresh_env)
        check("setup --check with no client changes nothing and says NOT READY",
              bad.returncode == 3 and "NOT READY" in bad.stdout and fresh_get(DEFAULT_CLIENT_KEY) == "",
              bad.stdout.strip().splitlines()[-1][:140] if bad.stdout.strip() else "no output")
        wrong_id = run(["setup", "--no-browser", "--client-stdin"], stdin_data="not-a-client\nsome-secret\n",
                       extra=fresh_env)
        check("a value that is not a Google client id is refused and nothing is sealed",
              wrong_id.returncode == 2 and fresh_get(DEFAULT_CLIENT_KEY) == ""
              and "some-secret" not in wrong_id.stdout + wrong_id.stderr,
              (wrong_id.stdout.strip().splitlines() or ["no output"])[-1][:140])
        sealed = run(["setup", "--no-browser", "--client-stdin", "--timeout", "2"],
                     stdin_data="123-fixture.apps.googleusercontent.com\nfixture-new-secret\n", extra=fresh_env)
        check("setup seals the pasted client in the vault by key, reads it back, and prints no secret",
              fresh_get(DEFAULT_CLIENT_KEY) == "123-fixture.apps.googleusercontent.com"
              and fresh_get(DEFAULT_CLIENT_SECRET_KEY) == "fixture-new-secret"
              and "fixture-new-secret" not in sealed.stdout + sealed.stderr
              and "sealed in the vault" in sealed.stdout,
              (sealed.stdout.strip().splitlines() or ["no output"])[-1][:140])
        check("the next step measured the redirect as registered before any sign-in",
              f"http://127.0.0.1:{registered_port}/callback is registered" in sealed.stdout,
              next((ln.strip() for ln in sealed.stdout.splitlines() if "step 2" in ln or "registered" in ln), "")[:140])
        mismatch = run(["setup", "--no-browser", "--check"],
                       extra={"YMIR_OAUTH_LOOPBACK_PORT": str(unregistered_port)})
        mtext = mismatch.stdout
        check("an unregistered redirect is named with the exact address to add, and nothing is signed in",
              mismatch.returncode == 1 and "redirect_uri_mismatch" in mtext
              and f"add http://127.0.0.1:{unregistered_port}/callback" in mtext and "nothing was signed in" in mtext,
              (mtext.strip().splitlines() or ["no output"])[-1][:140])
        ready = run(["setup", "--no-browser", "--check"], extra={"YMIR_OAUTH_LOOPBACK_PORT": str(registered_port)})
        check("setup --check on a working road: every step ✔, the mail line ok, READY",
              ready.returncode == 0 and "result: READY" in ready.stdout and "mail: ok" in ready.stdout
              and "the Calendar API answers" in ready.stdout,
              (ready.stdout.strip().splitlines() or ["no output"])[-1][:140])
        http_fixture.calendar = "off"
        noapi = run(["setup", "--no-browser", "--check"], extra={"YMIR_OAUTH_LOOPBACK_PORT": str(registered_port)})
        http_fixture.calendar = "on"
        check("a Calendar API left off in the Cloud project is named with the page that turns it on",
              noapi.returncode == 1 and "Google Calendar API is not turned on" in noapi.stdout
              and CONSOLE["calendar_api"] in noapi.stdout,
              next((ln.strip() for ln in noapi.stdout.splitlines() if "Calendar" in ln), "")[:140])
        url_file3 = work / "consent-url-3.txt"
        proc3 = subprocess.Popen([sys.executable, str(Path(__file__)), "setup", "--again", "--no-browser",
                                  "--consent-url-out", str(url_file3)],
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                                 env={**env, "YMIR_OAUTH_LOOPBACK_PORT": str(registered_port)}, cwd=str(TREE))
        signed3 = _await_file(url_file3, 30.0)
        if signed3:
            qs3 = urllib.parse.parse_qs(urllib.parse.urlparse(signed3).query)
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{registered_port}/callback?code=fixture-code"
                                       f"&state={qs3['state'][0]}", timeout=20).read()
            except Exception:  # noqa: BLE001 — the proof below judges the outcome
                pass
        out3, err3 = proc3.communicate(timeout=120)
        check("setup's sign-in is the connect door's ONE sign-in, and it ends READY",
              proc3.returncode == 0 and "grant live" in out3 and "result: READY" in out3
              and _FixtureHttp.REFRESH not in out3 + err3,
              (out3 or err3).strip().splitlines()[-1][:140] if (out3 or err3).strip() else "no output")

        # ── 5c. the one status line (plan 375 B5) ──────────────────────────────────────────
        section[0] = "line"
        line_ok = run(["line", "--max-age", "0"])
        check("the status line says ok when every grant is live",
              line_ok.returncode == 0 and line_ok.stdout.startswith("mail: ok"), line_ok.stdout.strip()[:140])
        http_fixture.mode = "dead"
        line_red = run(["line", "--max-age", "0"])
        http_fixture.mode = "live"
        check("the status line turns RED on a dead grant and names the fix",
              line_red.returncode == 1 and line_red.stdout.startswith("mail: RED")
              and "guest@example.org" in line_red.stdout and "connect.sh setup" in line_red.stdout,
              line_red.stdout.strip()[:140])
        asked_before = len(http_fixture.requests)
        cached = run(["line", "--cached"])
        check("--cached reads the last measurement and asks nobody (the digest never waits)",
              cached.returncode == 1 and cached.stdout.startswith("mail: RED")
              and len(http_fixture.requests) == asked_before,
              cached.stdout.strip()[:140])
        never = run(["line", "--cached"], extra=fresh_env)
        check("with no account declared the line says so, never an empty ok",
              never.returncode == 3 and "no account connected" in never.stdout, never.stdout.strip()[:140])
        live_again = run(["line", "--max-age", "0"])
        check("the line goes back to ok once the grant is live again",
              live_again.returncode == 0 and live_again.stdout.startswith("mail: ok"), live_again.stdout.strip()[:140])

        # ── 6. the guest road: a real LOGIN and a real EXAMINE ──────────────────────────────
        section[0] = "imap"
        imap_ok = run(["imap", "--address", "guest2@example.org", "--host", "127.0.0.1",
                       "--port", str(imap_fixture.port), "--tls", "none"],
                      stdin_data="app-password-fixture\n")
        check("imap proves a REAL LOGIN and a REAL EXAMINE, and prints the count",
              imap_ok.returncode == 0
              and "mailbox guest2@example.org · INBOX · 7 messages" in imap_ok.stdout,
              imap_ok.stdout.strip().splitlines()[0] if imap_ok.stdout else imap_ok.stderr[:160])
        check("imap stores the password by KEY and never echoes it",
              vault_get("GNA_IMAP_PASSWORD_GUEST2_EXAMPLE_ORG") == "app-password-fixture"
              and "app-password-fixture" not in imap_ok.stdout + imap_ok.stderr,
              "vault key resolves; stdout+stderr scanned")
        wrong = run(["imap", "--address", "guest2@example.org", "--host", "127.0.0.1",
                     "--port", str(imap_fixture.port), "--tls", "none"],
                    stdin_data="wrong-password\n")
        check("a wrong app password fails loudly in one line and stores nothing new",
              wrong.returncode == 1 and "LOGIN refused" in (wrong.stdout + wrong.stderr)
              and "wrong-password" not in (wrong.stdout + wrong.stderr),
              (wrong.stdout + wrong.stderr).strip().splitlines()[0][:140])

        # ── 7. status: the honesty line ─────────────────────────────────────────────────────
        section[0] = "status"
        status = run(["status"])
        check("status names every account with readable · sendable · deliverable",
              status.returncode == 0 and status.stdout.count("guest") >= 2
              and "readable" in status.stdout and "deliverable" in status.stdout,
              status.stdout.strip().splitlines()[0] if status.stdout else status.stderr[:120])
        check("a non-gate account is never called the gate's default sender",
              "yes (our gate)" not in status.stdout
              and "yes — through the gate with --from" in status.stdout,
              "a second Google account sends only when --from names it")

        # ── 8. revoke is a verb, and the door goes dark ─────────────────────────────────────
        section[0] = "revoke"
        revoke = run(["revoke", "guest@example.org"])
        check("revoke darkens the vault key and names what stopped",
              revoke.returncode == 0 and "revoked guest@example.org" in revoke.stdout
              and "stopped[3]" in revoke.stdout,
              revoke.stdout.strip().splitlines()[0] if revoke.stdout else revoke.stderr[:120])
        check("the revoked grant no longer resolves through the vault",
              vault_get("GNA_GRANT_GUEST_EXAMPLE_ORG") == "", "hodd-set.sh --get is empty")
        after = run(["status"])
        revoked_row = [ln for ln in after.stdout.splitlines() if "guest@example.org" in ln]
        check("after revocation status says readable=no for that account",
              bool(revoked_row) and '"no"' in revoked_row[0], revoked_row[0][:120] if revoked_row else "no row")
        twice = run(["revoke", "guest@example.org"])
        check("a second revoke says already dark, and does not fail",
              twice.returncode == 0 and "already dark" in twice.stdout,
              twice.stdout.strip().splitlines()[0] if twice.stdout else "")

        # ── 8b. an account with a client of its own (plan 397) ─────────────────────────────
        section[0] = "google"
        own = "own@example.net"
        register = home / "hodd" / "memory" / "mail" / "accounts.yaml"
        register.write_text(register.read_text(encoding="utf-8").rstrip("\n") +
                            f"\npending:\n  - id: {own}\n    grant: OWN_GRANT\n    client: OWN_CLIENT\n"
                            "    client_secret: OWN_SECRET\n", encoding="utf-8")
        named = run(["keys", "--account", own])
        check("keys names a pending account's own key names, never a value",
              named.returncode == 0 and named.stdout.split() == ["google", "OWN_GRANT", "OWN_CLIENT",
                                                                 "OWN_SECRET", "pending"],
              named.stdout.strip())
        check("keys answers 3 for an address the register does not name",
              run(["keys", "--account", "nobody@example.net"]).returncode == 3, "exit 3")
        added = run(["add", "ada@example.net", "--check"], extra={"GNA_GOOGLE_DOMAINS": "example.net"})
        check("add measures the road and names the next step: a Google domain signs in with Google (plan 397)",
              added.returncode == 0 and "Google sign-in" in added.stdout
              and "setup --account ada@example.net" in added.stdout, added.stdout.strip()[:140])
        offline_add = run(["add", "someone@example.invalid", "--check"])
        check("add says an unmeasured road is unknown and names both roads, never guesses",
              offline_add.returncode == 3 and "could not be measured" in offline_add.stdout
              and "imap --address someone@example.invalid" in offline_add.stdout, offline_add.stdout.strip()[:140])
        pend = run(["status", "--offline"])
        pend_row = [ln for ln in pend.stdout.splitlines() if own in ln]
        check("status lists a pending account as pending, with the command that signs it in (plan 398)",
              bool(pend_row) and '"pending"' in pend_row[0] and f"setup --account {own}" in pend_row[0],
              pend_row[0][:140] if pend_row else "no row")
        listed = run(["google", "--check"])
        check("a pending account is not measured as a dead mailbox",
              own not in listed.stdout, "google --check leaves it out")
        owed = run(["setup", "--account", own, "--check", "--no-browser"])
        check("setup --account names that account's own client keys and its own command",
              owed.returncode == 3 and "OWN_CLIENT / OWN_SECRET" in owed.stdout
              and f"connect.sh setup --account {own}" in owed.stdout,
              (owed.stdout.strip().splitlines() or ["no output"])[-1][:140])

        def sign_in(args: list[str], signed_as: str, extra: dict) -> tuple[int, str]:
            url_path = work / f"consent-url-own-{len(http_fixture.requests)}.txt"
            child = subprocess.Popen([sys.executable, str(Path(__file__)), *args, "--no-browser",
                                      "--consent-url-out", str(url_path)], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                                     env={**env, **extra}, cwd=str(TREE))
            http_fixture.ADDRESS = signed_as
            child.stdin.write("456-own.apps.googleusercontent.com\nown-client-secret\n")
            child.stdin.close()
            child.stdin = None
            consent = _await_file(url_path, 30.0)
            if consent:
                asked = urllib.parse.parse_qs(urllib.parse.urlparse(consent).query)
                back = asked["redirect_uri"][0]
                try:
                    urllib.request.urlopen(f"{back}?code=fixture-code&state={asked['state'][0]}", timeout=20).read()
                except Exception:  # noqa: BLE001 — the proof below judges the outcome
                    pass
            said, erred = child.communicate(timeout=120)
            http_fixture.ADDRESS = _FixtureHttp.ADDRESS
            return child.returncode, said + erred

        port = {"YMIR_OAUTH_LOOPBACK_PORT": str(registered_port)}
        code, text = sign_in(["setup", "--account", own, "--client-stdin"], "someone-else@example.net", port)
        check("signing in as another address than the one asked for writes no grant",
              code == 1 and "nothing written" in text and vault_get("OWN_GRANT") == ""
              and vault_get("GNA_GRANT_SOMEONE_ELSE_EXAMPLE_NET") == "",
              (text.strip().splitlines() or ["no output"])[-1][:140])
        check("setup --account seals the pasted client under that account's keys, not the house's",
              vault_get("OWN_CLIENT") == "456-own.apps.googleusercontent.com"
              and vault_get(DEFAULT_CLIENT_KEY) == "fixture-client-id",
              "OWN_CLIENT sealed; the house client is unchanged")
        code, text = sign_in(["google", "--account", own], own, port)
        rows = gna_store._yaml(register)
        declared = [r for r in rows.get("accounts") or [] if r.get("id") == own]
        check("the sign-in declares the pending account with its own keys and keeps the pending row",
              code == 0 and "grant live" in text and vault_get("OWN_GRANT") == _FixtureHttp.REFRESH
              and len(declared) == 1 and declared[0].get("client") == "OWN_CLIENT"
              and declared[0].get("grant") == "OWN_GRANT" and len(rows.get("pending") or []) == 1,
              (text.strip().splitlines() or ["no output"])[0][:140])

        # ── 9. the gate law: this file cannot send ─────────────────────────────────────────
        section[0] = "common"
        source = Path(__file__).read_text(encoding="utf-8")
        forbidden = [t for t in ("smtp" + "lib", "/messages/" + "send", "drafts/" + "send",
                                 "port " + "587") if t in source]
        check("no send path exists in this file — sending stays on the gate", not forbidden,
              "found: " + ", ".join(forbidden) if forbidden else "no send endpoint, no mail client")

        # ── 10. the append-only event log survived every verb ──────────────────────────────
        log_path = home / "hodd" / "memory" / "mail" / "connect-log.jsonl"
        log_text = log_path.read_text(encoding="utf-8") if log_path.exists() else ""
        verbs = {json.loads(ln).get("verb") for ln in log_text.splitlines() if ln.strip()}
        check("the connect log is append-only and records connect + revoke",
              {"google", "imap", "revoke"} <= verbs,
              f"{len(log_text.splitlines())} line(s): {sorted(verbs)}")
    finally:
        http_fixture.stop()
        imap_fixture.stop()
        shutil.rmtree(work, ignore_errors=True)

    shown = [c for c in checks if not only or c[3] in (only, "common")]
    failures = [c for c in shown if not c[1]]
    door = only or "all"
    print(f"self-test[{len(shown)}]{{door,name,result,detail}}:")
    for name, ok, detail, sect in shown:
        print(f'  {q(door)},{q(name)},{q("PASS" if ok else "FAIL")},{q(detail)}')
    print(f"result: {'PASS' if not failures else 'FAIL'} — {len(shown) - len(failures)}/{len(shown)} "
          f"for {door}")
    return 0 if not failures else 1


# --------------------------------------------------------------------------- main


def main(argv: list[str]) -> int:
    args = list(argv)
    if not args:
        usage()
        return 2
    if "--version" in args or "-v" in args:
        print(VERSION)
        return 0
    if args[0] in ("-h", "--help", "help"):
        usage()
        return 0
    verb = args.pop(0)

    def opt(name: str, default: str = "") -> str:
        if name in args:
            i = args.index(name)
            value = args[i + 1] if i + 1 < len(args) else ""
            del args[i:i + 2]
            return value
        for token in list(args):
            if token.startswith(name + "="):
                args.remove(token)
                return token.split("=", 1)[1]
        return default

    def flag(name: str) -> bool:
        if name in args:
            args.remove(name)
            return True
        return False

    if verb == "--self-test" or verb == "self-test":
        return self_test()

    if verb == "google":
        if flag("--self-test") or flag("self-test"):
            return self_test("google")
        check_only = flag("--check")
        no_browser = flag("--no-browser")
        address = opt("--account")
        port_raw = opt("--port")
        timeout = opt("--timeout")
        url_out = opt("--consent-url-out")
        print_url = flag("--print-url")
        try:
            port = int(port_raw) if port_raw else None
        except ValueError:
            print(f"connect: --port must be a number, not {port_raw!r}", file=sys.stderr)
            return 2
        try:
            wait = float(timeout) if timeout else DEFAULT_TIMEOUT
        except ValueError:
            print(f"connect: --timeout must be seconds, not {timeout!r}", file=sys.stderr)
            return 2
        if check_only:
            return cmd_check(address)
        return cmd_google(address=address, port=port, timeout=wait,
                          open_browser=not no_browser, consent_url_out=url_out, print_url_only=print_url)

    if verb == "setup":
        if flag("--self-test") or flag("self-test"):
            return self_test("setup")
        address = opt("--account")
        port_raw = opt("--port")
        timeout = opt("--timeout")
        try:
            port = int(port_raw) if port_raw else None
            wait = float(timeout) if timeout else DEFAULT_TIMEOUT
        except ValueError:
            print("connect: --port and --timeout must be numbers", file=sys.stderr)
            return 2
        return cmd_setup(address=address, port=port, timeout=wait, open_browser=not flag("--no-browser"),
                         client_stdin=flag("--client-stdin"), again=flag("--again"),
                         check_only=flag("--check"), new_client=flag("--new-client"),
                         consent_url_out=opt("--consent-url-out"))

    if verb == "add":
        address = opt("--account") or opt("--address") or next((a for a in args if "@" in a and not a.startswith("-")), "")
        return cmd_add(address, check_only=flag("--check"), open_browser=not flag("--no-browser"))

    if verb == "keys":
        # the letters door asks which keys an address sends with: key NAMES only, never a value
        address = opt("--account").strip().lower()
        if not account_row(address):
            return 3
        k = keys_for(address)
        state = "declared" if address in gna_store.declared_accounts() else "pending"
        print("\t".join([transport_of(address), k["grant"], k["client"], k["client_secret"], state]))
        return 0

    if verb == "line":
        if flag("--self-test") or flag("self-test"):
            return self_test("line")
        raw = opt("--max-age")
        try:
            max_age = int(raw) if raw else DEFAULT_LINE_MAX_AGE
        except ValueError:
            print(f"connect: --max-age must be seconds, not {raw!r}", file=sys.stderr)
            return 2
        return cmd_line(cached_only=flag("--cached"), max_age=max_age, as_json=flag("--json"))

    if verb == "imap":
        if flag("--self-test") or flag("self-test"):
            return self_test("imap")
        address = opt("--address") or opt("--account")
        return cmd_imap(address, host=opt("--host"), port=opt("--port"), tls=opt("--tls"),
                        mailbox=opt("--mailbox"), password_stdin=flag("--password-stdin"))

    if verb == "status":
        if flag("--self-test") or flag("self-test"):
            return self_test("status")
        offline = flag("--offline")
        return cmd_status(opt("--account"), offline=offline)

    if verb == "revoke":
        if flag("--self-test") or flag("self-test"):
            return self_test("revoke")
        if not args:
            print("revoke: name the account to revoke", file=sys.stderr)
            return 2
        return cmd_revoke(args[0])

    print(f"connect: unknown verb {verb!r}", file=sys.stderr)
    usage()
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
