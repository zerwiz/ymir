"""`serve` — a read-only JSON API over the session record, on loopback only.

It has no login: the gate in front of it (Gimlé's) owns that. It answers GET and nothing else.

    /sessions/summary?days=30
    /sessions/failures?by=seat|project|tool|model|day&days=30
    /sessions/classes?days=30
    /sessions/<sid>/timeline[?seat=<seat>]
    /sessions/lessons
"""

from __future__ import annotations

import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl, unquote, urlsplit

from .common import ScanError

LOOPBACK = {"127.0.0.1", "localhost"}
DEFAULT_PORT = 27431  # RULES/07 C: a random five-digit port in 10000-32767, checked free with ss -ltnH
BY = {"seat": "e.seat", "project": "e.project", "tool": "e.tool", "model": "e.model",
      "day": "to_char(e.ts AT TIME ZONE 'UTC', 'YYYY-MM-DD')"}
RATE = ("count(*) AS calls, count(*) FILTER (WHERE e.is_error) AS failed, "
        "round(100.0 * count(*) FILTER (WHERE e.is_error) / greatest(count(*), 1), 1) AS rate")


def _since(days: int) -> str:
    return f"e.ts > now() - make_interval(days => {days})"


def _days(query: dict) -> int:
    days = int(query.get("days", 30))  # a ValueError here is a 400
    if not 0 < days <= 3650:
        raise ValueError("days must be 1-3650")
    return days


def failures(db, by: str, days: int) -> list[dict]:
    order = "1" if by == "day" else "2 DESC"
    return db.query(f'SELECT {BY[by]} AS "{by}", {RATE} FROM agent_sessions.event e WHERE {_since(days)} '
                    f"GROUP BY 1 ORDER BY {order} LIMIT 200")


def route(db, path: str, query: dict) -> dict:
    """The JSON for one GET. KeyError: no such path. ValueError: a bad parameter."""
    parts = [unquote(p) for p in path.strip("/").split("/")]
    if parts[:1] != ["sessions"]:
        raise KeyError(path)
    if parts == ["sessions", "summary"]:
        days = _days(query)
        total = db.query(f"SELECT {RATE}, count(DISTINCT (e.seat, e.sid)) AS sessions "
                         f"FROM agent_sessions.event e WHERE {_since(days)}")
        kinds = db.query(f"""SELECT f.error_kind, count(*) AS failed FROM agent_sessions.failure f
            JOIN agent_sessions.event e USING (seat, sid, event_id) WHERE {_since(days)}
            GROUP BY 1 ORDER BY 2 DESC""")
        return {"days": days, **(total[0] if total else {}), "seats": failures(db, "seat", days), "error_kinds": kinds}
    if parts == ["sessions", "failures"]:
        by = query.get("by", "seat")
        if by not in BY:
            raise ValueError(f"by must be one of {', '.join(BY)}")
        return {"by": by, "days": _days(query), "rows": failures(db, by, _days(query))}
    if parts == ["sessions", "classes"]:
        return {"days": _days(query), "classes": db.query(f"""SELECT f.cause_class, count(*) AS failures,
              round(avg(f.risk)::numeric, 2) AS risk, count(DISTINCT f.seat) AS seats, t.ticket_id
            FROM agent_sessions.failure f JOIN agent_sessions.event e USING (seat, sid, event_id)
            LEFT JOIN agent_sessions.class_ticket t USING (cause_class)
            WHERE f.cause_class IS NOT NULL AND {_since(_days(query))}
            GROUP BY f.cause_class, t.ticket_id ORDER BY 2 DESC""")}
    if parts == ["sessions", "lessons"]:
        return {"lessons": db.query("SELECT cause_class, day, content FROM agent_sessions.lesson "
                                    "ORDER BY day DESC, cause_class LIMIT 100")}
    if len(parts) == 3 and parts[2] == "timeline":
        values = {"sid": parts[1].replace("\x00", ""), "seat": query.get("seat", "").replace("\x00", "")}
        return {"sid": parts[1], "events": db.query("""SELECT e.seat, e.event_id, e.ts, e.harness, e.project, e.tool,
              e.scripts, e.model, e.is_error, e.exit_code, f.error_kind, f.excerpt, f.cause_class, f.risk
            FROM agent_sessions.event e LEFT JOIN agent_sessions.failure f USING (seat, sid, event_id)
            WHERE e.sid = :'sid' AND (:'seat' = '' OR e.seat = :'seat') ORDER BY e.ts, e.event_id LIMIT 5000""",
            values)}
    raise KeyError(path)


def server(db, host: str = "127.0.0.1", port: int = DEFAULT_PORT) -> ThreadingHTTPServer:
    if host not in LOOPBACK:
        raise ValueError(f"the sessions API listens on loopback only, not {host}")

    class Handler(BaseHTTPRequestHandler):
        def reply(self, status: int, body: dict) -> None:
            data = json.dumps(body, default=str).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self) -> None:
            url = urlsplit(self.path)
            try:
                self.reply(200, route(db, url.path, dict(parse_qsl(url.query))))
            except KeyError:
                self.reply(404, {"error": "no such path"})
            except ValueError as error:
                self.reply(400, {"error": str(error)})
            except ScanError as error:
                print(error, file=sys.stderr)
                self.reply(503, {"error": "the session database is not answering"})

        def refuse(self) -> None:
            self.reply(405, {"error": "read-only"})

        do_POST = do_PUT = do_PATCH = do_DELETE = refuse

        def log_message(self, *args) -> None:
            pass

    return ThreadingHTTPServer((host, port), Handler)
