"""`ship` — send this seat's new NDJSON lines to the heart.

The heart's Postgres listens on loopback only, so a seat sends its lines over the tailnet by ssh to
`ingest` on the heart, where the database is. The heart writes directly, and so does a seat whose
environment names `YMIR_SESSIONS_PG_URL` itself. The hoard's copy of that address does not count on
another seat: the vault is the same on every machine and the address is the heart's loopback. A machine
with no heart configured and no database ships nothing and says so: one computer is complete alone.
"""

from __future__ import annotations

import json
import subprocess
from typing import Callable, Mapping

from .collect import open_state, outbox
from .common import NOT_SET_UP, NotSetUp, ScanError, environment, fleet, seat_name, secret
from .store import BATCH, URL_NAME, Store

REMOTE = "~/ymir-runtime/bin/records/sessions.sh ingest"


def road(env: Mapping[str, str]) -> Callable[[str], None] | None:
    """How a chunk of NDJSON reaches the database from here, or None when there is no heart."""
    registry = fleet(env)
    heart = env.get("YMIR_HEART") or registry.get("heart") or ""
    here = not heart or heart == seat_name(env)
    if env.get(URL_NAME) or (here and secret(env, URL_NAME)):
        database = Store(env)
        return lambda text: database.ingest([json.loads(line) for line in text.splitlines()])
    if not heart:
        return None
    if here:
        raise NotSetUp(f"this machine is the heart but has no database: set {URL_NAME} in secrets/platform.env")
    row = registry.get("hosts", {}).get(heart, {})
    target = env.get("YMIR_SESSIONS_SSH_TARGET") or "@".join(filter(None, (row.get("user"), row.get("tailnet"))))
    if not target:
        raise ScanError("the fleet registry gives the heart no user and tailnet name")

    def send(text: str) -> None:
        command = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", target,
                   env.get("YMIR_SESSIONS_REMOTE") or REMOTE]
        done = subprocess.run(command, input=text, env=dict(env), capture_output=True, text=True, timeout=600,
                              check=False)
        if done.returncode == NOT_SET_UP:
            raise NotSetUp("the heart has no sessions database yet; the lines stay on this machine")
        if done.returncode != 0:
            raise ScanError(f"the heart did not take the lines (exit {done.returncode}): "
                            f"{done.stderr.strip()[-300:]}")

    return send


def ship(env: Mapping[str, str] | None = None) -> dict:
    env = environment(env)
    path = outbox(env)
    send = road(env)
    if send is None:
        return {"shipped": 0, "note": "no heart configured; the lines stay on this machine"}
    db = open_state(env)
    row = db.execute("SELECT value FROM meta WHERE key='shipped'").fetchone()
    offset, shipped = (row[0] if row else 0), 0
    if path.is_file():
        with path.open("rb") as handle:
            handle.seek(offset)
            while True:
                lines = []
                while len(lines) < BATCH and (line := handle.readline()).endswith(b"\n"):
                    lines.append(line)
                if not lines:
                    break
                send(b"".join(lines).decode("utf-8"))
                # The offset moves only after the heart took the batch; a repeat is harmless.
                offset += sum(map(len, lines))
                db.execute("INSERT OR REPLACE INTO meta VALUES('shipped', ?)", (offset,))
                db.commit()
                shipped += len(lines)
                if len(lines) < BATCH:
                    break
    db.close()
    return {"shipped": shipped}
