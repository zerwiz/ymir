"""The heart's Postgres, through `psql`. The connection comes from `YMIR_SESSIONS_PG_URL` (env, else hoard)."""

from __future__ import annotations

import json
import secrets
import shutil
import subprocess
from pathlib import Path
from typing import Mapping
from urllib.parse import parse_qs, unquote, urlsplit

from .common import NotSetUp, ScanError, environment, secret

SCHEMA = Path(__file__).with_name("schema.sql")
URL_NAME = "YMIR_SESSIONS_PG_URL"
BATCH = 2000


def connection(url: str) -> dict[str, str]:
    """A URL as libpq variables, so the password never shows in a process list."""
    parts = urlsplit(url)
    query = {k: v[0] for k, v in parse_qs(parts.query).items()}
    found = {"PGHOST": query.get("host") or parts.hostname, "PGPORT": parts.port or query.get("port"),
             "PGUSER": unquote(parts.username or ""), "PGPASSWORD": unquote(parts.password or ""),
             "PGDATABASE": parts.path.lstrip("/")}
    return {k: str(v) for k, v in found.items() if v}


def nul_free(value):
    """The same row with every NUL character removed from every string it carries.

    Postgres jsonb refuses a NUL in text, and it refuses the WHOLE literal for it, so the character
    is dropped from the values before they are serialised (2026-12-10). It was dropped from the
    serialised text instead, by replacing the escape `\\u0000` — which is also the tail of a
    LITERAL backslash-u-0-0-0-0 in an excerpt, json-escaped as `\\\\u0000`: stripping it there left
    a broken escape, Postgres refused the batch, and `ship` never moved its offset.
    """
    if isinstance(value, str):
        return value.replace("\x00", "")
    if isinstance(value, dict):
        return {nul_free(key): nul_free(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [nul_free(item) for item in value]
    return value


class Store:
    def __init__(self, env: Mapping[str, str] | None = None):
        env = environment(env)
        url = secret(env, URL_NAME)
        if not url:
            raise NotSetUp(f"no database: set {URL_NAME} in the hoard's secrets/platform.env on the heart")
        if not shutil.which("psql", path=env.get("PATH")):
            raise ScanError("psql is not on PATH; install the Postgres client")
        self.env = {**env, **connection(url)}
        self._migrated = False

    def run(self, sql: str, variables: Mapping[str, str] | None = None) -> str:
        args = ["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1"]
        for key, value in (variables or {}).items():
            args += ["-v", f"{key}={value}"]
        done = subprocess.run(args + ["-f", "-"], input=sql, env=self.env, capture_output=True, text=True,
                              timeout=300, check=False)
        if done.returncode != 0:
            raise ScanError(f"psql failed: {done.stderr.strip()[-400:]}")
        return done.stdout

    def query(self, sql: str, variables: Mapping[str, str] | None = None) -> list[dict]:
        """A SELECT as a list of dicts. Values reach SQL only as quoted psql variables (`:'name'`)."""
        text = self.run(f"SELECT coalesce(json_agg(t), '[]'::json) FROM (\n{sql}\n) t;", variables)
        return json.loads(text)

    def migrate(self) -> None:
        self.run("SET client_min_messages = warning;\n" + SCHEMA.read_text(encoding="utf-8"))
        self._migrated = True

    @staticmethod
    def literal(rows: list[dict]) -> str:
        """Rows as a dollar-quoted jsonb literal whose tag the data cannot contain."""
        body = json.dumps(nul_free(rows))
        tag = f"$y{secrets.token_hex(8)}$"
        return f"{tag}{body}{tag}::jsonb"

    def ingest(self, rows: list[dict]) -> dict:
        """Idempotent: events and failures are keyed (seat, sid, event_id) and inserted once."""
        if not self._migrated:
            self.migrate()
        sessions: dict[tuple, dict] = {}
        calls = []
        for row in rows:
            if row.get("kind") == "call":
                calls.append({**row, "ts": row.get("ts") or None})
            elif row.get("kind") == "session":
                key = (row["seat"], row["sid"])
                old = sessions.get(key, {})
                sessions[key] = {**row, "started": old.get("started") or row.get("started") or None,
                                 "last": max(old.get("last") or "", row.get("last") or "") or None}
        for start in range(0, max(len(calls), 1), BATCH):
            batch = calls[start:start + BATCH]
            script = ["BEGIN;"]
            if start == 0 and sessions:
                script.append(f"""INSERT INTO agent_sessions.session AS s
SELECT seat, sid, harness, project, errand, model, started, last FROM jsonb_to_recordset({self.literal(list(sessions.values()))})
  AS x(seat text, sid text, harness text, project text, errand text, model text, started timestamptz, last timestamptz)
ON CONFLICT (seat, sid) DO UPDATE SET last = greatest(s.last, excluded.last), model = excluded.model;""")
            if batch:
                data = self.literal(batch)
                script.append(f"""INSERT INTO agent_sessions.event
SELECT seat, sid, event_id, ts, harness, project, errand, tool,
       ARRAY(SELECT jsonb_array_elements_text(scripts)), model, is_error, exit_code
FROM jsonb_to_recordset({data})
  AS x(seat text, sid text, event_id text, ts timestamptz, harness text, project text, errand text, tool text,
       scripts jsonb, model text, is_error boolean, exit_code integer)
ON CONFLICT DO NOTHING;
INSERT INTO agent_sessions.failure (seat, sid, event_id, error_kind, excerpt)
SELECT seat, sid, event_id, error_kind, excerpt FROM jsonb_to_recordset({data})
  AS x(seat text, sid text, event_id text, is_error boolean, error_kind text, excerpt text)
WHERE is_error ON CONFLICT DO NOTHING;""")
            script.append("COMMIT;")
            self.run("\n".join(script))
        return {"sessions": len(sessions), "calls": len(calls)}
