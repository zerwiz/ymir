"""lifecycle — the one lifecycle record of an errand (plan 438).

Every errand's life is an append-only file under the state shelf:

    <state>/errands/<id>.life

Each line is `<utc>\t<event>\t<detail>`. The events are written through ONE door,
bin/agents/eindri-control.sh (`life`), never by a reader guessing from a pane or a
status line. `closed` is terminal; a hand-close is recorded `closed-by-hand`, and
`vanished-by-hand` is accepted as terminal too.
"""

from __future__ import annotations

import os
from pathlib import Path
from typing import Mapping

from . import proc

CODE_ROOT = Path(__file__).resolve().parents[2]
TERMINAL_EVENTS = frozenset({"closed", "closed-by-hand", "vanished-by-hand"})
REPORTED_EVENTS = frozenset({"reported"})
ALL_EVENTS = frozenset({"seated", "reported", "closed", "closed-by-hand", "vanished-by-hand"})


def life_path(state: str | Path, seat_id: str) -> Path:
    return Path(state) / "errands" / f"{seat_id}.life"


def read_events(state: str | Path, seat_id: str) -> list[tuple[str, str, str]]:
    """The record as (timestamp, event, detail) rows; [] when there is no record."""
    try:
        lines = life_path(state, seat_id).read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return []
    events: list[tuple[str, str, str]] = []
    for line in lines:
        parts = line.split("\t", 2)
        if len(parts) < 2 or not parts[1].strip():
            continue
        events.append((parts[0], parts[1].strip(), parts[2] if len(parts) > 2 else ""))
    return events


def last_event(state: str | Path, seat_id: str) -> str:
    events = read_events(state, seat_id)
    return events[-1][1] if events else ""


def terminal_event(state: str | Path, seat_id: str) -> str:
    """The terminal event this errand carries, or '' — closed is terminal."""
    for _ts, event, _detail in read_events(state, seat_id):
        if event in TERMINAL_EVENTS:
            return event
    return ""


def is_closed(state: str | Path, seat_id: str) -> bool:
    return bool(terminal_event(state, seat_id))


def is_reported(state: str | Path, seat_id: str) -> bool:
    return any(event in REPORTED_EVENTS or event in TERMINAL_EVENTS
               for _ts, event, _detail in read_events(state, seat_id))


def record(
    state: str | Path,
    seat_id: str,
    event: str,
    detail: str = "",
    *,
    runner: proc.Runner = proc.run,
    env: Mapping[str, str] | None = None,
) -> bool:
    """Append one event through eindri-control.sh — the one writer of the record."""
    if event not in ALL_EVENTS:
        return False
    child_env = dict(env) if env is not None else dict(os.environ)
    child_env["BROKK_STATE_OVERRIDE"] = str(state)
    done = runner(
        ["bash", str(CODE_ROOT / "bin" / "agents" / "eindri-control.sh"), "life", seat_id, event, detail],
        env=child_env,
    )
    return proc.ok(done)
