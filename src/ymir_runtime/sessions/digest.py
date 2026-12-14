"""`digest` — nightly: the worst cause classes become one skuld ticket each, and a lesson goes to the well.

No model writes here: the text is built from the counts. A class gets one ticket (found again by its
`[sessions:<class>]` mark). A later night that finds the class among the worst again adds that night's
counts to the same ticket as one comment a day. A lesson is written at most once a week.

When julia did not answer, the night's unscored failures are filed all the same, grouped by their error
kind as `unscored:<kind>` and said to be unscored. No lesson is taken from them.
"""

from __future__ import annotations

import re
from typing import Callable, Mapping

from .. import breaker
from . import mcp
from .common import ScanError, environment
from .store import Store


def worst(db: Store, days: int, minimum: int, top: int, unscored: bool = False) -> list[dict]:
    cause = "coalesce(f.cause_class, 'unscored:' || f.error_kind)" if unscored else "f.cause_class"
    # `unclassified` is no class: without julia there is nothing to say about those.
    wanted = ("(f.cause_class <> 'harmless_probe' OR (f.cause_class IS NULL AND f.error_kind <> 'unclassified'))"
              if unscored else "f.cause_class <> 'harmless_probe'")
    return db.query(f"""SELECT {cause} AS cause_class, count(*) AS failures, round(avg(f.risk)::numeric, 2) AS risk,
          count(DISTINCT f.seat) AS seats,
          mode() WITHIN GROUP (ORDER BY coalesce(e.scripts[1], e.tool)) AS mostly,
          mode() WITHIN GROUP (ORDER BY f.error_kind) AS kind
        FROM agent_sessions.failure f JOIN agent_sessions.event e USING (seat, sid, event_id)
        WHERE {wanted} AND e.ts > now() - make_interval(days => {int(days)})
        GROUP BY 1 HAVING count(*) >= {int(minimum)}
        ORDER BY count(*) DESC LIMIT {int(top)}""")


def digest(db: Store, env: Mapping[str, str] | None = None, tool: Callable[[str, str, dict], str] | None = None,
           days: int = 1, minimum: int = 5, top: int = 3, dry_run: bool = False, unscored: bool = False) -> dict:
    env = environment(env)
    db.migrate()
    namespace = env.get("YMIR_SESSIONS_NAMESPACE") or "ymir"
    tool = tool or (lambda door, name, args: mcp.call(mcp.door(door, env), name, args))
    classes = worst(db, days, minimum, top, unscored)
    brk = breaker.Breaker(env)
    tickets, updated, lessons = [], [], []
    for row in classes:
        cause = row["cause_class"]
        mark = f"[sessions:{cause}]"
        raw = cause.startswith("unscored:")
        why = (f"error kind '{row['kind']}' (unscored: julia did not answer)" if raw
               else f"cause '{cause}' (julia's class)")
        fact = (f"In the last {days} day(s), {row['failures']} tool calls on {row['seats']} seat(s) failed with the "
                f"{why}, mostly in '{row['mostly']}'" + ("." if raw else f" with error kind '{row['kind']}'."))
        if dry_run:
            tickets.append({"cause_class": cause, "would": fact})
            continue
        known = db.query("SELECT ticket_id, noted >= current_date AS today FROM agent_sessions.class_ticket "
                         "WHERE cause_class = :'c'", {"c": cause})
        if known and not known[0]["today"]:
            tool("skuld", "comments_post", {"id": int(known[0]["ticket_id"]), "body": fact})
            db.run("UPDATE agent_sessions.class_ticket SET noted = current_date WHERE cause_class = :'c';",
                   {"c": cause})
            updated.append({"cause_class": cause, "ticket_id": known[0]["ticket_id"]})
        elif not known:
            key = f"ticket:sessions:{cause}"
            # two runs at once both saw no ticket: the key is claimed before the board is read
            if brk.claim(key)[0] != breaker.BUSY:
                try:
                    listed = tool("skuld", "tickets_list", {"namespace": namespace})
                    found = next((line.split("|")[0] for line in listed.splitlines() if mark in line), "")
                    if not found:
                        # Skuld blocks an agent that writes to an unknown namespace, so look first.
                        if namespace not in tool("skuld", "namespaces_list", {}):
                            raise ScanError(f"skuld has no namespace '{namespace}'; set YMIR_SESSIONS_NAMESPACE")
                        made = tool("skuld", "tickets_create", {
                            "namespace": namespace, "title": f"{mark} agent tool calls keep failing: {cause}",
                            "description": f"{fact} Read them: GET /sessions/classes on the heart's sessions API.",
                            "priority": "Medium", "labels": ["sessions"]})
                        number = re.search(r"\(?#(\d+)\)?", made)
                        if not number:
                            raise ScanError(f"skuld gave no ticket id: {made[:200]}")
                        found = number.group(1)
                        tickets.append({"cause_class": cause, "ticket_id": found})
                except Exception:
                    brk.release(key)
                    raise
                db.run("INSERT INTO agent_sessions.class_ticket (cause_class, ticket_id) VALUES (:'c', :'t') "
                       "ON CONFLICT DO NOTHING;", {"c": cause, "t": found})
                brk.done(key, f"ticket {found}")
        if not raw and not db.query("SELECT 1 FROM agent_sessions.lesson WHERE cause_class = :'c' AND day > current_date - 7",
                        {"c": cause}):
            lesson = f"Session lesson: {fact}"
            tool("well", "remember", {"content": lesson, "kind": "procedural", "agent_id": "session-scanner"})
            db.run("INSERT INTO agent_sessions.lesson (cause_class, content) VALUES (:'c', :'t') "
                   "ON CONFLICT DO NOTHING;", {"c": cause, "t": lesson})
            lessons.append(cause)
    return {"classes": len(classes), "tickets": tickets, "updated": updated, "lessons": lessons}
