#!/usr/bin/env python3
"""test_todo_file — his to-do through its one door, from the command line and from Nanna's tools (fenced home).

Run: python3 bin/records/tests/test_todo_file.py
"""
from __future__ import annotations

import asyncio
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TODO_MD = """# His half — what only he can do

## Today

- [ ] **Call Ada about the roof** *(due 2026-12-01)*
      A second line that belongs to it.

## Held, deliberately

- [ ] **Learn the lute**
"""
FAILS = []


def check(name, cond, detail=""):
    print(("ok   " if cond else "FAIL ") + name + (f" — {detail}" if detail and not cond else ""))
    if not cond:
        FAILS.append(name)


def door(*argv):
    p = subprocess.run(["bash", str(ROOT / "bin" / "records" / "todo.sh"), *argv], capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        os.environ["YMIR_HOME"] = tmp
        os.environ["YMIR_STATE_DIR"] = str(Path(tmp) / "state")
        os.environ.pop("YMIR_LIFE_DIR", None)
        me = Path(tmp) / "life" / "personal" / "me"
        me.mkdir(parents=True)
        todo = me / "todo.md"
        todo.write_text(TODO_MD, encoding="utf-8")
        state = Path(tmp) / "state"
        state.mkdir()
        # a home that still names the retired board: nothing may be sent there
        (Path(tmp) / "config").mkdir()
        (Path(tmp) / "config" / "todo-board.yaml").write_text("place: a/b\nmcp_url: https://board.invalid/mcp\n")
        queued = {"item": {"title": "Queued while the board was dark", "lane": "This week", "due": "2026-12-15",
                           "owner": "Ada", "priority": "high", "source": "a session (thread x)", "key": "q-1",
                           "labels": ["lab"]}, "why": "HTTP 530"}
        (state / "todo-board-queue.jsonl").write_text(json.dumps(queued) + "\n" + "not json\n")

        code, out = door("list", "--json")
        rows = json.loads(out)["cards"]
        titles = [r["title"] for r in rows]
        check("list reads the file, continuation and all",
              code == 0 and any("A second line" in t for t in titles), out)
        check("the queue is filed before the list, once", sum("Queued while" in t for t in titles) == 1, titles)
        check("a row that cannot be filed stays queued",
              (state / "todo-board-queue.jsonl").read_text() == "not json\n")
        check("lanes from headings and notes",
              sorted(r["state"] for r in rows) == ["Someday", "This week", "Today"], rows)

        code, out = door("add", "Test item", "--key", "k-1", "--json")
        card = json.loads(out)["card"]
        check("add files", code == 0 and "**Test item**" in todo.read_text(), out)
        _, out = door("add", "Test item", "--json")
        check("the same words twice is one item", json.loads(out)["verdict"] == "exists", out)
        code, out = door("move", card, "Done")
        check("done ticks", code == 0 and "- [x] **Test item**" in todo.read_text(), out)
        code, out = door("move", card, "Inbox")
        check("the id survives a tick", code == 0 and "- [ ] **Test item**" in todo.read_text(), out)
        door("move", card, "Done")
        _, out = door("add", "Another wording", "--key", "k-1", "--json")
        check("a ticked --key is not filed again", json.loads(out)["verdict"] == "exists", out)
        code, out = door("remove", card)
        check("remove takes the item and nothing else",
              code == 0 and "Test item" not in todo.read_text() and "Learn the lute" in todo.read_text(), out)
        code, out = door("move", "no such thing", "Done")
        check("no match is refused", code == 1 and "no item matches" in out, out)

        # Nanna's tools, the road that failed with "unknown tool list_cards"
        sys.path.insert(0, str(ROOT / "bin" / "voice"))
        import voice_tools as vt

        def say(tool, **args):
            res = asyncio.run(tool(args))
            return str(res["output"] if isinstance(res, dict) else res.output)

        said = say(vt._tool_todo_add, item="Spoken test item")
        tid = said.split(" as ")[1].split(":")[0]
        check("todo_add files and names the id", "Added to his to-do" in said, said)
        check("todo_list shows it", tid in say(vt._tool_todo_list), tid)
        said = say(vt._tool_todo_done, id=tid)
        check("todo_done ticks it", "Ticked" in said and tid in say(vt._tool_todo_list, status="done"), said)
        check("todo_reopen opens it", "Reopened" in say(vt._tool_todo_reopen, id="spoken test"))
        check("unknown item is said plainly", "No item" in say(vt._tool_todo_done, id="zzz-nothing"))

        # P-0167: a write ships through the home door, so one dirty to-do never holds the clock
        (Path(tmp) / ".git").mkdir()
        log = state / "home-sync.log"
        script = state / "fake-sync.sh"
        script.write_text(f'#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "{log}"\n')
        script.chmod(0o755)
        os.environ["YMIR_HOME_SYNC"] = str(script)
        code, out = door("add", "A shipped item")
        shipped = log.read_text() if log.is_file() else ""
        check("the to-do door ships through home-sync (P-0167)",
              code == 0 and "ship todo: update the to-do life/personal/me/todo.md" in shipped, out)

    print(f"{'PASS' if not FAILS else 'FAIL'}: {len(FAILS)} failed")
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
